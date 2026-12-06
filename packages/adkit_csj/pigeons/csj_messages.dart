import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/csj_messages.g.dart',
    swiftOut: 'ios/Classes/CsjMessages.g.swift',
  ),
)
class CsjPrivacyMessage {
  CsjPrivacyMessage({
    this.trackingAuthorized,
    this.personalizedAdsEnabled = true,
    this.childDirected = false,
  });

  bool? trackingAuthorized;
  bool personalizedAdsEnabled;
  bool childDirected;
}

class CsjLoadRequestMessage {
  CsjLoadRequestMessage({
    required this.unitId,
    required this.timeoutMs,
    this.userId,
    this.customData,
  });

  String unitId;
  int timeoutMs;
  String? userId;
  String? customData;
}

class CsjLoadedAdMessage {
  CsjLoadedAdMessage({required this.adId, this.ecpmCents});

  String adId;
  double? ecpmCents;
}

enum CsjAdEventType { shown, clicked, rewarded, closed, showFailed }

class CsjAdEventMessage {
  CsjAdEventMessage({
    required this.adId,
    required this.type,
    this.networkTransId,
    this.errorCode,
    this.networkErrorCode,
    this.errorMessage,
  });

  String adId;
  CsjAdEventType type;
  String? networkTransId;
  String? errorCode;
  String? networkErrorCode;
  String? errorMessage;
}

@HostApi()
abstract class CsjHostApi {
  @async
  void initialize({
    required String appId,
    required CsjPrivacyMessage privacy,
    required bool useMediation,
    required bool enableDefaultAudioSession,
  });

  @async
  void updatePrivacy(CsjPrivacyMessage privacy);

  @async
  CsjLoadedAdMessage loadRewardedAd(CsjLoadRequestMessage request);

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
abstract class CsjFlutterApi {
  void onAdEvent(CsjAdEventMessage event);
}
