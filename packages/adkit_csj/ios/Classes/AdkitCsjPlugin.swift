import BUAdSDK
import Flutter
import UIKit

public class AdkitCsjPlugin: NSObject, FlutterPlugin, CsjHostApi {
  private static var sdkInitialized = false
  private static var useMediationEnabled = false
  private static var requestedUseMediation = false
  private static var initGeneration: UInt64 = 0
  private static var initWatchdog: DispatchWorkItem?
  private static var pendingInitCompletions: [(Result<Void, Error>) -> Void] = []
  private static let initTimeoutSeconds = 15

  private var flutterApi: CsjFlutterApi?
  private var ads: [String: CsjAdHolder] = [:]

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = AdkitCsjPlugin()
    let messenger = registrar.messenger()
    CsjHostApiSetup.setUp(binaryMessenger: messenger, api: instance)
    instance.flutterApi = CsjFlutterApi(binaryMessenger: messenger)
  }

  func initialize(
    appId: String,
    privacy: CsjPrivacyMessage,
    useMediation: Bool,
    enableDefaultAudioSession: Bool,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        completion(.failure(PigeonError(
          code: "internal",
          message: "AdkitCsjPlugin instance deallocated",
          details: nil
        )))
        return
      }

      let trimmedAppId = appId.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedAppId.isEmpty else {
        completion(.failure(PigeonError(
          code: "invalid_config",
          message: "CSJ appId must not be empty",
          details: nil
        )))
        return
      }

      let alreadyStartedWithMediation =
        Self.useMediationEnabled ||
        (!Self.sdkInitialized &&
          BUAdSDKManager.state == .start &&
          BUAdSDKConfiguration.configuration().useMediation)
      let needsMediationUpgrade = useMediation && !alreadyStartedWithMediation
      if Self.pendingInitCompletions.isEmpty &&
         (Self.sdkInitialized || BUAdSDKManager.state == .start) &&
         !needsMediationUpgrade {
        Self.sdkInitialized = true
        Self.useMediationEnabled = alreadyStartedWithMediation
        BUAdSDKConfiguration.configuration().allowModifyAudioSessionSetting = enableDefaultAudioSession
        BUAdSDKManager.allowModifyAudioSessionSetting(enableDefaultAudioSession)
        self.applyPrivacy(privacy)
        Self.debugLog("init skipped (already started, useMediation=\(Self.useMediationEnabled))")
        completion(.success(()))
        return
      }

      Self.pendingInitCompletions.append(completion)
      guard Self.pendingInitCompletions.count == 1 else {
        self.applyPrivacy(privacy)
        return
      }

      let config = BUAdSDKConfiguration.configuration()
      config.appID = trimmedAppId
      config.useMediation = useMediation
      Self.requestedUseMediation = useMediation
      config.allowModifyAudioSessionSetting = enableDefaultAudioSession
      BUAdSDKManager.allowModifyAudioSessionSetting(enableDefaultAudioSession)
      self.applyPrivacy(privacy)

      Self.initGeneration &+= 1
      let generation = Self.initGeneration
      Self.initWatchdog?.cancel()
      let watchdog = DispatchWorkItem {
        guard Self.initGeneration == generation, !Self.pendingInitCompletions.isEmpty else {
          return
        }
        Self.initWatchdog = nil
        let waiters = Self.pendingInitCompletions
        Self.pendingInitCompletions.removeAll()
        Self.debugLog("init watchdog timeout (\(Self.initTimeoutSeconds)s)")
        let timeoutError = PigeonError(
          code: "timeout",
          message: "CSJ SDK initialization timed out",
          details: nil
        )
        for waiter in waiters {
          waiter(.failure(timeoutError))
        }
      }
      Self.initWatchdog = watchdog
      DispatchQueue.main.asyncAfter(
        deadline: .now() + .seconds(Self.initTimeoutSeconds),
        execute: watchdog
      )

      Self.debugLog("init start (useMediation=\(useMediation), audioSession=\(enableDefaultAudioSession))")
      BUAdSDKManager.start(asyncCompletionHandler: { success, error in
        DispatchQueue.main.async {
          let matchesCurrentMode = !Self.requestedUseMediation || useMediation
          if success {
            Self.sdkInitialized = true
            if useMediation {
              Self.useMediationEnabled = true
            }
            Self.debugLog("init success (sdkVersion=\(BUAdSDKManager.sdkVersion))")
          }
          guard (success && matchesCurrentMode) ||
                  (Self.initGeneration == generation && !Self.pendingInitCompletions.isEmpty) else {
            return
          }
          Self.initWatchdog?.cancel()
          Self.initWatchdog = nil
          let waiters = Self.pendingInitCompletions
          Self.pendingInitCompletions.removeAll()

          if success {
            for waiter in waiters {
              waiter(.success(()))
            }
          } else {
            let nsError = error as NSError?
            let mappedCode = Self.classifyInitErrorCode(nsError)
            Self.debugLog("init failed (code=\(mappedCode), raw=\(nsError?.code ?? -1))")
            let pigeonError = PigeonError(
              code: mappedCode,
              message: nsError?.localizedDescription ?? "BUAdSDKManager.start failed",
              details: nsError.map { "\($0.code)" }
            )
            for waiter in waiters {
              waiter(.failure(pigeonError))
            }
          }
        }
      })
    }
  }

  func updatePrivacy(
    privacy: CsjPrivacyMessage,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      self?.applyPrivacy(privacy)
      completion(.success(()))
    }
  }

  func loadRewardedAd(
    request: CsjLoadRequestMessage,
    completion: @escaping (Result<CsjLoadedAdMessage, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        completion(.failure(PigeonError(
          code: "internal",
          message: "AdkitCsjPlugin instance deallocated",
          details: nil
        )))
        return
      }

      let trimmedUnitId = request.unitId.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedUnitId.isEmpty else {
        completion(.failure(PigeonError(
          code: "invalid_config",
          message: "CSJ unitId must not be empty",
          details: nil
        )))
        return
      }

      guard Self.sdkInitialized || BUAdSDKManager.state == .start else {
        completion(.failure(PigeonError(
          code: "invalid_config",
          message: "CSJ SDK must be initialized before loading ads",
          details: nil
        )))
        return
      }

      let adId = UUID().uuidString
      let model = BURewardedVideoModel()
      model.userId = request.userId ?? ""
      model.extra = request.customData

      let rewardedAd = BUNativeExpressRewardedVideoAd(
        slotID: trimmedUnitId,
        rewardedVideoModel: model
      )

      let holder = CsjAdHolder(
        adId: adId,
        ad: rewardedAd,
        useMediation: Self.useMediationEnabled,
        onLoadResult: { [weak self] result in
          switch result {
          case .success(let message):
            completion(.success(message))
          case .failure(let error):
            self?.releaseAd(adId)
            completion(.failure(error))
          }
        },
        onEvent: { [weak self] event in
          self?.flutterApi?.onAdEvent(event: event) { _ in }
          if event.type == .closed || event.type == .showFailed {
            self?.releaseAd(adId)
          }
        }
      )

      self.ads[adId] = holder
      rewardedAd.delegate = holder
      holder.startLoadWatchdog(timeoutMs: request.timeoutMs)
      Self.debugLog("load start (unitId=\(trimmedUnitId), timeoutMs=\(request.timeoutMs), mediation=\(Self.useMediationEnabled))")
      rewardedAd.loadData()
    }
  }

  func showRewardedAd(
    adId: String,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self, let holder = self.ads[adId] else {
        completion(.failure(PigeonError(
          code: "show_failed",
          message: "Ad not found or already disposed",
          details: nil
        )))
        return
      }

      guard !holder.isShowing else {
        completion(.failure(PigeonError(
          code: "show_failed",
          message: "CSJ ad is already showing",
          details: nil
        )))
        return
      }

      guard holder.isValid else {
        self.releaseAd(adId)
        completion(.failure(PigeonError(
          code: "show_failed",
          message: "CSJ ad is no longer valid",
          details: nil
        )))
        return
      }

      guard let rootVC = Self.topViewController() else {
        completion(.failure(PigeonError(
          code: "show_failed",
          message: "No active UIViewController available to present ad",
          details: nil
        )))
        return
      }

      holder.markShowing()
      let presented = holder.ad.show(fromRootViewController: rootVC)
      Self.debugLog("show called (presented=\(presented), hasShown=\(holder.hasShown))")
      if presented || holder.hasShown {
        completion(.success(()))
      } else {
        self.releaseAd(adId)
        completion(.failure(PigeonError(
          code: "show_failed",
          message: "CSJ showAdFromRootViewController returned false",
          details: nil
        )))
      }
    }
  }

  func reportBidResult(
    adId: String,
    win: Bool,
    secondPriceCents: Double?,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self,
            let holder = self.ads[adId],
            !Self.useMediationEnabled,
            let ecpm = holder.ecpmCents,
            ecpm > 0 else {
        completion(.success(()))
        return
      }
      let price = Self.safeCentsInt(secondPriceCents).map { NSNumber(value: $0) }
      if win {
        holder.ad.win(price)
      } else {
        holder.ad.loss(price, lossReason: "102", winBidder: "other")
      }
      completion(.success(()))
    }
  }

  func disposeAd(
    adId: String,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      self?.releaseAd(adId)
      completion(.success(()))
    }
  }

  private func releaseAd(_ adId: String) {
    if let holder = ads.removeValue(forKey: adId) {
      holder.cleanup()
    }
  }

  private func applyPrivacy(_ privacy: CsjPrivacyMessage) {
    let config = BUAdSDKConfiguration.configuration()
    let personalValue = privacy.personalizedAdsEnabled ? "1" : "0"
    let extJson = "[{\"name\":\"personal_ads_type\",\"value\":\"\(personalValue)\"}]"
    config.userExtData = extJson
    BUAdSDKManager.setUserExtData(extJson)

    let ageGroup: BUAdSDKAgeGroup = privacy.childDirected ? .minor : .adult
    config.ageGroup = ageGroup
    BUAdSDKManager.setAgeGroup(ageGroup)

    // GroMore mediation privacy flags have inverted polarity: 0 = allow, 1 = limit.
    let limitFlag = NSNumber(value: privacy.personalizedAdsEnabled ? 0 : 1)
    config.mediation.limitPersonalAds = limitFlag
    config.mediation.limitProgrammaticAds = limitFlag

    if let trackingAuthorized = privacy.trackingAuthorized {
      config.mediation.forbiddenIDFA = NSNumber(value: trackingAuthorized ? 0 : 1)
      if trackingAuthorized {
        // Setting customIdfa to nil clears _customIdfa and triggers
        // +[CSJAdSDKManager updateCustomIdfa] inside BUAdSDK without
        // referencing ASIdentifierManager in the adapter binary.
        config.customIdfa = nil
      } else {
        config.customIdfa = ""
        BUAdSDKManager.setCustomIDFA("")
      }
    }
  }

  private static func classifyInitErrorCode(_ error: NSError?) -> String {
    guard let error = error else { return "invalid_config" }
    if let urlCode = classifyURLError(error) {
      return urlCode
    }
    return "invalid_config"
  }

  private static func safeCentsInt(_ value: Double?) -> Int? {
    guard let value = value, value.isFinite else { return nil }
    if value <= 0 { return 0 }
    if value >= Double(Int32.max) { return Int(Int32.max) }
    return Int(value.rounded())
  }

  fileprivate static func debugLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    NSLog("[AdKit/CSJ] %@", message())
    #endif
  }

  fileprivate static func classifyURLError(_ error: NSError) -> String? {
    if error.domain == NSURLErrorDomain {
      return error.code == NSURLErrorTimedOut ? "timeout" : "network"
    }
    if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
       underlying.domain == NSURLErrorDomain {
      return underlying.code == NSURLErrorTimedOut ? "timeout" : "network"
    }
    return nil
  }

  private static func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
    let activeScene = scenes.first { $0.activationState == .foregroundActive }
      ?? scenes.first { $0.activationState == .foregroundInactive }
    let keyWindow = activeScene?.windows.first { $0.isKeyWindow }
      ?? activeScene?.windows.first { !$0.isHidden && $0.windowLevel == .normal }
      ?? scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
      ?? (UIApplication.shared.delegate?.window ?? nil)

    var current = keyWindow?.rootViewController
    while let presented = current?.presentedViewController, !presented.isBeingDismissed {
      current = presented
    }
    if current?.isBeingDismissed == true {
      return nil
    }
    return current
  }
}

