# iOS 接入指南

[English](../integration.md) | **简体中文**

## 1. 最低 iOS 版本

在宿主应用的 `ios/Podfile` 中将最低部署版本设置为至少 iOS `13.0`：

```ruby
platform :ios, '13.0'
```

## 2. 宿主 `Info.plist` 接入清单

### 2.1 应用跟踪透明度（ATT）

在 `ios/Runner/Info.plist` 中添加 `NSUserTrackingUsageDescription`，在首屏渲染完成后请求 ATT 授权，并将结果同步给 `AdKit`：

```xml
<key>NSUserTrackingUsageDescription</key>
<string>用于向您提供更相关的广告内容并评估广告投放效果。</string>
```

```dart
await AdKit.instance.updatePrivacy(
  AdPrivacy(trackingAuthorized: granted),
);
```

### 2.2 `SKAdNetworkItems`（无 IDFA 归因）

将所接入的各家广告平台（腾讯优量汇 GDT、穿山甲 CSJ / GroMore、快手联盟 KS、Pangle Global、AdMob）官方文档提供的 `SKAdNetworkIdentifier` 清单去重合并写入 `ios/Runner/Info.plist`，以提升无 IDFA 流量的转化归因与竞价出价：

```xml
<key>SKAdNetworkItems</key>
<array>
  <!-- 请合并所接入各家广告 SDK 官方文档提供的完整 SKAdNetworkIdentifier 列表 -->
  <dict>
    <key>SKAdNetworkIdentifier</key>
    <string>22mmun2rn5.skadnetwork</string>
  </dict>
  <dict>
    <key>SKAdNetworkIdentifier</key>
    <string>238da6jt44.skadnetwork</string>
  </dict>
  <dict>
    <key>SKAdNetworkIdentifier</key>
    <string>f7s53z58qe.skadnetwork</string>
  </dict>
  <dict>
    <key>SKAdNetworkIdentifier</key>
    <string>r3y5dwb26t.skadnetwork</string>
  </dict>
</array>
```

### 2.3 `LSApplicationQueriesSchemes`（高价 RTA 唤醒检测白名单）

主流电商、本地生活与社交广告主在进行高价 RTA 拉活/深链竞价时，会通过 `canOpenURL:` 检测目标 App 是否已安装。请在 `ios/Runner/Info.plist` 中配置常用 URL Scheme 白名单，防止 iOS 默认拦截返回 `NO` 导致高价预算弃竞：

```xml
<key>LSApplicationQueriesSchemes</key>
<array>
  <string>weixin</string>
  <string>weixinULAPI</string>
  <string>wechat</string>
  <string>tbopen</string>
  <string>taobao</string>
  <string>tmall</string>
  <string>openapp.jdmobile</string>
  <string>jdmobile</string>
  <string>pinduoduo</string>
  <string>snssdk1128</string>
  <string>snssdk2329</string>
  <string>kwai</string>
  <string>ksnebula</string>
  <string>imeituan</string>
  <string>dianping</string>
  <string>alipays</string>
  <string>xhsdiscover</string>
  <string>bilibili</string>
  <string>ctrip</string>
  <string>eleme</string>
</array>
```

### 2.4 `NSAppTransportSecurity`（ATS 网络传输安全）

按国内广告 SDK 接入要求在 `ios/Runner/Info.plist` 中配置 `NSAllowsArbitraryLoads`（或按需配置例外域名），防止 HTTP 曝光监测或物料回退请求失败：

```xml
<key>NSAppTransportSecurity</key>
<dict>
  <key>NSAllowsArbitraryLoads</key>
  <true/>
</dict>
```

## 3. SDK 预热与音频会话处理

### 3.1 轻量 SDK 预热（`warmUp`）

推荐在进入包含激励视频入口的业务页面 `initState` 时调用 `AdKit.instance.warmUp()`。该方法仅并发触发各已注册原生 SDK 的幂等初始化（例如提前拉妥穿山甲 GroMore 聚合配置），**绝不发起任何广告请求**，既不拉低平台曝光率，又可避免用户点击时在首层高价位超时预算内扣除 SDK 冷启动耗时：

```dart
unawaited(AdKit.instance.warmUp());
```

### 3.2 音频播放与录音协同

- `GdtAdapter` 默认启用 `enableDefaultAudioSession: true`（与优量汇官方默认 `AVAudioSessionCategoryAmbient` + `DuckOthers` 一致），确保含录音/播放插件的宿主在录音结束后播放广告声音正常且遵循系统静音键。
- `AdKit` 严格保证 `AdShown` 与 `AdClosed` **1:1 成对出现**：一旦发出 `AdShown`，无论中途播放流是否异常，必等待用户关闭广告页面后发出 `AdClosed`。请订阅 `session.events`，在 `AdShown` 时关闭 Loading 框并暂停宿主音频，在 `AdClosed` 时成对恢复。
