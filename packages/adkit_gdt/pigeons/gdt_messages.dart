import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/gdt_messages.g.dart',
    swiftOut: 'ios/Classes/GdtMessages.g.swift',
  ),
)
class GdtPrivacyMessage {
  GdtPrivacyMessage({
    this.trackingAuthorized,
    this.personalizedAdsEnabled = true,
  });

  bool? trackingAuthorized;
  bool personalizedAdsEnabled;
}

class GdtLoadRequestMessage {
  GdtLoadRequestMessage({
    required this.unitId,
    required this.timeoutMs,
    required this.videoMuted,
    this.userId,
    this.customData,
  });

  String unitId;
  int timeoutMs;
  bool videoMuted;
  String? userId;
  String? customData;
}

class GdtLoadedAdMessage {
  GdtLoadedAdMessage({required this.adId, this.ecpmCents});

  String adId;
  double? ecpmCents;
}

enum GdtAdEventType { shown, clicked, rewarded, closed, showFailed }

class GdtAdEventMessage {
  GdtAdEventMessage({
    required this.adId,
    required this.type,
    this.networkTransId,
    this.errorCode,
    this.networkErrorCode,
    this.errorMessage,
  });

  String adId;
  GdtAdEventType type;
  String? networkTransId;
  String? errorCode;
  String? networkErrorCode;
  String? errorMessage;
}

@HostApi()
abstract class GdtHostApi {
  @async
  void initialize({
    required String appId,
    required GdtPrivacyMessage privacy,
    required bool enableDefaultAudioSession,
  });

  @async
  void updatePrivacy(GdtPrivacyMessage privacy);

  @async
  GdtLoadedAdMessage loadRewardedAd(GdtLoadRequestMessage request);

  @async
  void showRewardedAd(String adId);

  @async
  void reportBidResult({
    required String adId,
    required bool win,
    double? secondPriceCents,
  });

  @async
  void disposeAd(String adId);
}

@FlutterApi()
abstract class GdtFlutterApi {
  void onAdEvent(GdtAdEventMessage event);
}
