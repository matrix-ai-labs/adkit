# 编写自定义适配器

[English](../writing_an_adapter.md) | **简体中文**

任何广告平台都可以通过在独立包中实现 `RewardedAdapter` 和 `LoadedRewardedAd` 接口零侵入接入 `adkit`。

## 接口契约概览

1. **适配器（`RewardedAdapter`）**：
   - `network`：全局唯一的小写平台标识（例如 `'gdt'`、`'csj'`、`'ks'`、`'pangle'`、`'admob'`）。
   - `initialize(AdPrivacy)`：幂等初始化原生 SDK（合并异步启动期间的并发调用）并应用初始隐私合规标识。
   - `updatePrivacy(AdPrivacy)`：同步更新后的 ATT / GDPR / COPPA 隐私状态。
   - `load(RewardedLoadRequest)`：在加载阶段绑定 `request.verification`（SSV `userId` 与 `customData`），成功后返回 `LoadedRewardedAd`，失败时抛出 `AdLoadException(AdError(...))`。

2. **已加载广告实例（`LoadedRewardedAd`）**：
   - `source`：对应的 `AdSourceInfo` 元信息。
   - `ecpm`：有效的正数实时竞价出价（统一以最小货币单位 **分（cents）** 表示，`ecpm > 0`）；固定底价瀑布流、聚合维度代码位或无权限时返回 `null`。
   - `show()`：无参展示方法，返回 `Stream<AdEvent>`。若上屏前失败则发出错误事件；一旦发出 `AdShown`，必须忽略中途视频流错误并等待用户关闭广告页面后发出 `AdClosed`，严格保证 `AdShown` 与 `AdClosed` 成对出现。
   - `reportBidResult({required bool win, double? secondPrice})`：仅当 `ecpm != null && ecpm! > 0` 时转发竞胜/竞败信号（价格单位：分）；非竞价或聚合代码位直接空实现（no-op）。
   - `dispose()`：置空原生回调代理（`delegate = nil`）并释放原生侧对象引用。
