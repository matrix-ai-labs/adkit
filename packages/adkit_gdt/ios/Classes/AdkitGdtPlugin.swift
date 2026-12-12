import Flutter
import GDTMobSDK
import UIKit

public class AdkitGdtPlugin: NSObject, FlutterPlugin, GdtHostApi {
  private static var appIdRegistered = false
  private static var sdkInitialized = false
  private static var initGeneration: UInt64 = 0
  private static var initWatchdog: DispatchWorkItem?
  private static var pendingInitCompletions: [(Result<Void, Error>) -> Void] = []
  private static let initTimeoutSeconds = 15

  private var flutterApi: GdtFlutterApi?
  private var ads: [String: GdtAdHolder] = [:]

  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = AdkitGdtPlugin()
    let messenger = registrar.messenger()
    GdtHostApiSetup.setUp(binaryMessenger: messenger, api: instance)
    instance.flutterApi = GdtFlutterApi(binaryMessenger: messenger)
  }

  func initialize(
    appId: String,
    privacy: GdtPrivacyMessage,
    enableDefaultAudioSession: Bool,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        completion(.failure(PigeonError(
          code: "internal",
          message: "AdkitGdtPlugin instance deallocated",
          details: nil
        )))
        return
      }

      let trimmedAppId = appId.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedAppId.isEmpty else {
        completion(.failure(PigeonError(
          code: "invalid_config",
          message: "GDT appId must not be empty",
          details: nil
        )))
        return
      }

      if Self.sdkInitialized {
        self.applyPrivacy(privacy)
        GDTSDKConfig.enableDefaultAudioSessionSetting(enableDefaultAudioSession)
        completion(.success(()))
        return
      }

      Self.pendingInitCompletions.append(completion)
      guard Self.pendingInitCompletions.count == 1 else {
        self.applyPrivacy(privacy)
        return
      }

      self.applyPrivacy(privacy)
      GDTSDKConfig.enableDefaultAudioSessionSetting(enableDefaultAudioSession)

      if !Self.appIdRegistered {
        guard GDTSDKConfig.initWithAppId(trimmedAppId) else {
          let waiters = Self.pendingInitCompletions
          Self.pendingInitCompletions.removeAll()
          let error = PigeonError(
            code: "invalid_config",
            message: "GDTSDKConfig.initWithAppId returned false",
            details: nil
          )
          for waiter in waiters {
            waiter(.failure(error))
          }
          return
        }
        Self.appIdRegistered = true
      }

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
          message: "GDT SDK initialization timed out",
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

      Self.debugLog("init start (audioSession=\(enableDefaultAudioSession))")
      GDTSDKConfig.start { success, error in
        DispatchQueue.main.async {
          if success {
            Self.sdkInitialized = true
            Self.debugLog("init success (sdkVersion=\(GDTSDKConfig.sdkVersion() ?? "unknown"))")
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
              message: nsError?.localizedDescription ?? "GDTSDKConfig.start failed",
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
    privacy: GdtPrivacyMessage,
    completion: @escaping (Result<Void, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      self?.applyPrivacy(privacy)
      completion(.success(()))
    }
  }

  func loadRewardedAd(
    request: GdtLoadRequestMessage,
    completion: @escaping (Result<GdtLoadedAdMessage, Error>) -> Void
  ) {
    DispatchQueue.main.async { [weak self] in
      guard let self = self else {
        completion(.failure(PigeonError(
          code: "internal",
          message: "AdkitGdtPlugin instance deallocated",
          details: nil
        )))
        return
      }

      let trimmedUnitId = request.unitId.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !trimmedUnitId.isEmpty else {
        completion(.failure(PigeonError(
          code: "invalid_config",
          message: "GDT unitId must not be empty",
          details: nil
        )))
        return
      }

      guard Self.sdkInitialized else {
        completion(.failure(PigeonError(
          code: "invalid_config",
          message: "GDT SDK must be initialized before loading ads",
          details: nil
        )))
        return
      }

      let adId = UUID().uuidString
      let rewardedAd = GDTRewardVideoAd(placementId: trimmedUnitId)
      rewardedAd.videoMuted = request.videoMuted

      if request.userId != nil || request.customData != nil {
        let ssv = GDTServerSideVerificationOptions()
        ssv.userIdentifier = request.userId
        ssv.customRewardString = request.customData
        rewardedAd.serverSideVerificationOptions = ssv
      }

      let holder = GdtAdHolder(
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

      self.ads[adId] = holder
      rewardedAd.delegate = holder
      holder.startLoadWatchdog(timeoutMs: request.timeoutMs)
      Self.debugLog("load start (unitId=\(trimmedUnitId), timeoutMs=\(request.timeoutMs))")
      rewardedAd.load()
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
          message: "GDT ad is already showing",
          details: nil
        )))
        return
      }

      guard holder.isValid else {
        self.releaseAd(adId)
        completion(.failure(PigeonError(
          code: "show_failed",
          message: "GDT ad is no longer valid",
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
          message: "GDT showAd returned false",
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
      guard let holder = self?.ads[adId] else {
        completion(.success(()))
        return
      }
      let ecpm = holder.ad.eCPM()
      if ecpm > 0 {
        if win {
          let lossPrice = Self.safeCentsInt(secondPriceCents) ?? 0
          let info: [String: Any] = [
            GDT_M_W_E_COST_PRICE: NSNumber(value: ecpm),
            GDT_M_W_H_LOSS_PRICE: NSNumber(value: lossPrice),
          ]
          holder.ad.sendWinNotification(withInfo: info)
        } else {
          var info: [String: Any] = [
            GDT_M_L_LOSS_REASON: NSNumber(value: GDTAdBiddingLossReason.lowPrice.rawValue),
            GDT_M_ADNID: "2",
          ]
          if let winPrice = Self.safeCentsInt(secondPriceCents) {
            info[GDT_M_L_WIN_PRICE] = NSNumber(value: winPrice)
          }
          holder.ad.sendLossNotification(withInfo: info)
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

  private func applyPrivacy(_ privacy: GdtPrivacyMessage) {
    GDTSDKConfig.setPersonalizedState(privacy.personalizedAdsEnabled ? 0 : 1)
    if let trackingAuthorized = privacy.trackingAuthorized {
      GDTSDKConfig.forbiddenIDFA(!trackingAuthorized)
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
    NSLog("[AdKit/GDT] %@", message())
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

private final class GdtAdHolder: NSObject, GDTRewardedVideoAdDelegate {
  let adId: String
  let ad: GDTRewardVideoAd
  private var loadCompletion: ((Result<GdtLoadedAdMessage, Error>) -> Void)?
  private var loadWatchdog: DispatchWorkItem?
  private let onEvent: (GdtAdEventMessage) -> Void
  private(set) var hasShown = false
  private(set) var isShowing = false
  private var isClosed = false
  private var hasEmittedFailure = false
  private var rewardEmitted = false

  init(
    adId: String,
    ad: GDTRewardVideoAd,
    onLoadResult: @escaping (Result<GdtLoadedAdMessage, Error>) -> Void,
    onEvent: @escaping (GdtAdEventMessage) -> Void
  ) {
    self.adId = adId
    self.ad = ad
    self.loadCompletion = onLoadResult
    self.onEvent = onEvent
  }

  var isValid: Bool {
    return !isClosed && ad.isAdValid
  }

  func startLoadWatchdog(timeoutMs: Int64) {
    let clampedMs = min(max(Int64(200), timeoutMs), Int64(300_000)) + 500
    let workItem = DispatchWorkItem { [weak self] in
      guard let self = self, let completion = self.loadCompletion else { return }
      self.loadCompletion = nil
      self.loadWatchdog = nil
      AdkitGdtPlugin.debugLog("load watchdog timeout")
      completion(.failure(PigeonError(
        code: "timeout",
        message: "GDT native ad load timed out",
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

  func gdt_rewardVideoAdDidLoad(_ rewardedVideoAd: GDTRewardVideoAd) {
    AdkitGdtPlugin.debugLog("delegate DidLoad (rewardAdType=\(rewardedVideoAd.rewardAdType().rawValue))")
    // Page-browsing rewarded ads (GDTRewardAdTypePage) have no video stream to
    // download and are ready immediately upon DidLoad.
    if rewardedVideoAd.rewardAdType() == .page {
      completeLoad(rewardedVideoAd)
    }
  }

  func gdt_rewardVideoAdVideoDidLoad(_ rewardedVideoAd: GDTRewardVideoAd) {
    AdkitGdtPlugin.debugLog("delegate VideoDidLoad (ecpm=\(rewardedVideoAd.eCPM()))")
    completeLoad(rewardedVideoAd)
  }

  func gdt_rewardVideoAdWillVisible(_ rewardedVideoAd: GDTRewardVideoAd) {
    AdkitGdtPlugin.debugLog("delegate WillVisible")
    emitShownIfNeeded()
  }

  func gdt_rewardVideoAdDidExposed(_ rewardedVideoAd: GDTRewardVideoAd) {
    AdkitGdtPlugin.debugLog("delegate DidExposed")
    emitShownIfNeeded()
  }

  func gdt_rewardVideoAdDidClicked(_ rewardedVideoAd: GDTRewardVideoAd) {
    AdkitGdtPlugin.debugLog("delegate DidClicked")
    emitShownIfNeeded()
    onEvent(GdtAdEventMessage(adId: adId, type: .clicked))
  }

  @objc(gdt_adDidRewardEffective:info:)
  func gdt_adDidRewardEffective(
    _ adInstance: (any GDTAdProtocol)?,
    info: [AnyHashable: Any]?
  ) {
    AdkitGdtPlugin.debugLog("delegate DidRewardEffective (hasTransId=\(Self.nonEmptyString(info?["GDT_TRANS_ID"]) != nil))")
    guard !rewardEmitted else { return }
    rewardEmitted = true
    emitShownIfNeeded()
    let txId = Self.nonEmptyString(info?["GDT_TRANS_ID"])
    onEvent(GdtAdEventMessage(
      adId: adId,
      type: .rewarded,
      networkTransId: txId
    ))
  }

  func gdt_rewardVideoAdDidClose(_ rewardedVideoAd: GDTRewardVideoAd) {
    AdkitGdtPlugin.debugLog("delegate DidClose")
    guard !isClosed else { return }
    isClosed = true
    onEvent(GdtAdEventMessage(adId: adId, type: .closed))
  }

  func gdt_rewardVideoAd(_ rewardedVideoAd: GDTRewardVideoAd, didFailWithError error: Error) {
    let nsError = error as NSError
    AdkitGdtPlugin.debugLog("delegate didFailWithError (raw=\(nsError.code), domain=\(nsError.domain))")
    if let completion = loadCompletion {
      let mappedCode = Self.mapErrorCode(nsError, fallback: nil)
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

    // Once hasShown == true, never emit showFailed or tear down early; wait
    // strictly for user dismissal (gdt_rewardVideoAdDidClose).
    if isShowing && !hasShown && !hasEmittedFailure && !isClosed {
      hasEmittedFailure = true
      let mappedCode = Self.mapErrorCode(nsError, fallback: "show_failed")
      onEvent(GdtAdEventMessage(
        adId: adId,
        type: .showFailed,
        errorCode: mappedCode,
        networkErrorCode: "\(nsError.code)",
        errorMessage: nsError.localizedDescription
      ))
    }
  }

  private func emitShownIfNeeded() {
    guard !hasShown else { return }
    hasShown = true
    onEvent(GdtAdEventMessage(adId: adId, type: .shown))
  }

  private func completeLoad(_ rewardedVideoAd: GDTRewardVideoAd) {
    guard let completion = loadCompletion else { return }
    loadCompletion = nil
    loadWatchdog?.cancel()
    loadWatchdog = nil

    let ecpm = rewardedVideoAd.eCPM()
    completion(.success(GdtLoadedAdMessage(
      adId: adId,
      ecpmCents: ecpm > 0 ? Double(ecpm) : nil
    )))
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
    if let urlCode = AdkitGdtPlugin.classifyURLError(error) {
      return urlCode
    }
    switch error.code {
    case 5004, 5005, 5009, 5013, 5014, 100135, 102006, 109502:
      return "no_fill"
    case 3001, 3003, 5002:
      return "network"
    case 3002:
      return "timeout"
    case 4001, 4002, 4003, 4014, 4016, 100133:
      return "invalid_config"
    default:
      return isShowError(error.code) ? "show_failed" : (fallback ?? "internal")
    }
  }

  private static func isShowError(_ code: Int) -> Bool {
    return code == 5003 || code == 5012 || code == 5027
  }
}
