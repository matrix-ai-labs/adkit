## 0.2.4

* Wake active initialization waiters and cancel the watchdog when a late `KSAdSDKManager.start` callback from a prior timed-out attempt succeeds, instead of waiting for another watchdog cycle.

## 0.2.3

* Emit `AdShown` on `rewardedVideoAdWillVisible` to avoid `showTimeout` race conditions when `DidVisible` is delayed.
* Add a 15-second native initialization watchdog with generation guarding so stalled `KSAdSDKManager.start` calls recover cleanly and can be retried.

## 0.2.2

* Add pub.dev `topics` to `pubspec.yaml` for package discoverability.

## 0.2.1

* Add zero-overhead `#if DEBUG` `@autoclosure` native lifecycle logs (`[AdKit/KS]`) for Xcode debugging without logging sensitive identifiers.

## 0.2.0

* **Breaking**: Update to `adkit: ^0.3.0`.
* Coalesce concurrent native `KSAdSDKManager.start` calls, propagate `ccpaDoNotSell` privacy opt-out, add native load watchdog timeout cleanup, guard bid win/loss reporting (`ecpm > 0`), and enforce 1:1 `AdShown` / `AdClosed` lifecycle pairing and official `KSAdErrorCode` mapping.

## 0.1.0

* Initial Kuaishou Alliance (`KSAdSDK`) iOS rewarded video adapter for `adkit`.
