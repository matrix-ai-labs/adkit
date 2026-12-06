import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/ks_messages.g.dart',
    swiftOut: 'ios/Classes/KsMessages.g.swift',
  ),
)
class KsPrivacyMessage {
  KsPrivacyMessage({
    this.trackingAuthorized,
    this.personalizedAdsEnabled = true,
  });

  bool? trackingAuthorized;
  bool personalizedAdsEnabled;
}

class KsLoadRequestMessage {
  KsLoadRequestMessage({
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

class KsLoadedAdMessage {
  KsLoadedAdMessage({required this.adId, this.ecpmCents});

  String adId;
  double? ecpmCents;
}

enum KsAdEventType { shown, clicked, rewarded, closed, showFailed }

class KsAdEventMessage {
  KsAdEventMessage({
    required this.adId,
    required this.type,
    this.networkTransId,
    this.errorCode,
    this.networkErrorCode,
    this.errorMessage,
  });

  String adId;
  KsAdEventType type;
  String? networkTransId;
  String? errorCode;
  String? networkErrorCode;
  String? errorMessage;
}

@HostApi()
abstract class KsHostApi {
  @async
  void initialize({required String appId, required KsPrivacyMessage privacy});

  @async
  void updatePrivacy(KsPrivacyMessage privacy);

  @async
  KsLoadedAdMessage loadRewardedAd(KsLoadRequestMessage request);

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
abstract class KsFlutterApi {
  void onAdEvent(KsAdEventMessage event);
}
