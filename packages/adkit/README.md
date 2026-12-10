# adkit

**简体中文** | [English](https://github.com/matrix-ai-labs/adkit/blob/main/packages/adkit/README.en.md)

一个开源、纯 Dart 实现的 Flutter **激励视频（Rewarded Video）** 广告聚合核心库。

## 支持的广告平台与配套包

`adkit` 采用“纯 Dart 调度核心 + 按需插拔适配器”架构，官方提供以下配套包：

| 配套包 | 广告平台 | 支持端 | 底层 SDK | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| [`adkit_gdt`](https://pub.dev/packages/adkit_gdt) | 腾讯优量汇（广点通） | iOS | `GDTMobSDK (~> 4.16.12)` | 优量汇激励视频适配器 |
| [`adkit_csj`](https://pub.dev/packages/adkit_csj) | 字节跳动穿山甲（国内版 / GroMore 聚合） | iOS | `Ads-CN/BUAdSDK + CSJMediation-Only (~> 7.9.0.5)` | 穿山甲及 GroMore 聚合激励视频适配器 |
| [`adkit_ks`](https://pub.dev/packages/adkit_ks) | 快手联盟 | iOS | `KSAdSDK (~> 5.10.20.1)` | 快手激励视频适配器 |
| [`adkit_fake`](https://pub.dev/packages/adkit_fake) | 本地模拟适配器 | 全平台 | 无 | 用于单元测试与离线开发的可编程适配器 |

> 如需接入其他广告平台（如 AdMob、Pangle 海外版等），只需实现 `RewardedAdapter` 与 `LoadedRewardedAd` 接口即可快速扩展。

## 核心特性

- **确定性结果**：每次调用 `showRewarded` 都会返回唯一的 `Future<RewardedOutcome>`（`RewardEarned`、`AdDismissed`、`AdUnavailable`、`AdFailed`），彻底告别散落回调导致的漏发或重复发放。
- **阶梯瀑布流与无废拉 `warmUp()`**：每次展示严格从最高底价 Tier `0` 开始尝试，配合 `warmUp()` 轻量预热原生 SDK，零低价缓存截胡、100% 加载即播放。
- **平台路由与远程配置**：支持通过远程 JSON 配置按操作系统路由广告位，内置本地缓存与默认配置兜底。
- **高可用与容错**：内置并发互斥锁、按广告源维度的熔断器（Circuit Breaker）以及严格的总超时/展示超时预算控制。
- **支持 S2S 验签**：支持将 `userId` 和 `customData` 透传至各广告平台适配器，便于服务端回调验签。
- **高度模块化**：纯 Dart 调度核心，零原生依赖；只需按需引入你需要的广告平台适配器。

## 安装

在 `pubspec.yaml` 中添加 `adkit` 及所需广告平台适配器：

```yaml
dependencies:
  adkit: ^0.3.0
  adkit_gdt: ^0.2.0 # 可选：腾讯优量汇
  adkit_csj: ^0.2.0 # 可选：穿山甲国内版及 GroMore 聚合
  adkit_ks: ^0.2.0 # 可选：快手联盟

dev_dependencies:
  adkit_fake: ^0.2.0 # 可选：本地测试模拟
```

## 快速开始

### 1. 准备本地兜底配置（与远程下发 JSON 同结构）

```dart
final defaultJson = <String, Object?>{
  'version': 1,
  'enabled': true,
  'circuit_breaker': {
    'failure_threshold': 4,
    'cooldown_seconds': 300,
  },
  'placements': {
    'reward_main': {
      'total_timeout_ms': 30000,
      'show_timeout_ms': 5000,
      'routes': [
        {
          'when': {
            'platform': ['ios'],
          },
          'tiers': [
            {
              'parallel': false,
              'load_timeout_ms': 3000,
              'sources': [
                {'network': 'csj', 'unit_id': 'YOUR_CSJ_HIGH_FLOOR_UNIT_ID', 'floor_ecpm': 26000},
              ],
            },
            {
              'parallel': false,
              'load_timeout_ms': 4500,
              'sources': [
                {'network': 'gdt', 'unit_id': 'YOUR_GDT_FALLBACK_UNIT_ID', 'floor_ecpm': 0},
                {'network': 'ks', 'unit_id': 'YOUR_KS_FALLBACK_UNIT_ID', 'floor_ecpm': 0},
              ],
            },
          ],
        },
      ],
    },
  },
};
```

### 2. 初始化并展示激励视频

```dart
import 'package:adkit/adkit.dart';
import 'package:adkit_csj/adkit_csj.dart';
import 'package:adkit_gdt/adkit_gdt.dart';
import 'package:adkit_ks/adkit_ks.dart';

await AdKit.initialize(
  adapters: [
    GdtAdapter(appId: 'YOUR_GDT_APP_ID'),
    CsjAdapter(appId: 'YOUR_CSJ_APP_ID'),
    KsAdapter(appId: 'YOUR_KS_APP_ID'),
  ],
  defaultConfig: AdKitConfig.fromJson(defaultJson),
  // 可选：异步拉取远程配置与本地缓存
  // remoteConfigFetcher: () => fetchRemoteConfig(),
  // configCache: myConfigCache,
);

// 可选：在进入包含激励视频入口的页面时预热原生 SDK（绝不发起广告请求）
await AdKit.instance.warmUp();

// 发起展示会话
final session = AdKit.instance.showRewarded(
  placement: 'reward_main',
  verification: const ServerSideVerification(
    userId: 'user_123',
    customData: 'ticket_abc',
  ),
);

// 可选：监听实时生命周期事件（加载、展示、点击、发奖、关闭）
final sub = session.events.listen((event) {
  // 例如上报打点或更新 UI 状态
});

final outcome = await session.outcome;
await sub.cancel();

switch (outcome) {
  case RewardEarned(:final networkTransId):
    // 发放奖励，或向后端轮询 S2S 激励凭据状态。
  case AdDismissed():
    // 用户在获得奖励前关闭了广告。
  case AdUnavailable(:final reason):
    // 无填充（noFill）、超时（timeout）、并发忙碌（busy）、已禁用或无匹配路由。
  case AdFailed(:final error):
    // 广告展示失败或内部错误。
}
```

## 隐私与 ATT 授权同步

在用户同意隐私政策或完成 iOS ATT（AppTrackingTransparency）弹窗授权后，可随时同步更新各适配器状态：

```dart
await AdKit.instance.updatePrivacy(
  const AdPrivacy(
    trackingAuthorized: true,
    gdprConsent: true,
    childDirected: false,
  ),
);
```

## 自定义广告平台适配器

如需接入未官方覆盖的广告网络，实现 `RewardedAdapter` 与 `LoadedRewardedAd` 后传入 `AdKit.initialize(adapters: [...])` 即可：

```dart
class MyNetworkAdapter implements RewardedAdapter {
  @override
  String get network => 'my_network';

  @override
  Future<void> initialize(AdPrivacy privacy) async {}

  @override
  Future<void> updatePrivacy(AdPrivacy privacy) async {}

  @override
  Future<LoadedRewardedAd> load(RewardedLoadRequest request) async {
    // 加载原生广告并返回 LoadedRewardedAd 实例；失败时抛出 AdLoadException。
    throw UnimplementedError();
  }
}
```
