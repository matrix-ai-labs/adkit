# AdKit

**简体中文** | [English](README.en.md)

[![CI](https://github.com/matrix-ai-labs/adkit/actions/workflows/ci.yml/badge.svg)](https://github.com/matrix-ai-labs/adkit/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

一个开源、模块化的 Flutter **激励视频（Rewarded Video）** 广告聚合套件。

## 包列表

| 包名 | 说明 | 状态 |
|---|---|---|
| [`adkit`](packages/adkit) | 纯 Dart 聚合核心（阶梯瀑布流、SDK 预热、智能熔断、S2S 验签） | `0.3.1` |
| [`adkit_gdt`](packages/adkit_gdt) | 腾讯优量汇（`GDTMobSDK`）iOS 适配器 | `0.2.1` |
| [`adkit_csj`](packages/adkit_csj) | 穿山甲国内版及 GroMore 聚合维度（`Ads-CN`）iOS 适配器 | `0.2.2` |
| [`adkit_ks`](packages/adkit_ks) | 快手联盟（`KSAdSDK`）iOS 适配器 | `0.2.1` |
| [`adkit_fake`](packages/adkit_fake) | 用于单元测试与 Widget 测试的可编程假适配器 | `0.2.0` |
| `adkit_pangle` | Pangle Global（`Ads-Global`）iOS 适配器 | 规划中（P3） |
| `adkit_admob` | Google AdMob iOS 适配器 | 规划中（P5） |

## 核心特性

- **确定性 API**：`showRewarded()` 返回一个 `AdSession`，包含单一 `Future<RewardedOutcome>`（`RewardEarned`、`AdDismissed`、`AdUnavailable`、`AdFailed`）以及广播事件流 `Stream<AdEvent>`。
- **阶梯瀑布流与无废拉 `warmUp()`**：每次展示严格从最高底价 Tier `0` 尝试，配合轻量级 SDK 预热（`warmUp()`），零低价缓存截胡、零曝光率损耗。
- **平台路由**：通过远程 JSON 配置（支持本地兜底）按操作系统路由广告位。
- **支持服务端验签（S2S）**：内置 `ServerSideVerification`（`userId`、`customData`）参数透传。
- **模块化与高可测性**：纯 Dart 调度核心，零原生依赖；借助 `adkit_fake` 可在离线状态下完整测试宿主应用。

## 快速开始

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
    // 在业务后端校验激励凭据。
  case AdDismissed():
    // 用户未获得奖励即关闭广告。
  case AdUnavailable(:final reason):
    // 处理 noFill、timeout、busy、disabled 或 noMatchingRoute。
  case AdFailed(:final error):
    // 处理展示失败。
}
```

## 文档

- [iOS 接入指南](docs/zh-CN/integration.md)
- [服务端回调验签（S2S）](docs/zh-CN/server_side_verification.md)
- [编写自定义适配器](docs/zh-CN/writing_an_adapter.md)
- [贡献指南](CONTRIBUTING.zh-CN.md)
