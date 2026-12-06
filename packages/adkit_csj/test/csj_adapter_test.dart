import 'package:adkit/adkit.dart';
import 'package:adkit_csj/adkit_csj.dart';
import 'package:adkit_csj/src/csj_messages.g.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeCsjHostApi implements CsjHostApi {
  String? initializedAppId;
  bool? initializedUseMediation;
  bool? initializedAudioSession;
  CsjPrivacyMessage? lastPrivacy;
  CsjLoadRequestMessage? lastLoadRequest;
  double? nextEcpmCents = 3200;
  bool disposed = false;
  int bidReportCount = 0;
  bool? lastBidWin;
  double? lastSecondPrice;
  PlatformException? loadException;
  PlatformException? showException;
  CsjAdEventMessage? preShowFailedEvent;
  bool emitShowFailedAfterShown = false;
  CsjFlutterApi? registeredFlutterApi;

  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => '';

  @override
  Future<void> initialize({
    required String appId,
    required CsjPrivacyMessage privacy,
    required bool useMediation,
    required bool enableDefaultAudioSession,
  }) async {
    initializedAppId = appId;
    initializedUseMediation = useMediation;
    initializedAudioSession = enableDefaultAudioSession;
    lastPrivacy = privacy;
  }

  @override
  Future<void> updatePrivacy(CsjPrivacyMessage privacy) async {
    lastPrivacy = privacy;
  }

  @override
  Future<CsjLoadedAdMessage> loadRewardedAd(
    CsjLoadRequestMessage request,
  ) async {
    lastLoadRequest = request;
    if (loadException != null) {
      throw loadException!;
    }
    return CsjLoadedAdMessage(adId: 'csj_ad_123', ecpmCents: nextEcpmCents);
  }

  @override
  Future<void> showRewardedAd(String adId) async {
    if (showException != null) {
      throw showException!;
    }
    if (preShowFailedEvent != null) {
      registeredFlutterApi?.onAdEvent(preShowFailedEvent!);
      return;
    }
    registeredFlutterApi?.onAdEvent(
      CsjAdEventMessage(adId: adId, type: CsjAdEventType.shown),
    );
    if (emitShowFailedAfterShown) {
      registeredFlutterApi?.onAdEvent(
        CsjAdEventMessage(
          adId: adId,
          type: CsjAdEventType.showFailed,
          errorCode: 'show_failed',
          errorMessage: 'mid-play error should be ignored',
        ),
      );
    }
    registeredFlutterApi?.onAdEvent(
      CsjAdEventMessage(
        adId: adId,
        type: CsjAdEventType.rewarded,
        networkTransId: 'csj_tx_1',
      ),
    );
    registeredFlutterApi?.onAdEvent(
      CsjAdEventMessage(adId: adId, type: CsjAdEventType.closed),
    );
  }

  @override
  Future<void> reportBidResult({
    required String adId,
    required bool win,
    double? secondPriceCents,
  }) async {
    bidReportCount += 1;
    lastBidWin = win;
    lastSecondPrice = secondPriceCents;
  }

  @override
  Future<void> disposeAd(String adId) async {
    disposed = true;
  }
}

