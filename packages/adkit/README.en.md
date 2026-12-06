# adkit

[简体中文](README.md) | **English**

An open-source, pure-Dart **rewarded video** ad mediation core for Flutter apps.

## Supported Ad Networks & Ecosystem Packages

`adkit` separates the pure-Dart mediation scheduler from native ad network adapters so you only bundle the SDKs you actually use:

| Package | Ad Network | Platforms | Underlying SDK | Description |
| :--- | :--- | :--- | :--- | :--- |
| [`adkit_gdt`](https://pub.dev/packages/adkit_gdt) | Tencent GDT (Youlianghui) | iOS | `GDTMobSDK (~> 4.16.12)` | Tencent GDT rewarded video adapter |
| [`adkit_csj`](https://pub.dev/packages/adkit_csj) | ByteDance CSJ China & GroMore | iOS | `Ads-CN/BUAdSDK + CSJMediation-Only (~> 7.8.1.3)` | ByteDance CSJ & GroMore mediation rewarded video adapter |
| [`adkit_ks`](https://pub.dev/packages/adkit_ks) | Kuaishou Alliance | iOS | `KSAdSDK (~> 5.10.20.1)` | Kuaishou rewarded video adapter |
| [`adkit_fake`](https://pub.dev/packages/adkit_fake) | Programmable Fake | All | None | Programmable fake adapter for unit tests & offline dev |

> Want to integrate another ad network (such as AdMob or Pangle Global)? Implement `RewardedAdapter` and `LoadedRewardedAd` and pass your adapter to `AdKit.initialize`.

## Features

- **Deterministic outcomes**: Every `showRewarded` call returns a single `Future<RewardedOutcome>` (`RewardEarned`, `AdDismissed`, `AdUnavailable`, `AdFailed`).
- **Tiered waterfall & zero-waste `warmUp()`**: Starts strictly from tier `0` on every session and warms up native SDKs without preloading ad creatives—zero low-floor cache cannibalization.
- **Platform routing & remote config**: Route placements by OS platform with asynchronous remote JSON updates and local fallback.
- **Resilience**: Built-in concurrency lock, per-source circuit breaker, and strict total/show timeout budgets.
- **SSV-ready**: Passes `userId` and `customData` through to ad network adapters for server-side verification.
- **Modular**: Pure Dart core with zero native dependencies; install only the ad network adapters you need.

## Installation

Add `adkit` and the adapter packages you need to `pubspec.yaml`:

```yaml
dependencies:
  adkit: ^0.3.0
  adkit_gdt: ^0.2.0 # Optional: Tencent GDT
  adkit_csj: ^0.2.0 # Optional: ByteDance CSJ China & GroMore
  adkit_ks: ^0.2.0 # Optional: Kuaishou Alliance

dev_dependencies:
  adkit_fake: ^0.2.0 # Optional: Local testing
```

## Quick Start

### 1. Define a fallback configuration (same schema as remote JSON)

```dart
final defaultJson = <String, Object?>{
  'version': 1,
  'enabled': true,
  'circuit_breaker': {
    'failure_threshold': 4,
    'cooldown_seconds': 300,
  },
  'placements': {
    'reward_main': {
      'total_timeout_ms': 30000,
      'show_timeout_ms': 5000,
      'routes': [
        {
          'when': {
            'platform': ['ios'],
          },
          'tiers': [
            {
              'parallel': false,
              'load_timeout_ms': 3000,
              'sources': [
                {'network': 'csj', 'unit_id': 'YOUR_CSJ_HIGH_FLOOR_UNIT_ID', 'floor_ecpm': 26000},
              ],
            },
            {
              'parallel': false,
              'load_timeout_ms': 4500,
              'sources': [
                {'network': 'gdt', 'unit_id': 'YOUR_GDT_FALLBACK_UNIT_ID', 'floor_ecpm': 0},
                {'network': 'ks', 'unit_id': 'YOUR_KS_FALLBACK_UNIT_ID', 'floor_ecpm': 0},
              ],
            },
          ],
        },
      ],
    },
  },
};
```

### 2. Initialize and show a rewarded video ad

```dart
import 'package:adkit/adkit.dart';
import 'package:adkit_csj/adkit_csj.dart';
import 'package:adkit_gdt/adkit_gdt.dart';
import 'package:adkit_ks/adkit_ks.dart';

await AdKit.initialize(
  adapters: [
    GdtAdapter(appId: 'YOUR_GDT_APP_ID'),
    CsjAdapter(appId: 'YOUR_CSJ_APP_ID'),
    KsAdapter(appId: 'YOUR_KS_APP_ID'),
  ],
  defaultConfig: AdKitConfig.fromJson(defaultJson),
  // Optional: asynchronous remote config refresh + local cache
  // remoteConfigFetcher: () => fetchRemoteConfig(),
  // configCache: myConfigCache,
);

// Optional: warm up native SDKs when entering a screen with a rewarded ad entry point
await AdKit.instance.warmUp();

// Start a presentation session
final session = AdKit.instance.showRewarded(
  placement: 'reward_main',
  verification: const ServerSideVerification(
    userId: 'user_123',
    customData: 'ticket_abc',
  ),
);

// Optional: observe real-time lifecycle events
final sub = session.events.listen((event) {
  // Forward telemetry or update UI state.
});

final outcome = await session.outcome;
await sub.cancel();

switch (outcome) {
  case RewardEarned(:final networkTransId):
    // Grant reward or poll your backend for S2S verification.
  case AdDismissed():
    // User closed the ad before earning a reward.
  case AdUnavailable(:final reason):
    // No fill, timeout, busy, disabled, or no matching route.
  case AdFailed(:final error):
    // Presentation failure or internal error.
}
```

## Privacy & ATT Updates

Call `updatePrivacy` after user consent or an iOS AppTrackingTransparency (ATT) prompt:

```dart
await AdKit.instance.updatePrivacy(
  const AdPrivacy(
    trackingAuthorized: true,
    gdprConsent: true,
    childDirected: false,
  ),
);
```

## Custom Adapters

To support another ad network, implement `RewardedAdapter` and `LoadedRewardedAd`, then pass your instance to `AdKit.initialize(adapters: [...])`:

```dart
class MyNetworkAdapter implements RewardedAdapter {
  @override
  String get network => 'my_network';

  @override
  Future<void> initialize(AdPrivacy privacy) async {}

  @override
  Future<void> updatePrivacy(AdPrivacy privacy) async {}

  @override
  Future<LoadedRewardedAd> load(RewardedLoadRequest request) async {
    // Load the native ad and return LoadedRewardedAd, or throw AdLoadException.
    throw UnimplementedError();
  }
}
```
