# adkit_csj

**简体中文** | [English](https://github.com/matrix-ai-labs/adkit/blob/main/packages/adkit_csj/README.en.md)

基于穿山甲国内版及 GroMore 聚合维度（`Ads-CN/BUAdSDK` + `Ads-CN/CSJMediation-Only`）的 [`adkit`](https://github.com/matrix-ai-labs/adkit/blob/main/README.md) 激励视频适配器。

## 用法示例

```dart
await AdKit.initialize(
  adapters: [
    CsjAdapter(
      appId: 'YOUR_CSJ_APP_ID',
      useMediation: true, // 使用 10 开头穿山甲 GroMore 聚合广告位时设为 true（默认 false）
    ),
  ],
  defaultConfig: defaultConfig,
);
```
