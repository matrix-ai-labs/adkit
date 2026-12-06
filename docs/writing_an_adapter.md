# Writing a Custom Adapter

**English** | [简体中文](zh-CN/writing_an_adapter.md)

Any ad network can be integrated with `adkit` by implementing `RewardedAdapter` and `LoadedRewardedAd` in a standalone package.

## Contract Summary

1. **Adapter (`RewardedAdapter`)**:
   - `network`: Unique lowercase identifier (e.g. `'gdt'`, `'csj'`, `'ks'`, `'pangle'`, `'admob'`).
   - `initialize(AdPrivacy)`: Idempotently initialize the native SDK (merging concurrent callers while initialization is in flight) and apply initial privacy flags.
   - `updatePrivacy(AdPrivacy)`: Propagate updated ATT/GDPR/COPPA flags.
   - `load(RewardedLoadRequest)`: Bind `request.verification` (SSV `userId` and `customData`) at load time and return a `LoadedRewardedAd`, or throw `AdLoadException(AdError(...))`.

2. **Loaded Ad (`LoadedRewardedAd`)**:
   - `source`: The `AdSourceInfo` passed in `RewardedLoadRequest`.
   - `ecpm`: Positive real-time bidding price in unified currency **cents** (`ecpm > 0`), or `null` for fixed-floor waterfall / mediation units or when unavailable.
   - `show()`: Zero-argument presentation method returning a `Stream<AdEvent>`. Must either emit an error *before* `AdShown`, or emit `AdShown`, optional `AdClicked`, optional `AdRewarded`, and strictly pair `AdShown` with `AdClosed` once the user dismisses the full-screen ad.
   - `reportBidResult({required bool win, double? secondPrice})`: Forward win/loss signals (prices in **cents**) when `ecpm != null && ecpm! > 0`; no-op for non-bidding or mediation units.
   - `dispose()`: Detach native delegates (`delegate = nil`) and release native references.
