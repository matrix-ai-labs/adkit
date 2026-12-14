## 0.3.4

* Update recommended installation version constraints in `README.md` and `README.en.md` to latest patch releases (`adkit ^0.3.4`, `adkit_gdt ^0.2.4`, `adkit_csj ^0.2.8`, `adkit_ks ^0.2.4`, `adkit_fake ^0.2.1`).

## 0.3.3

* Prevent adapter SDK initialization timeouts from tripping per-unit circuit breakers.

## 0.3.2

* Add pub.dev `topics` to `pubspec.yaml` for package discoverability.

## 0.3.1

* Add `AdLogBuffer` in-memory ring buffer (`maxEntries`, `minLevel`, `onRecord` with exception isolation, and `exportText()` UTC ISO-8601 plain text export) for runtime diagnostics on installed apps.
* Emit structured, redacted end-to-end debug/info logs across `AdKit` and `RewardedScheduler` (initialization, remote config refresh, privacy sync, warm-up, waterfall tier scheduling, load latency/eCPM/circuit-breaker events, auction settlement, presentation lifecycle, and terminal outcomes) without logging sensitive SSV or transaction ID values.

## 0.3.0

* **Breaking**: Replace `AdKit.preload()` and `AdCache` with zero-preload `AdKit.warmUp()` to initialize registered native SDKs concurrently without requesting ad inventory or diluting impression rates.
* **Breaking**: Simplify `LoadedRewardedAd` contract (`show()` is now zero-argument with SSV bound at `load()` time; remove `expiresAt` and `isValid()`).
* **Breaking**: Remove `PlacementConfig.preload` and align production defaults (`totalTimeout`: `30000ms`, `TierConfig.loadTimeout`: `3000ms`, `CircuitBreakerConfig.failureThreshold`: `4`).
* Guarantee strict tier-`0` waterfall entry on every session, immediate `loss + dispose` of parallel auction non-winners, `reportBidResult(win: true)` completion before `show()`, and automatic fallback to `tierIndex + 1` on pre-show failures within remaining `totalTimeout`.
* Enforce strict 1:1 `AdShown` ↔ `AdClosed` event pairing, idempotent `AdRewarded` deduplication, and host callback (`onEvent`, `logger`, `configCache.write`) exception isolation.
* Exempt fallback ad units (`floorEcpm == null || floorEcpm <= 0`) and `network` / `invalidConfig` errors from circuit-breaker tripping, and enforce monotonically non-decreasing `AdKitConfig.version` across cache and remote updates.

## 0.2.4

* Document `adkit_ks` (Kuaishou Alliance / `KSAdSDK`) in supported ad network tables, installation instructions, and quick-start examples in `README.md` / `README.en.md`.

## 0.2.3

* Document supported ad network adapter packages (`adkit_gdt`, `adkit_csj`, `adkit_fake`) with pub.dev links, full quick-start configuration, privacy updates, and custom adapter guide in `README.md` / `README.en.md`.

## 0.2.2

* Add package-level `example/main.dart` for pub.dev documentation scoring.

## 0.2.1

* Preserve original `AdLoadException` error codes when adapter initialization fails.
* Isolate `preload()` in-flight guard per `placement` instead of using a global lock.
* Fall back to a fresh waterfall load within remaining `totalTimeout` if a cached ad fails to show.

## 0.2.0

* **Breaking**: Remove `region` routing parameter from `AdKitClient.showRewarded`, `AdKitClient.preload`, `AdRouteCondition`, and `NoMatchingRouteReason` to simplify configuration and API.
* Enforce shared total load timeout budget across waterfall tiers and dispose late-arriving ads after timeout.
* Set Simplified Chinese `README.md` as default documentation with English `README.en.md`.

## 0.1.0

* Initial release of the pure-Dart rewarded video mediation core:
  * Tiered waterfall scheduling with parallel and sequential loading.
  * Per-unit preloading cache with TTL and validity verification.
  * Per-source circuit breaker and total/show timeout budgets.
  * Platform and region routing with remote config fetching and local fallback.
  * Deterministic `Future<RewardedOutcome>` and broadcast `AdEvent` stream.
  * Server-side verification (SSV) parameter pass-through.