private final class CsjAdHolder: NSObject, BUMNativeExpressRewardedVideoAdDelegate {
  let adId: String
  let ad: BUNativeExpressRewardedVideoAd
  private let useMediation: Bool
  private var loadCompletion: ((Result<CsjLoadedAdMessage, Error>) -> Void)?
  private var loadWatchdog: DispatchWorkItem?
  private let onEvent: (CsjAdEventMessage) -> Void
  private(set) var ecpmCents: Double?
  private(set) var hasShown = false
  private(set) var isShowing = false
  private var isClosed = false
  private var hasEmittedFailure = false
  private var rewardEmitted = false

  init(
    adId: String,
    ad: BUNativeExpressRewardedVideoAd,
    useMediation: Bool,
    onLoadResult: @escaping (Result<CsjLoadedAdMessage, Error>) -> Void,
    onEvent: @escaping (CsjAdEventMessage) -> Void
  ) {
    self.adId = adId
    self.ad = ad
    self.useMediation = useMediation
    self.loadCompletion = onLoadResult
    self.onEvent = onEvent
  }

  var isValid: Bool {
    if isClosed { return false }
    if useMediation, let mediation = ad.mediation {
      return mediation.isReady
    }
    let rawExp = ad.expireTimestamp
    let expSeconds = rawExp > 1_000_000_000_000 ? rawExp / 1000.0 : rawExp
    return expSeconds <= 0 || Date().timeIntervalSince1970 < expSeconds
  }

