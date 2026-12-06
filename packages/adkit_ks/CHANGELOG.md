## 0.2.0

* **Breaking**: Update to `adkit: ^0.3.0`.
* Coalesce concurrent native `KSAdSDKManager.start` calls, propagate `ccpaDoNotSell` privacy opt-out, add native load watchdog timeout cleanup, guard bid win/loss reporting (`ecpm > 0`), and enforce 1:1 `AdShown` / `AdClosed` lifecycle pairing and official `KSAdErrorCode` mapping.

## 0.1.0

* Initial Kuaishou Alliance (`KSAdSDK`) iOS rewarded video adapter for `adkit`.
