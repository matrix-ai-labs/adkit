[简体中文](README.md) | **English**

# AdKit

[![CI](https://github.com/matrix-ai-labs/adkit/actions/workflows/ci.yml/badge.svg)](https://github.com/matrix-ai-labs/adkit/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

An open-source, modular **rewarded video** ad mediation suite for Flutter.

## Packages

| Package | Description | Status |
|---|---|---|
| [`adkit`](packages/adkit/README.en.md) | Pure-Dart mediation core (tiered waterfall, SDK warm-up, smart circuit breaker, SSV) | `0.3.1` |
| [`adkit_gdt`](packages/adkit_gdt/README.en.md) | Tencent GDT (`GDTMobSDK`) iOS adapter | `0.2.1` |
| [`adkit_csj`](packages/adkit_csj/README.en.md) | CSJ China & GroMore mediation (`Ads-CN`) iOS adapter | `0.2.2` |
| [`adkit_ks`](packages/adkit_ks/README.en.md) | Kuaishou Alliance (`KSAdSDK`) iOS adapter | `0.2.1` |
| [`adkit_fake`](packages/adkit_fake/README.en.md) | Programmable fake adapter for unit & widget tests | `0.2.0` |
| `adkit_pangle` | Pangle Global (`Ads-Global`) iOS adapter | Planned (P3) |
| `adkit_admob` | Google AdMob iOS adapter | Planned (P5) |

## Features

- **Deterministic API**: `showRewarded()` returns an `AdSession` with a single `Future<RewardedOutcome>` (`RewardEarned`, `AdDismissed`, `AdUnavailable`, `AdFailed`) and a broadcast `Stream<AdEvent>`.
- **Tiered Waterfall & Zero-Waste `warmUp()`**: Every session starts strictly from tier `0` (highest floor price), paired with lightweight `warmUp()` SDK initialization—zero low-floor cache cannibalization and zero wasted impressions.
- **Platform Routing**: Route placements by OS via remote JSON config with local fallback.
- **S2S Verification Ready**: Built-in `ServerSideVerification` (`userId`, `customData`) pass-through.
- **Modular & Testable**: Pure-Dart scheduling core with zero native dependencies; test your host app offline with `adkit_fake`.

## Quick Start

```dart
await AdKit.initialize(
  adapters: [
    GdtAdapter(appId: 'YOUR_GDT_APP_ID'),
  ],
  defaultConfig: AdKitConfig.fromJson(defaultConfigJson),
);

final session = AdKit.instance.showRewarded(
  placement: 'reward_main',
  verification: const ServerSideVerification(
    userId: 'user_123',
    customData: 'ticket_abc',
  ),
);

final outcome = await session.outcome;
switch (outcome) {
  case RewardEarned(:final networkTransId):
    // Verify ticket on your backend.
  case AdDismissed():
    // Closed without earning reward.
  case AdUnavailable(:final reason):
    // Handle noFill, timeout, busy, disabled, or noMatchingRoute.
  case AdFailed(:final error):
    // Handle presentation failure.
}
```

## Documentation

- [iOS Integration Guide](docs/integration.md)
- [Server-Side Verification (S2S)](docs/server_side_verification.md)
- [Writing a Custom Adapter](docs/writing_an_adapter.md)
- [Contributing](CONTRIBUTING.md)
