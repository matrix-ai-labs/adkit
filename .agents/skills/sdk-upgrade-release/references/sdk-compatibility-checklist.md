# Native iOS SDK Compatibility Checklist

Consult this file **only** when an upstream SDK upgrade causes podspec
conflicts, Xcode compilation errors, or new deprecation warnings. Always verify
exact signatures against the installed headers under `example/ios/Pods/`.

## 1. Podspec Pre-flight (All Adapters)

- `platforms.ios` <= `13.0` (AdKit minimum iOS deployment target).
- Subspec names and `.xcframework` / `.bundle` layout unchanged.
- Required system `frameworks`, `libraries`, and `OTHER_LDFLAGS = -ObjC` unchanged.
- `PrivacyInfo.xcprivacy` inside the adapter remains accurate (SDK-level privacy
  declarations come from the upstream SDK bundle/framework).

## 2. CSJ / GroMore (`Ads-CN` -> `AdkitCsjPlugin.swift`)

- **Init**: `BUAdSDKConfiguration.configuration()`, `config.appID`,
  `config.useMediation`, `allowModifyAudioSessionSetting`,
  `BUAdSDKManager.state`, `BUAdSDKManager.start(asyncCompletionHandler:)`.
- **Privacy**: `userExtData`, `ageGroup`,
  `config.mediation.limitPersonalAds`, `limitProgrammaticAds`,
  `forbiddenIDFA`, `customIdfa`.
- **Rewarded Ad & Delegates**: `BUNativeExpressRewardedVideoAd`,
  `BUMNativeExpressRewardedVideoAdDelegate`, `BURewardedVideoModel`,
  `ad.mediation?.isReady`, `nativeExpressRewardedVideoAdWillVisible`,
  `nativeExpressRewardedVideoAdDidVisible`,
  `nativeExpressRewardedVideoAdServerRewardDidSucceed(_:verify:)`,
  `nativeExpressRewardedVideoAdDidShowFailed(_:error:)`,
  `win(_:)` / `loss(_:lossReason:winBidder:)`.

## 3. Tencent GDT (`GDTMobSDK` -> `AdkitGdtPlugin.swift`)

- **Init**: `GDTSDKConfig.initWithAppId(_:)`, `GDTSDKConfig.start(_:)`,
  `enableDefaultAudioSessionSetting(_:)`, `sdkVersion()`.
- **Privacy**: `setPersonalizedState(_:)`, `forbiddenIDFA(_:)`.
- **Rewarded Ad & Delegates**: `GDTRewardVideoAd`,
  `GDTRewardedVideoAdDelegate`, `GDTServerSideVerificationOptions`,
  `rewardAdType()` (`.page` vs video), `isAdValid`, `eCPM()`,
  `gdt_rewardVideoAdWillVisible`, `gdt_rewardVideoAdDidExposed`,
  `gdt_adDidRewardEffective(_:info:)` (`GDT_TRANS_ID`),
  `sendWinNotification(withInfo:)` / `sendLossNotification(withInfo:)`.

## 4. Kuaishou (`KSAdSDK` -> `AdkitKsPlugin.swift`)

- **Init**: `KSAdSDKConfiguration.configuration()`, `config.appId`,
  `KSAdSDKManager.initialized`, `KSAdSDKManager.start(_:)`, `sdkVersion`.
- **Privacy**: `enablePersonalRecommend`, `enableProgrammaticRecommend` (or
  current privacy flags on `KSAdSDKConfiguration`).
- **Rewarded Ad & Delegates**: `KSRewardedVideoAd`,
  `KSRewardedVideoAdDelegate`, `KSRewardedVideoModel`, `isValid`, `ecpm`,
  `rewardedVideoAdWillVisible`, `rewardedVideoAdDidVisible`,
  `rewardedVideoAd(_:hasReward:)` / `extraDict` / `taskType`,
  `reportAdExposureFailed` / bidding win/loss APIs.
