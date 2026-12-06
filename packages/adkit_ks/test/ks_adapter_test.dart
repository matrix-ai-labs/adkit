import 'package:adkit/adkit.dart';
import 'package:adkit_ks/adkit_ks.dart';
import 'package:adkit_ks/src/ks_messages.g.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeKsHostApi implements KsHostApi {
  String? initializedAppId;
  KsPrivacyMessage? lastPrivacy;
  KsLoadRequestMessage? lastLoadRequest;
  double? nextEcpmCents = 4200;
  bool disposed = false;
  int bidReportCount = 0;
  bool? lastBidWin;
  double? lastSecondPrice;
  PlatformException? loadException;
  PlatformException? showException;
  KsAdEventMessage? preShowFailedEvent;
  bool emitShowFailedAfterShown = false;
  KsFlutterApi? registeredFlutterApi;

  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => '';

  @override
  Future<void> initialize({
    required String appId,
    required KsPrivacyMessage privacy,
  }) async {
    initializedAppId = appId;
    lastPrivacy = privacy;
  }

  @override
  Future<void> updatePrivacy(KsPrivacyMessage privacy) async {
    lastPrivacy = privacy;
  }

  @override
  Future<KsLoadedAdMessage> loadRewardedAd(KsLoadRequestMessage request) async {
    lastLoadRequest = request;
    if (loadException != null) {
      throw loadException!;
    }
    return KsLoadedAdMessage(adId: 'ks_ad_123', ecpmCents: nextEcpmCents);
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
      KsAdEventMessage(adId: adId, type: KsAdEventType.shown),
    );
    if (emitShowFailedAfterShown) {
      registeredFlutterApi?.onAdEvent(
        KsAdEventMessage(
          adId: adId,
          type: KsAdEventType.showFailed,
          errorCode: 'show_failed',
          errorMessage: 'ignored after shown',
        ),
      );
    }
    registeredFlutterApi?.onAdEvent(
      KsAdEventMessage(
        adId: adId,
        type: KsAdEventType.rewarded,
        networkTransId: 'ks_tx_1',
      ),
    );
    registeredFlutterApi?.onAdEvent(
      KsAdEventMessage(adId: adId, type: KsAdEventType.closed),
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
  late _FakeKsHostApi hostApi;
  late KsAdapter adapter;

  setUp(() {
    hostApi = _FakeKsHostApi()..emitShowFailedAfterShown = true;
    adapter = KsAdapter(
      appId: 'YOUR_KS_APP_ID',
      videoMuted: true,
      hostApi: hostApi,
      registerFlutterApi: (api) => hostApi.registeredFlutterApi = api,
    );
  });

  test('initialize forwards appId and privacy flags', () async {
    await adapter.initialize(
      const AdPrivacy(
        trackingAuthorized: false,
        childDirected: true,
        gdprConsent: false,
      ),
    );

    expect(adapter.network, 'ks');
    expect(hostApi.initializedAppId, 'YOUR_KS_APP_ID');
    expect(hostApi.lastPrivacy?.trackingAuthorized, isFalse);
    expect(hostApi.lastPrivacy?.personalizedAdsEnabled, isFalse);

    await adapter.updatePrivacy(
      const AdPrivacy(trackingAuthorized: true, childDirected: false),
    );
    expect(hostApi.lastPrivacy?.trackingAuthorized, isTrue);
    expect(hostApi.lastPrivacy?.personalizedAdsEnabled, isTrue);
  });

  test('load, bid report, paired show lifecycle, and dispose', () async {
    await adapter.initialize(const AdPrivacy());

    final loaded = await adapter.load(
      const RewardedLoadRequest(
        source: AdSourceInfo(network: 'ks', unitId: 'YOUR_KS_UNIT_ID'),
        timeout: Duration(seconds: 5),
        verification: ServerSideVerification(
          userId: 'user_1',
          customData: 'extra_1',
        ),
      ),
    );

    expect(hostApi.lastLoadRequest?.unitId, 'YOUR_KS_UNIT_ID');
    expect(hostApi.lastLoadRequest?.timeoutMs, 5000);
    expect(hostApi.lastLoadRequest?.videoMuted, isTrue);
    expect(hostApi.lastLoadRequest?.userId, 'user_1');
    expect(hostApi.lastLoadRequest?.customData, 'extra_1');
    expect(loaded.ecpm, 4200);

    await loaded.reportBidResult(win: true, secondPrice: 3000);
    expect(hostApi.bidReportCount, 1);
    expect(hostApi.lastBidWin, isTrue);
    expect(hostApi.lastSecondPrice, 3000);

    final events = await loaded.show().toList();
    expect(events, hasLength(3));
    expect(events[0], isA<AdShown>());
    expect(events[1], isA<AdRewarded>());
    expect((events[1] as AdRewarded).networkTransId, 'ks_tx_1');
    expect(events[2], isA<AdClosed>());

    // Second show() on the same instance fails immediately without re-entering native.
    await expectLater(loaded.show(), emitsError(isA<AdError>()));

    await loaded.dispose();
    expect(hostApi.disposed, isTrue);
    await expectLater(loaded.show(), emitsError(isA<AdError>()));
  });

  test(
    'treats zero ecpm (non-bidding unit) as null and skips bid report',
    () async {
      hostApi.nextEcpmCents = 0;
      await adapter.initialize(const AdPrivacy());
      final loaded = await adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(network: 'ks', unitId: 'YOUR_KS_UNIT_ID'),
          timeout: Duration(seconds: 5),
        ),
      );

      expect(loaded.ecpm, isNull);
      await loaded.reportBidResult(win: false, secondPrice: 5000);
      expect(hostApi.bidReportCount, 0);
    },
  );

  test('load maps PlatformException to AdLoadException', () async {
    hostApi.loadException = PlatformException(
      code: 'no_fill',
      message: 'No fill from KS',
      details: '40003',
    );

    await expectLater(
      adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(network: 'ks', unitId: 'YOUR_KS_UNIT_ID'),
          timeout: Duration(seconds: 5),
        ),
      ),
      throwsA(
        isA<AdLoadException>()
            .having((e) => e.error.code, 'code', AdErrorCode.noFill)
            .having((e) => e.error.networkCode, 'networkCode', '40003'),
      ),
    );
  });

  test(
    'show maps PlatformException before AdShown to AdError on stream',
    () async {
      await adapter.initialize(const AdPrivacy());
      final loaded = await adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(network: 'ks', unitId: 'YOUR_KS_UNIT_ID'),
          timeout: Duration(seconds: 5),
        ),
      );

      hostApi.showException = PlatformException(
        code: 'show_failed',
        message: 'Ad not valid',
        details: '40004',
      );

      await expectLater(
        loaded.show(),
        emitsError(
          isA<AdError>()
              .having((e) => e.code, 'code', AdErrorCode.showFailed)
              .having((e) => e.networkCode, 'networkCode', '40004'),
        ),
      );
    },
  );

  test(
    'show propagates networkErrorCode on pre-show showFailed event',
    () async {
      await adapter.initialize(const AdPrivacy());
      final loaded = await adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(network: 'ks', unitId: 'YOUR_KS_UNIT_ID'),
          timeout: Duration(seconds: 5),
        ),
      );

      hostApi.preShowFailedEvent = KsAdEventMessage(
        adId: 'ks_ad_123',
        type: KsAdEventType.showFailed,
        errorCode: 'show_failed',
        networkErrorCode: '50002',
        errorMessage: 'Orientation conflict',
      );

      await expectLater(
        loaded.show(),
        emitsError(
          isA<AdError>()
              .having((e) => e.code, 'code', AdErrorCode.showFailed)
              .having((e) => e.networkCode, 'networkCode', '50002'),
        ),
      );
    },
  );
}
