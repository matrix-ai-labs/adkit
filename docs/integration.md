# iOS Integration Guide

**English** | [简体中文](zh-CN/integration.md)

## 1. Minimum iOS Version

Set your `ios/Podfile` platform to at least iOS `13.0`:

```ruby
platform :ios, '13.0'
```

## 2. Host `Info.plist` Checklist

### 2.1 App Tracking Transparency (ATT)

Add `NSUserTrackingUsageDescription` to `ios/Runner/Info.plist`, request ATT authorization after your first screen renders, and synchronize the user's choice with `AdKit`:

```xml
<key>NSUserTrackingUsageDescription</key>
<string>Used to deliver more relevant ads and measure campaign performance.</string>
```

```dart
await AdKit.instance.updatePrivacy(
  AdPrivacy(trackingAuthorized: granted),
);
```

### 2.2 `SKAdNetworkItems` (IDFA-less Attribution)

Merge the official `SKAdNetworkIdentifier` entries provided by every ad network you integrate (Tencent GDT, CSJ / GroMore, Kuaishou, Pangle Global, AdMob) into `ios/Runner/Info.plist` to maximize conversion attribution and eCPM when ATT is not granted:

```xml
<key>SKAdNetworkItems</key>
<array>
  <!-- Merge official SKAdNetworkIdentifier dictionaries from your integrated ad SDK docs -->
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

### 2.3 `LSApplicationQueriesSchemes` (RTA Deep-Link Wakeup Whitelist)

High-value RTA e-commerce and social advertisers check `UIApplication.canOpenURL:` before bidding on deep-link / re-engagement campaigns. Add common app schemes to `ios/Runner/Info.plist` so iOS does not return `NO` by default:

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

### 2.4 `NSAppTransportSecurity` (ATS)

Domestic ad SDKs may fall back to HTTP tracking or creative endpoints. Configure ATS in `ios/Runner/Info.plist` according to your integrated SDK requirements:

```xml
<key>NSAppTransportSecurity</key>
<dict>
  <key>NSAllowsArbitraryLoads</key>
  <true/>
</dict>
```

## 3. SDK Warm-Up & Audio Session Handling

### 3.1 Lightweight SDK Warm-Up (`warmUp`)

Call `AdKit.instance.warmUp()` when entering a page that offers a rewarded video entry point (e.g. in `initState`). This idempotently initializes registered native SDKs (such as fetching CSJ GroMore mediation configs) without preloading ad creatives—preserving impression rates and avoiding cold-start latency on tier `0`:

```dart
unawaited(AdKit.instance.warmUp());
```

### 3.2 Audio Playback & Recording Coordination

- `GdtAdapter` defaults to `enableDefaultAudioSession: true` (`AVAudioSessionCategoryAmbient` + `DuckOthers`), ensuring ad audio obeys the hardware mute switch and recovers cleanly after host voice recording sessions.
- `AdKit` guarantees strict 1:1 pairing between `AdShown` and `AdClosed`: once `AdShown` fires, `AdClosed` is always emitted when the user closes the full-screen ad. Pause host audio/recording on `AdShown` and resume on `AdClosed`.
