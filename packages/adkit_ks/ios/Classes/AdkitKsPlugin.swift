import Flutter
import KSAdSDK
import UIKit

public class AdkitKsPlugin: NSObject, FlutterPlugin, KsHostApi {
  private static var sdkInitialized = false
  private static var initGeneration: UInt64 = 0
  private static var initWatchdog: DispatchWorkItem?
  private static var pendingInitCompletions: [(Result<Void, Error>) -> Void] = []
  private static let initTimeoutSeconds = 15

  private var flutterApi: KsFlutterApi?
  private var ads: [String: KsAdHolder] = [:]

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = AdkitKsPlugin()
    let messenger = registrar.messenger()
    KsHostApiSetup.setUp(binaryMessenger: messenger, api: instance)
    instance.flutterApi = KsFlutterApi(binaryMessenger: messenger)
  }

  func initialize(
    appId: String,
    privacy: KsPrivacyMessage,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        completion(.failure(PigeonError(
          code: "internal",
          message: "AdkitKsPlugin instance deallocated",
          details: nil
        )))
        return
      }

      let trimmedAppId = appId.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedAppId.isEmpty else {
        completion(.failure(PigeonError(
          code: "invalid_config",
          message: "KS appId must not be empty",
          details: nil
        )))
        return
      }

      if Self.sdkInitialized || KSAdSDKManager.initialized {
        Self.sdkInitialized = true
        self.applyPrivacy(privacy, to: KSAdSDKConfiguration.configuration())
        completion(.success(()))
        return
      }

      Self.pendingInitCompletions.append(completion)
      guard Self.pendingInitCompletions.count == 1 else {
        self.applyPrivacy(privacy, to: KSAdSDKConfiguration.configuration())
        return
      }

      let config = KSAdSDKConfiguration.configuration()
      config.appId = trimmedAppId
      self.applyPrivacy(privacy, to: config)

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
          message: "KS SDK initialization timed out",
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

      Self.debugLog("init start")
      KSAdSDKManager.start { success, error in
        DispatchQueue.main.async {
          if success {
            Self.sdkInitialized = true
            Self.debugLog("init success (sdkVersion=\(KSAdSDKManager.sdkVersion))")
          }
          guard success || (Self.initGeneration == generation && !Self.sdkInitialized) else { return }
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
            let mappedCode = nsError.flatMap(Self.classifyURLError) ?? "invalid_config"
            Self.debugLog("init failed (code=\(mappedCode), raw=\(nsError?.code ?? -1))")
            let pigeonError = PigeonError(
              code: mappedCode,
              message: nsError?.localizedDescription ?? "KSAdSDKManager.start failed",
              details: nsError.map { "\($0.code)" }
            )
            for waiter in waiters {
              waiter(.failure(pigeonError))
            }
          }
        }
      }
    }
  }

  func updatePrivacy(
    privacy: KsPrivacyMessage,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      let config = KSAdSDKConfiguration.configuration()
      self?.applyPrivacy(privacy, to: config)
      completion(.success(()))
    }
  }

  func loadRewardedAd(
    request: KsLoadRequestMessage,
    completion: @escaping (Result<KsLoadedAdMessage, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        completion(.failure(PigeonError(
          code: "internal",
          message: "AdkitKsPlugin instance deallocated",
          details: nil
        )))
        return
      }

      let trimmedUnitId = request.unitId.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedUnitId.isEmpty else {
        completion(.failure(PigeonError(
          code: "invalid_config",
          message: "KS unitId must not be empty",
          details: nil
        )))
        return
      }

      guard Self.sdkInitialized || KSAdSDKManager.initialized else {
        completion(.failure(PigeonError(
          code: "invalid_config",
          message: "KS SDK must be initialized before loading ads",
          details: nil
        )))
        return
      }

      let adId = UUID().uuidString
      let model = KSRewardedVideoModel()
      model.userId = request.userId ?? ""
      if let customData = request.customData {
        model.extra = customData
      }

      let rewardedAd = KSRewardedVideoAd(
        posId: trimmedUnitId,
        rewardedVideoModel: model
      )
      rewardedAd.shouldMuted = request.videoMuted

      let holder = KsAdHolder(
        adId: adId,
        ad: rewardedAd,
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

      rewardedAd.delegate = holder
      self.ads[adId] = holder
      holder.startLoadWatchdog(timeoutMs: request.timeoutMs)
      Self.debugLog("load start (unitId=\(trimmedUnitId), timeoutMs=\(request.timeoutMs))")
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
          message: "KSRewardedVideoAd is already showing",
          details: nil
        )))
        return
      }

      guard holder.isValid else {
        self.releaseAd(adId)
        completion(.failure(PigeonError(
          code: "show_failed",
          message: "KSRewardedVideoAd is not valid",
          details: nil
        )))
        return
      }

      guard let rootVC = Self.topViewController() else {
        completion(.failure(PigeonError(
          code: "show_failed",
          message: "Unable to locate rootViewController",
          details: nil
        )))
        return
      }

      holder.markShowing()
      let shown = holder.ad.show(fromRootViewController: rootVC)
      Self.debugLog("show called (presented=\(shown), hasShown=\(holder.hasShown))")
      if !shown && !holder.hasShown {
        self.releaseAd(adId)
        completion(.failure(PigeonError(
          code: "show_failed",
          message: "KSRewardedVideoAd.showAd returned false",
          details: nil
        )))
        return
      }
      completion(.success(()))
    }
  }

  func reportBidResult(
    adId: String,
    win: Bool,
    secondPriceCents: Double?,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let holder = self?.ads[adId] else {
        completion(.success(()))
        return
      }
      let ecpm = holder.ad.ecpm
      if ecpm > 0 {
        if win {
          if let lossPrice = Self.safeCentsInt(secondPriceCents) {
            holder.ad.setBidEcpm(ecpm, highestLossEcpm: lossPrice)
          } else {
            holder.ad.setBidEcpm(ecpm)
          }
        } else {
          let param = KSAdExposureReportParam()
          if let winPrice = Self.safeCentsInt(secondPriceCents) {
            param.winEcpm = UInt(winPrice)
          }
          param.adnType = .other
          param.adnName = KSAdADNNameOther
          holder.ad.reportAdExposureFailed(.bidFailed, reportParam: param)
        }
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

  private func applyPrivacy(
    _ privacy: KsPrivacyMessage,
    to config: KSAdSDKConfiguration
  ) {
    config.setEnablePersonalRecommend(privacy.personalizedAdsEnabled)
    config.setEnableProgrammaticRecommend(privacy.personalizedAdsEnabled)
    KSAdSDKManager.setEnablePersonalRecommend(privacy.personalizedAdsEnabled)
    KSAdSDKManager.setEnableProgrammaticRecommend(privacy.personalizedAdsEnabled)

    if let trackingAuthorized = privacy.trackingAuthorized {
      let block: IdfaBlock = trackingAuthorized ? { nil } : { "" }
      config.setIdfaBlock(block)
      KSAdSDKManager.setIdfaBlock(block)
    }
  }

  private static func safeCentsInt(_ value: Double?) -> Int? {
    guard let value = value, value.isFinite else { return nil }
    if value <= 0 { return 0 }
    if value >= Double(Int32.max) { return Int(Int32.max) }
    return Int(value.rounded())
  }

  fileprivate static func debugLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    NSLog("[AdKit/KS] %@", message())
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

private final class KsAdHolder: NSObject, KSRewardedVideoAdDelegate {
  let adId: String
  let ad: KSRewardedVideoAd
  private var loadCompletion: ((Result<KsLoadedAdMessage, Error>) -> Void)?
  private var loadWatchdog: DispatchWorkItem?
  private let onEvent: (KsAdEventMessage) -> Void
  private(set) var hasShown = false
  private(set) var isShowing = false
  private var isClosed = false
  private var hasEmittedFailure = false
  private var rewardEmitted = false

  init(
    adId: String,
    ad: KSRewardedVideoAd,
    onLoadResult: @escaping (Result<KsLoadedAdMessage, Error>) -> Void,
    onEvent: @escaping (KsAdEventMessage) -> Void
  ) {
    self.adId = adId
    self.ad = ad
    self.loadCompletion = onLoadResult
    self.onEvent = onEvent
  }

  var isValid: Bool {
    return !isClosed && ad.isValid
  }

  func startLoadWatchdog(timeoutMs: Int64) {
    let clampedMs = min(max(Int64(200), timeoutMs), Int64(300_000)) + 500
    let workItem = DispatchWorkItem { [weak self] in
      guard let self = self, let completion = self.loadCompletion else { return }
      self.loadCompletion = nil
      self.loadWatchdog = nil
      AdkitKsPlugin.debugLog("load watchdog timeout")
      completion(.failure(PigeonError(
        code: "timeout",
        message: "KS native ad load timed out",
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

  func rewardedVideoAdVideoDidLoad(_ rewardedVideoAd: KSRewardedVideoAd) {
    AdkitKsPlugin.debugLog("delegate VideoDidLoad (ecpm=\(rewardedVideoAd.ecpm))")
    guard let completion = loadCompletion else { return }
    loadCompletion = nil
    loadWatchdog?.cancel()
    loadWatchdog = nil
    let ecpm = rewardedVideoAd.ecpm
    completion(.success(KsLoadedAdMessage(
      adId: adId,
      ecpmCents: ecpm > 0 ? Double(ecpm) : nil
    )))
  }

  func rewardedVideoAd(_ rewardedVideoAd: KSRewardedVideoAd, didFailWithError error: Error?) {
    let nsError = error as NSError?
    AdkitKsPlugin.debugLog("delegate didFailWithError (raw=\(nsError?.code ?? -1), domain=\(nsError?.domain ?? "nil"))")
    if let completion = loadCompletion {
      let mapped = Self.mapError(nsError, fallback: nil)
      loadCompletion = nil
      loadWatchdog?.cancel()
      loadWatchdog = nil
      completion(.failure(PigeonError(
        code: mapped.code,
        message: mapped.message,
        details: mapped.networkCode
      )))
      return
    }
    if isShowing && !hasShown && !hasEmittedFailure && !isClosed {
      hasEmittedFailure = true
      let mapped = Self.mapError(nsError, fallback: "show_failed")
      onEvent(KsAdEventMessage(
        adId: adId,
        type: .showFailed,
        errorCode: mapped.code,
        networkErrorCode: mapped.networkCode,
        errorMessage: mapped.message
      ))
    }
  }

  func rewardedVideoAdWillVisible(_ rewardedVideoAd: KSRewardedVideoAd) {
    AdkitKsPlugin.debugLog("delegate WillVisible")
    emitShownIfNeeded()
  }

  func rewardedVideoAdDidVisible(_ rewardedVideoAd: KSRewardedVideoAd) {
    AdkitKsPlugin.debugLog("delegate DidVisible")
    emitShownIfNeeded()
  }

  func rewardedVideoAdDidClick(_ rewardedVideoAd: KSRewardedVideoAd) {
    AdkitKsPlugin.debugLog("delegate DidClick")
    emitShownIfNeeded()
    onEvent(KsAdEventMessage(adId: adId, type: .clicked))
  }

  func rewardedVideoAd(_ rewardedVideoAd: KSRewardedVideoAd, hasReward: Bool) {
    let transId = Self.extractTransId(from: rewardedVideoAd, extraDict: nil)
    emitRewardIfNeeded(hasReward: hasReward, transId: transId)
  }

  func rewardedVideoAd(
    _ rewardedVideoAd: KSRewardedVideoAd,
    hasReward: Bool,
    extraDict: [AnyHashable: Any]
  ) {
    let transId = Self.extractTransId(from: rewardedVideoAd, extraDict: extraDict)
    emitRewardIfNeeded(hasReward: hasReward, transId: transId)
  }

  func rewardedVideoAd(
    _ rewardedVideoAd: KSRewardedVideoAd,
    hasReward: Bool,
    taskType: KSAdRewardTaskType,
    currentTaskType: KSAdRewardTaskType
  ) {
    let transId = Self.extractTransId(from: rewardedVideoAd, extraDict: nil)
    emitRewardIfNeeded(hasReward: hasReward, transId: transId)
  }

  func rewardedVideoAdDidClose(_ rewardedVideoAd: KSRewardedVideoAd) {
    AdkitKsPlugin.debugLog("delegate DidClose")
    guard !isClosed else { return }
    isClosed = true
    onEvent(KsAdEventMessage(adId: adId, type: .closed))
  }

  func rewardedVideoAdDidPlayFinish(_ rewardedVideoAd: KSRewardedVideoAd, didFailWithError error: Error?) {
    // Once hasShown == true, never emit showFailed or tear down early; wait
    // strictly for user dismissal (rewardedVideoAdDidClose).
    guard let error = error as NSError?,
          isShowing && !hasShown && !hasEmittedFailure && !isClosed else {
      return
    }
    hasEmittedFailure = true
    let mapped = Self.mapError(error, fallback: "show_failed")
    onEvent(KsAdEventMessage(
      adId: adId,
      type: .showFailed,
      errorCode: mapped.code,
      networkErrorCode: mapped.networkCode,
      errorMessage: mapped.message
    ))
  }

  private func emitShownIfNeeded() {
    guard !hasShown else { return }
    hasShown = true
    onEvent(KsAdEventMessage(adId: adId, type: .shown))
  }

  private func emitRewardIfNeeded(hasReward: Bool, transId: String?) {
    AdkitKsPlugin.debugLog("delegate reward (hasReward=\(hasReward), hasTransId=\(transId != nil))")
    guard hasReward, !rewardEmitted else { return }
    rewardEmitted = true
    emitShownIfNeeded()
    onEvent(KsAdEventMessage(
      adId: adId,
      type: .rewarded,
      networkTransId: transId
    ))
  }

  private static func extractTransId(
    from rewardedVideoAd: KSRewardedVideoAd,
    extraDict: [AnyHashable: Any]?
  ) -> String? {
    if let tx = nonEmptyString(extraDict?["transId"]) {
      return tx
    }
    if let tx = nonEmptyString(extraDict?["trans_id"]) {
      return tx
    }
    let mediaExtra = rewardedVideoAd.mediaExtraInfo
    if let tx = nonEmptyString(mediaExtra["transId"]) {
      return tx
    }
    if let tx = nonEmptyString(mediaExtra["trans_id"]) {
      return tx
    }
    return nil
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

  private static func mapError(
    _ error: NSError?,
    fallback: String?
  ) -> (code: String, message: String, networkCode: String?) {
    let nsCode = error?.code
    let networkCode = nsCode.map { "\($0)" }
    let message = error?.localizedDescription ?? "KS SDK error"

    if let error = error, let urlCode = AdkitKsPlugin.classifyURLError(error) {
      return (urlCode, message, networkCode)
    }

    let code: String
    switch nsCode {
    case 40003, 100006, 130001:
      code = "no_fill"
    case 40001:
      code = "network"
    case 40008, 100001, 100003,
         310001, 310002, 310003, 310004, 310005,
         320002, 320003,
         330001, 330002, 330003, 330004, 330010:
      code = "invalid_config"
    case 50001, 50002:
      code = "show_failed"
    default:
      code = fallback ?? "internal"
    }
    return (code, message, networkCode)
  }
}
