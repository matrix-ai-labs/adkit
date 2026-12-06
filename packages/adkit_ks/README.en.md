# adkit_ks

[简体中文](README.md) | **English**

Kuaishou Alliance (`KSAdSDK`) rewarded video adapter for [`adkit`](https://github.com/matrix-ai-labs/adkit/blob/main/README.en.md).

## Usage

```dart
await AdKit.initialize(
  adapters: [
    KsAdapter(appId: 'YOUR_KS_APP_ID'),
  ],
  defaultConfig: defaultConfig,
);
```