  func startLoadWatchdog(timeoutMs: Int64) {
    let clampedMs = min(max(Int64(200), timeoutMs), Int64(300_000)) + 500
    let workItem = DispatchWorkItem { [weak self] in
      guard let self = self, let completion = self.loadCompletion else { return }
      self.loadCompletion = nil
      self.loadWatchdog = nil
      AdkitCsjPlugin.debugLog("load watchdog timeout")
      completion(.failure(PigeonError(
        code: "timeout",
        message: "CSJ native ad load timed out",
        details: nil
      )))
    }
    loadWatchdog = workItem
    DispatchQueue.main.asyncAfter(
      deadline: .now() + .milliseconds(Int(clampedMs)),
      execute: workItem
    )
  }

  func markShowing() {
    isShowing = true
  }

  func cleanup() {
    loadWatchdog?.cancel()
    loadWatchdog = nil
    ad.delegate = nil
    loadCompletion = nil
  }

  func nativeExpressRewardedVideoAdDidLoad(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd
  ) {
    AdkitCsjPlugin.debugLog("delegate DidLoad (mediation=\(useMediation))")
    if useMediation {
      completeLoad(rewardedVideoAd)
    }
  }

  func nativeExpressRewardedVideoAdCallback(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd,
    with nativeExpressVideoType: BUNativeExpressRewardedVideoAdType
  ) {
    AdkitCsjPlugin.debugLog("delegate AdType=\(nativeExpressVideoType.rawValue)")
    if !useMediation && nativeExpressVideoType == .purePlayable {
      completeLoad(rewardedVideoAd)
    }
  }

