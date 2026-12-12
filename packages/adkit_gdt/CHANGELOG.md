## 0.2.4

* Wake active initialization waiters and cancel the watchdog when a late `GDTSDKConfig.start` callback from a prior timed-out attempt succeeds, instead of waiting for another watchdog cycle.

## 0.2.3

* Emit `AdShown` on `gdt_rewardVideoAdWillVisible` to avoid `showTimeout` race conditions when `DidExposed` is delayed.
* Add a 15-second native initialization watchdog with generation guarding so stalled `GDTSDKConfig.start` calls recover cleanly and can be retried.

## 0.2.2

* Add pub.dev `topics` to `pubspec.yaml` for package discoverability.

## 0.2.1

* Add zero-overhead `#if DEBUG` `@autoclosure` native lifecycle logs (`[AdKit/GDT]`) for Xcode debugging without logging sensitive identifiers.

## 0.2.0

* **Breaking**: Update to `adkit: ^0.3.0` and default `GdtAdapter.enableDefaultAudioSession` to `true` (`AVAudioSessionCategoryAmbient` + `DuckOthers`).
* Coalesce concurrent native SDK initialization calls, propagate `ccpaDoNotSell` privacy opt-out, add native load watchdog timeout cleanup, guard bid win/loss reporting (`ecpm > 0`), and enforce 1:1 `AdShown` / `AdClosed` lifecycle pairing and official error code mapping.

## 0.1.2

* Add package-level `example/main.dart` for pub.dev documentation scoring.

## 0.1.1

* Update `adkit` dependency constraint to `^0.2.0`.
* Upgrade iOS `GDTMobSDK` dependency constraint to `~> 4.16.12` (verified with `4.16.12`).

## 0.1.0

* Initial iOS implementation of `GdtAdapter` backed by `GDTMobSDK (~> 4.15.70)`:
  * SDK initialization via `GDTSDKConfig.initWithAppId` + `startWithCompletionHandler`.
  * Privacy controls (`personalizedAds`, `trackingAuthorized`).
  * Rewarded video load, show, validity check, eCPM/expiration metadata, SSV options, and bid win/loss reporting.
