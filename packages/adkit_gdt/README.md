# adkit_gdt

**简体中文** | [English](https://github.com/matrix-ai-labs/adkit/blob/main/packages/adkit_gdt/README.en.md)

基于腾讯优量汇（`GDTMobSDK`）的 [`adkit`](https://github.com/matrix-ai-labs/adkit/blob/main/README.md) 激励视频适配器。

## 用法示例

```dart
await AdKit.initialize(
  adapters: [
    GdtAdapter(appId: 'YOUR_GDT_APP_ID'),
  ],
  defaultConfig: defaultConfig,
);
```
