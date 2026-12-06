# adkit_csj

[简体中文](README.md) | **English**

ByteDance CSJ China & GroMore mediation (`Ads-CN/BUAdSDK` + `Ads-CN/CSJMediation-Only`) rewarded video adapter for [`adkit`](https://github.com/matrix-ai-labs/adkit/blob/main/README.en.md).

## Usage

```dart
await AdKit.initialize(
  adapters: [
    CsjAdapter(
      appId: 'YOUR_CSJ_APP_ID',
      useMediation: true, // Set to true when using 10-prefixed GroMore mediation unit IDs
    ),
  ],
  defaultConfig: defaultConfig,
);
```
