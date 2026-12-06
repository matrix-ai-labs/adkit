import 'package:adkit/adkit.dart';
import 'package:adkit_gdt/adkit_gdt.dart';
import 'package:adkit_gdt/src/gdt_messages.g.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeGdtHostApi implements GdtHostApi {
  String? initializedAppId;
  bool? initializedAudioSession;
  GdtPrivacyMessage? lastPrivacy;
  GdtLoadRequestMessage? lastLoadRequest;
  double? nextEcpmCents = 3500;
  bool disposed = false;
  int bidReportCount = 0;
  bool? lastBidWin;
  double? lastSecondPrice;
  PlatformException? loadException;
  PlatformException? showException;
  GdtAdEventMessage? preShowFailedEvent;
  bool emitShowFailedAfterShown = false;
  GdtFlutterApi? registeredFlutterApi;

  @override
  // ignore: non_constant_identifier_names
  BinaryMessenger? get pigeonVar_binaryMessenger => null;

  @override
  // ignore: non_constant_identifier_names
  String get pigeonVar_messageChannelSuffix => '';

  @override
  Future<void> initialize({
    required String appId,
    required GdtPrivacyMessage privacy,
    required bool enableDefaultAudioSession,
  }) async {
    initializedAppId = appId;
    initializedAudioSession = enableDefaultAudioSession;
    lastPrivacy = privacy;
  }

  @override
  Future<void> updatePrivacy(GdtPrivacyMessage privacy) async {
    lastPrivacy = privacy;
  }

  @override
  Future<GdtLoadedAdMessage> loadRewardedAd(
    GdtLoadRequestMessage request,
  ) async {
    lastLoadRequest = request;
    if (loadException != null) {
      throw loadException!;
    }
    return GdtLoadedAdMessage(adId: 'ad_123', ecpmCents: nextEcpmCents);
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
      GdtAdEventMessage(adId: adId, type: GdtAdEventType.shown),
    );
    if (emitShowFailedAfterShown) {
      registeredFlutterApi?.onAdEvent(
        GdtAdEventMessage(
          adId: adId,
          type: GdtAdEventType.showFailed,
          errorCode: 'show_failed',
          errorMessage: 'ignored after shown',
        ),
      );
    }
    registeredFlutterApi?.onAdEvent(
      GdtAdEventMessage(
        adId: adId,
        type: GdtAdEventType.rewarded,
        networkTransId: 'gdt_tx_1',
      ),
    );
    registeredFlutterApi?.onAdEvent(
      GdtAdEventMessage(adId: adId, type: GdtAdEventType.closed),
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
    'GdtAdapter defaults enableDefaultAudioSession to true and completes lifecycle',
    () async {
      final hostApi = _FakeGdtHostApi()..emitShowFailedAfterShown = true;
      final adapter = GdtAdapter(
        appId: 'YOUR_GDT_APP_ID',
        hostApi: hostApi,
        registerFlutterApi: (api) => hostApi.registeredFlutterApi = api,
      );

      expect(adapter.enableDefaultAudioSession, isTrue);

      await adapter.initialize(const AdPrivacy(trackingAuthorized: true));
      expect(hostApi.initializedAppId, 'YOUR_GDT_APP_ID');
      expect(hostApi.initializedAudioSession, isTrue);
      expect(hostApi.lastPrivacy?.trackingAuthorized, isTrue);
      expect(hostApi.lastPrivacy?.personalizedAdsEnabled, isTrue);

      await adapter.updatePrivacy(const AdPrivacy(childDirected: true));
      expect(hostApi.lastPrivacy?.personalizedAdsEnabled, isFalse);

      const source = AdSourceInfo(network: 'gdt', unitId: 'YOUR_UNIT_ID');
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
      expect(loaded.ecpm, 3500);

      await loaded.reportBidResult(win: true, secondPrice: 2000);
      expect(hostApi.bidReportCount, 1);
      expect(hostApi.lastBidWin, isTrue);
      expect(hostApi.lastSecondPrice, 2000);

      final events = await loaded.show().toList();
      expect(events.whereType<AdShown>(), hasLength(1));
      expect(events.whereType<AdRewarded>().single.networkTransId, 'gdt_tx_1');
      expect(events.whereType<AdClosed>(), hasLength(1));

      // Second show() on the same instance fails immediately without re-entering native.
      await expectLater(loaded.show(), emitsError(isA<AdError>()));

      await loaded.dispose();
      expect(hostApi.disposed, isTrue);
      await expectLater(loaded.show(), emitsError(isA<AdError>()));
    },
  );

  test(
    'GdtAdapter treats non-positive ecpm (0 or -1) as null and skips bid report',
    () async {
      final hostApi = _FakeGdtHostApi()..nextEcpmCents = 0;
      final adapter = GdtAdapter(
        appId: 'YOUR_GDT_APP_ID',
        hostApi: hostApi,
        registerFlutterApi: (_) {},
      );

      final loaded = await adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(network: 'gdt', unitId: 'YOUR_UNIT_ID'),
          timeout: Duration(seconds: 5),
        ),
      );

      expect(loaded.ecpm, isNull);
      await loaded.reportBidResult(win: true);
      expect(hostApi.bidReportCount, 0);
    },
  );

  test('GdtAdapter maps PlatformException to AdLoadException', () async {
    final hostApi =
        _FakeGdtHostApi()
          ..loadException = PlatformException(
            code: 'no_fill',
            message: 'No fill',
            details: '5004',
          );
    final adapter = GdtAdapter(
      appId: 'YOUR_GDT_APP_ID',
      hostApi: hostApi,
      registerFlutterApi: (_) {},
    );

    await expectLater(
      adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(network: 'gdt', unitId: 'YOUR_UNIT_ID'),
          timeout: Duration(seconds: 5),
        ),
      ),
      throwsA(
        isA<AdLoadException>()
            .having((e) => e.error.code, 'code', AdErrorCode.noFill)
            .having((e) => e.error.networkCode, 'networkCode', '5004'),
      ),
    );
  });

  test(
    'GdtAdapter propagates networkErrorCode on pre-show showFailed event',
    () async {
      final hostApi =
          _FakeGdtHostApi()
            ..preShowFailedEvent = GdtAdEventMessage(
              adId: 'ad_123',
              type: GdtAdEventType.showFailed,
              errorCode: 'show_failed',
              networkErrorCode: '5003',
              errorMessage: 'Video playback failed before exposure',
            );
      final adapter = GdtAdapter(
        appId: 'YOUR_GDT_APP_ID',
        hostApi: hostApi,
        registerFlutterApi: (api) => hostApi.registeredFlutterApi = api,
      );
      await adapter.initialize(const AdPrivacy());
      final loaded = await adapter.load(
        const RewardedLoadRequest(
          source: AdSourceInfo(network: 'gdt', unitId: 'YOUR_UNIT_ID'),
          timeout: Duration(seconds: 5),
        ),
      );

      await expectLater(
        loaded.show(),
        emitsError(
          isA<AdError>()
              .having((e) => e.code, 'code', AdErrorCode.showFailed)
              .having((e) => e.networkCode, 'networkCode', '5003'),
        ),
      );
    },
  );
}
