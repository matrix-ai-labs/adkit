# adkit_ks

**简体中文** | [English](https://github.com/matrix-ai-labs/adkit/blob/main/packages/adkit_ks/README.en.md)

基于快手联盟（`KSAdSDK`）的 [`adkit`](https://github.com/matrix-ai-labs/adkit/blob/main/README.md) 激励视频适配器。

## 用法示例

```dart
await AdKit.initialize(
  adapters: [
    KsAdapter(appId: 'YOUR_KS_APP_ID'),
  ],
  defaultConfig: defaultConfig,
);
```