  func nativeExpressRewardedVideoAdDidDownLoadVideo(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd
  ) {
    AdkitCsjPlugin.debugLog("delegate DidDownLoadVideo")
    completeLoad(rewardedVideoAd)
  }

  func nativeExpressRewardedVideoAdWillVisible(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd
  ) {
    AdkitCsjPlugin.debugLog("delegate WillVisible")
    emitShownIfNeeded()
  }

  func nativeExpressRewardedVideoAdDidVisible(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd
  ) {
    AdkitCsjPlugin.debugLog("delegate DidVisible")
    emitShownIfNeeded()
  }

  func nativeExpressRewardedVideoAdDidClick(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd
  ) {
    AdkitCsjPlugin.debugLog("delegate DidClick")
    emitShownIfNeeded()
    onEvent(CsjAdEventMessage(adId: adId, type: .clicked))
  }

  func nativeExpressRewardedVideoAdServerRewardDidSucceed(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd,
    verify: Bool
  ) {
    AdkitCsjPlugin.debugLog("delegate ServerRewardDidSucceed (verify=\(verify))")
    guard verify, !rewardEmitted else { return }
    rewardEmitted = true
    emitShownIfNeeded()
    let txId: String?
    if let mediaTransId = Self.nonEmptyString(rewardedVideoAd.mediaExt?["trans_id"]) {
      txId = mediaTransId
    } else if useMediation,
              let mediationTradeId = Self.nonEmptyString(rewardedVideoAd.rewardedVideoModel.mediation.tradeId) {
      txId = mediationTradeId
    } else {
      txId = nil
    }
    onEvent(CsjAdEventMessage(
      adId: adId,
      type: .rewarded,
      networkTransId: txId
    ))
  }

