## 0.2.8

* Map GroMore mediation error code `10086` (all ad slots under placement failed to fill) to `no_fill` instead of `internal`.

## 0.2.7

* Track confirmed mediation startup separately from requested `useMediation` so retries after a failed or timed-out mediation upgrade still re-run `BUAdSDKManager.start` instead of falsely taking the fast path.

## 0.2.6

* Ensure `BUAdSDKManager.start` failures during a `useMediation` upgrade propagate immediately to active waiters instead of timing out, and prevent stale non-mediation success callbacks from waking an in-flight mediation upgrade.

## 0.2.5

* Wake active initialization waiters and cancel the watchdog when a late `BUAdSDKManager.start` callback from a prior timed-out attempt succeeds, instead of waiting for another watchdog cycle.

## 0.2.4

* Emit `AdShown` on `nativeExpressRewardedVideoAdWillVisible` to avoid `showTimeout` race conditions when `DidVisible` is delayed.
* Add a 15-second native initialization watchdog with generation guarding so stalled `BUAdSDKManager.start` calls recover cleanly and can be retried.

## 0.2.3

* Add pub.dev `topics` to `pubspec.yaml` for package discoverability.

## 0.2.2

* Re-trigger `BUAdSDKManager.start` when upgrading `useMediation` from `false` to `true` (guarded by `pendingInitCompletions.isEmpty` to prevent concurrent early returns).
* Add zero-overhead `#if DEBUG` `@autoclosure` native lifecycle logs (`[AdKit/CSJ]`) for Xcode debugging without logging sensitive identifiers.

## 0.2.1

* Upgrade iOS `Ads-CN/BUAdSDK` and `Ads-CN/CSJMediation-Only` dependency constraints to `~> 7.9.0.5` (verified with `7.9.0.5`).

## 0.2.0

* **Breaking**: Update to `adkit: ^0.3.0` and bundle `Ads-CN/CSJMediation-Only (~> 7.8.1.3)` alongside `Ads-CN/BUAdSDK (~> 7.8.1.3)`.
* Add `CsjAdapter(useMediation: ...)` support for GroMore single-platform mediation units (suppressing meaningless mediation `ecpm` / bid reporting).
* Coalesce concurrent native SDK initialization calls, sync `childDirected` (`setUserExtData` COPPA) and `ccpaDoNotSell` privacy flags, add native load watchdog timeout cleanup, and enforce 1:1 `AdShown` / `AdClosed` lifecycle pairing and official error code mapping.

## 0.1.1

* Add package-level `example/main.dart` for pub.dev documentation scoring.

## 0.1.0

* Initial iOS implementation of `CsjAdapter` backed by `Ads-CN/BUAdSDK (~> 7.8.1.3)`:
  * SDK initialization via `BUAdSDKConfiguration` + `BUAdSDKManager.startWithAsyncCompletionHandler`.
  * Privacy controls (`personalizedAdsEnabled`, `trackingAuthorized`).
  * Rewarded video load, show, validity check, eCPM/expiration metadata, SSV options (`BURewardedVideoModel`), and client bidding win/loss reporting.
