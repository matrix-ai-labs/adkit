# adkit_gdt

[简体中文](README.md) | **English**

Tencent GDT (Youlianghui / `GDTMobSDK`) rewarded video adapter for [`adkit`](https://github.com/matrix-ai-labs/adkit/blob/main/README.en.md).

## Usage

```dart
await AdKit.initialize(
  adapters: [
    GdtAdapter(appId: 'YOUR_GDT_APP_ID'),
  ],
  defaultConfig: defaultConfig,
);
```