  func nativeExpressRewardedVideoAdDidClose(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd
  ) {
    AdkitCsjPlugin.debugLog("delegate DidClose")
    guard !isClosed else { return }
    isClosed = true
    onEvent(CsjAdEventMessage(adId: adId, type: .closed))
  }

  func nativeExpressRewardedVideoAd(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd,
    didFailWithError error: Error?
  ) {
    handleError(error, fallbackCode: loadCompletion != nil ? nil : "show_failed")
  }

  func nativeExpressRewardedVideoAdDidShowFailed(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd,
    error: Error
  ) {
    handleError(error, fallbackCode: "show_failed")
  }

  func nativeExpressRewardedVideoAdViewRenderFail(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd,
    error: Error?
  ) {
    // In GroMore mediation mode, ViewRenderFail may fire as a non-terminal
    // intermediate callback and must not abort presentation.
    guard !useMediation else { return }
    handleError(error, fallbackCode: "show_failed")
  }

  func nativeExpressRewardedVideoAdDidPlayFinish(
    _ rewardedVideoAd: BUNativeExpressRewardedVideoAd,
    didFailWithError error: Error?
  ) {
    // Once hasShown == true, never emit showFailed or tear down early; wait
    // strictly for user dismissal (DidClose).
    if let error = error, !hasShown {
      handleError(error, fallbackCode: "show_failed")
    }
  }

  private func emitShownIfNeeded() {
    guard !hasShown else { return }
    hasShown = true
    onEvent(CsjAdEventMessage(adId: adId, type: .shown))
  }

  private func completeLoad(_ rewardedVideoAd: BUNativeExpressRewardedVideoAd) {
    guard let completion = loadCompletion else { return }
    loadCompletion = nil
    loadWatchdog?.cancel()
    loadWatchdog = nil

    let resolvedEcpm: Double?
    if !useMediation {
      let rawPrice = rewardedVideoAd.mediaExt?["price"]
      let parsed: Double?
      if let number = rawPrice as? NSNumber {
        parsed = number.doubleValue
      } else if let text = rawPrice as? String {
        parsed = Double(text)
      } else {
        parsed = nil
      }
      resolvedEcpm = (parsed != nil && parsed!.isFinite && parsed! > 0) ? parsed : nil
    } else {
      resolvedEcpm = nil
    }
    self.ecpmCents = resolvedEcpm

    completion(.success(CsjLoadedAdMessage(
      adId: adId,
      ecpmCents: resolvedEcpm
    )))
  }

  private func handleError(_ error: Error?, fallbackCode: String?) {
    let nsError = (error as NSError?) ?? NSError(
      domain: "AdkitCsjPlugin",
      code: -1,
      userInfo: [NSLocalizedDescriptionKey: "CSJ SDK error"]
    )
    let mappedCode = Self.mapErrorCode(nsError, fallback: fallbackCode)
    AdkitCsjPlugin.debugLog("delegate error (code=\(mappedCode), raw=\(nsError.code), domain=\(nsError.domain))")

    if let completion = loadCompletion {
      loadCompletion = nil
      loadWatchdog?.cancel()
      loadWatchdog = nil
      completion(.failure(PigeonError(
        code: mappedCode,
        message: nsError.localizedDescription,
        details: "\(nsError.code)"
      )))
      return
    }

    if isShowing && !hasShown && !hasEmittedFailure && !isClosed {
      hasEmittedFailure = true
      onEvent(CsjAdEventMessage(
        adId: adId,
        type: .showFailed,
        errorCode: mappedCode,
        networkErrorCode: "\(nsError.code)",
        errorMessage: nsError.localizedDescription
      ))
    }
  }

  private static func nonEmptyString(_ raw: Any?) -> String? {
    if let text = raw as? String {
      return text.isEmpty ? nil : text
    }
    if let number = raw as? NSNumber {
      return number.stringValue
    }
    return nil
  }

  private static func mapErrorCode(_ error: NSError, fallback: String?) -> String {
    if let urlCode = AdkitCsjPlugin.classifyURLError(error) {
      return urlCode
    }
    switch error.code {
    case -3, 10086, 20001, 40020:
      return "no_fill"
    case -1001, 107, 127, 10002:
      return "timeout"
    case -2, -1009, -1020, 98764:
      return "network"
    case 10001, 40001...40019, 40021...40033, 840041:
      return "invalid_config"
    case 40046:
      return "show_failed"
    default:
      return fallback ?? "internal"
    }
  }
}
