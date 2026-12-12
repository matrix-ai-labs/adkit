## 0.2.1

* Add pub.dev `topics` to `pubspec.yaml` for package discoverability.

## 0.2.0

* **Breaking**: Update to `adkit: ^0.3.0` (`LoadedRewardedAd.show()` zero-argument contract; remove `FakeAdBehavior.ttl`, `FakeAdBehavior.isValid`, `FakeRewardedAdapter.now`, `FakeLoadedRewardedAd.expiresAt`, and `FakeLoadedRewardedAd.lastVerification`).
* Add `initDelay`, `eventTrace`, `bidReportDelay`, `closeDelay`, `midPlayError`, `omitClosedEvent`, `prematureCloseBeforeShow`, `rewardBeforeShow`, and `FakeLoadedRewardedAd.verification` for testing concurrency, bid ordering, and lifecycle edge cases.

## 0.1.2

* Add package-level `example/main.dart` for pub.dev documentation scoring.

## 0.1.1

* Update `adkit` dependency constraint to `^0.2.0`.
* Set Simplified Chinese `README.md` as default documentation with English `README.en.md`.

## 0.1.0

* Initial release of `adkit_fake` with programmable load/show behaviors,
  validity toggling, latency simulation, and bid result recording.