void main() {
  test(
    'CsjAdapter standard mode forwards params, exposes positive ecpm, and pairs lifecycle',
    () async {
      final hostApi = _FakeCsjHostApi()..emitShowFailedAfterShown = true;
      final adapter = CsjAdapter(
        appId: 'YOUR_CSJ_APP_ID',
        useMediation: false,
        enableDefaultAudioSession: true,
        hostApi: hostApi,
        registerFlutterApi: (api) => hostApi.registeredFlutterApi = api,
      );

      await adapter.initialize(const AdPrivacy(trackingAuthorized: true));
      expect(hostApi.initializedAppId, 'YOUR_CSJ_APP_ID');
      expect(hostApi.initializedUseMediation, isFalse);
      expect(hostApi.initializedAudioSession, isTrue);
      expect(hostApi.lastPrivacy?.trackingAuthorized, isTrue);
      expect(hostApi.lastPrivacy?.personalizedAdsEnabled, isTrue);

      await adapter.updatePrivacy(const AdPrivacy(childDirected: true));
      expect(hostApi.lastPrivacy?.personalizedAdsEnabled, isFalse);
      expect(hostApi.lastPrivacy?.childDirected, isTrue);

      await adapter.updatePrivacy(const AdPrivacy(ccpaDoNotSell: true));
      expect(hostApi.lastPrivacy?.personalizedAdsEnabled, isFalse);
      expect(hostApi.lastPrivacy?.childDirected, isFalse);

      const source = AdSourceInfo(network: 'csj', unitId: 'YOUR_UNIT_ID');
      final loaded = await adapter.load(
        const RewardedLoadRequest(
          source: source,
          timeout: Duration(seconds: 5),
          verification: ServerSideVerification(
            userId: 'u1',
            customData: 'ticket_1',
          ),
        ),
      );

      expect(hostApi.lastLoadRequest?.timeoutMs, 5000);
      expect(hostApi.lastLoadRequest?.userId, 'u1');
      expect(hostApi.lastLoadRequest?.customData, 'ticket_1');
      expect(loaded.ecpm, 3200);

      await loaded.reportBidResult(win: true, secondPrice: 2500);
      expect(hostApi.bidReportCount, 1);
      expect(hostApi.lastBidWin, isTrue);
      expect(hostApi.lastSecondPrice, 2500);

      final events = await loaded.show().toList();
      expect(events.whereType<AdShown>(), hasLength(1));
      expect(events.whereType<AdRewarded>().single.networkTransId, 'csj_tx_1');
      expect(events.whereType<AdClosed>(), hasLength(1));

      // Second show() on the same instance fails immediately without re-entering native.
      await expectLater(loaded.show(), emitsError(isA<AdError>()));

      await loaded.dispose();
      expect(hostApi.disposed, isTrue);
      await expectLater(loaded.show(), emitsError(isA<AdError>()));
    },
  );

  test(
    'CsjAdapter mediation mode suppresses ecpm and makes reportBidResult a no-op',
    () async {
      final hostApi = _FakeCsjHostApi()..nextEcpmCents = 5000;
      final adapter = CsjAdapter(
        appId: 'YOUR_CSJ_APP_ID',
        useMediation: true,
        hostApi: hostApi,
        registerFlutterApi: (api) => hostApi.registeredFlutterApi = api,
      );

      await adapter.initialize(const AdPrivacy());
      expect(hostApi.initializedUseMediation, isTrue);
      expect(hostApi.initializedAudioSession, isFalse);

      final loaded = await adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(
            network: 'csj',
            unitId: 'YOUR_CSJ_MEDIATION_UNIT_ID',
          ),
          timeout: Duration(seconds: 5),
        ),
      );

      expect(loaded.ecpm, isNull);
      await loaded.reportBidResult(win: true, secondPrice: 1000);
      expect(hostApi.bidReportCount, 0);
    },
  );

  test('CsjAdapter maps PlatformException to AdLoadException', () async {
    final hostApi =
        _FakeCsjHostApi()
          ..loadException = PlatformException(
            code: 'no_fill',
            message: 'No fill',
            details: '20001',
          );
    final adapter = CsjAdapter(
      appId: 'YOUR_CSJ_APP_ID',
      hostApi: hostApi,
      registerFlutterApi: (_) {},
    );

    await expectLater(
      adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(network: 'csj', unitId: 'YOUR_UNIT_ID'),
          timeout: Duration(seconds: 5),
        ),
      ),
      throwsA(
        isA<AdLoadException>()
            .having((e) => e.error.code, 'code', AdErrorCode.noFill)
            .having((e) => e.error.networkCode, 'networkCode', '20001'),
      ),
    );
  });

  test(
    'CsjAdapter propagates networkErrorCode on pre-show showFailed event',
    () async {
      final hostApi =
          _FakeCsjHostApi()
            ..preShowFailedEvent = CsjAdEventMessage(
              adId: 'csj_ad_123',
              type: CsjAdEventType.showFailed,
              errorCode: 'show_failed',
              networkErrorCode: '40046',
              errorMessage: 'Bidding Adm Expired',
            );
      final adapter = CsjAdapter(
        appId: 'YOUR_CSJ_APP_ID',
        hostApi: hostApi,
        registerFlutterApi: (api) => hostApi.registeredFlutterApi = api,
      );
      await adapter.initialize(const AdPrivacy());
      final loaded = await adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(network: 'csj', unitId: 'YOUR_UNIT_ID'),
          timeout: Duration(seconds: 5),
        ),
      );

      await expectLater(
        loaded.show(),
        emitsError(
          isA<AdError>()
              .having((e) => e.code, 'code', AdErrorCode.showFailed)
              .having((e) => e.networkCode, 'networkCode', '40046'),
        ),
      );
    },
  );
}
