import 'dart:async';

import 'package:adkit/adkit.dart';
import 'package:flutter/services.dart';

import 'csj_messages.g.dart';

/// ByteDance CSJ China (`Ads-CN` / `BUAdSDK` + `CSJMediation-Only`)
/// implementation of [RewardedAdapter].
class CsjAdapter implements RewardedAdapter {
  /// Creates a [CsjAdapter] for the given CSJ [appId].
  ///
  /// Set [useMediation] to `true` when loading GroMore mediation ad units
  /// (typically `10`-prefixed unit IDs).
  CsjAdapter({
    required this.appId,
    this.useMediation = false,
    this.enableDefaultAudioSession = false,
    CsjHostApi? hostApi,
    void Function(CsjFlutterApi?)? registerFlutterApi,
  }) : _hostApi = hostApi ?? CsjHostApi(),
       _registerFlutterApi = registerFlutterApi ?? CsjFlutterApi.setUp;

  /// Application ID assigned in the CSJ (Pangolin China) console.
  final String appId;

  /// Whether CSJ GroMore single-platform mediation mode is enabled.
  final bool useMediation;

  /// Whether `BUAdSDK` is allowed to modify `AVAudioSession`.
  final bool enableDefaultAudioSession;

  final CsjHostApi _hostApi;
  final void Function(CsjFlutterApi?) _registerFlutterApi;
  final _CsjEventRouter _eventRouter = _CsjEventRouter();
  bool _flutterApiRegistered = false;

  @override
  String get network => 'csj';

  @override
  Future<void> initialize(AdPrivacy privacy) async {
    if (!_flutterApiRegistered) {
      _registerFlutterApi(_eventRouter);
      _flutterApiRegistered = true;
    }
    try {
      await _hostApi.initialize(
        appId: appId,
        privacy: _toPrivacyMessage(privacy),
        useMediation: useMediation,
        enableDefaultAudioSession: enableDefaultAudioSession,
      );
    } on PlatformException catch (e) {
      throw AdLoadException(_mapPlatformException(e));
    } on MissingPluginException catch (e) {
      throw AdLoadException(
        AdError(
          code: AdErrorCode.invalidConfig,
          message: e.message ?? 'adkit_csj native plugin is not registered',
        ),
      );
    }
  }

  @override
  Future<void> updatePrivacy(AdPrivacy privacy) async {
    try {
      await _hostApi.updatePrivacy(_toPrivacyMessage(privacy));
    } on PlatformException catch (e) {
      throw AdLoadException(_mapPlatformException(e));
    } on MissingPluginException catch (e) {
      throw AdLoadException(
        AdError(
          code: AdErrorCode.invalidConfig,
          message: e.message ?? 'adkit_csj native plugin is not registered',
        ),
      );
    }
  }

  @override
  Future<LoadedRewardedAd> load(RewardedLoadRequest request) async {
    try {
      final loaded = await _hostApi.loadRewardedAd(
        CsjLoadRequestMessage(
          unitId: request.source.unitId,
          timeoutMs: request.timeout.inMilliseconds,
          userId: request.verification?.userId,
          customData: request.verification?.customData,
        ),
      );
      final rawEcpm = loaded.ecpmCents;
      final effectiveEcpm =
          (!useMediation && rawEcpm != null && rawEcpm.isFinite && rawEcpm > 0)
              ? rawEcpm
              : null;
      return _CsjLoadedRewardedAd(
        source: request.source,
        adId: loaded.adId,
        useMediation: useMediation,
        ecpm: effectiveEcpm,
        hostApi: _hostApi,
        eventRouter: _eventRouter,
      );
    } on PlatformException catch (e) {
      throw AdLoadException(_mapPlatformException(e));
    } on MissingPluginException catch (e) {
      throw AdLoadException(
        AdError(
          code: AdErrorCode.invalidConfig,
          message: e.message ?? 'adkit_csj native plugin is not registered',
        ),
      );
    }
  }

  static CsjPrivacyMessage _toPrivacyMessage(AdPrivacy privacy) {
    final personalized =
        !privacy.childDirected &&
        (privacy.gdprConsent ?? true) &&
        privacy.ccpaDoNotSell != true;
    return CsjPrivacyMessage(
      trackingAuthorized: privacy.trackingAuthorized,
      personalizedAdsEnabled: personalized,
      childDirected: privacy.childDirected,
    );
  }
}

class _CsjLoadedRewardedAd implements LoadedRewardedAd {
  _CsjLoadedRewardedAd({
    required this.source,
    required String adId,
    required bool useMediation,
    required this.ecpm,
    required CsjHostApi hostApi,
    required _CsjEventRouter eventRouter,
  }) : _adId = adId,
       _useMediation = useMediation,
       _hostApi = hostApi,
       _eventRouter = eventRouter;

  @override
  final AdSourceInfo source;

  @override
  final double? ecpm;

  final String _adId;
  final bool _useMediation;
  final CsjHostApi _hostApi;
  final _CsjEventRouter _eventRouter;
  bool _shown = false;
  bool _disposed = false;

  @override
  Stream<AdEvent> show() {
    if (_disposed || _shown) {
      return Stream<AdEvent>.error(
        AdError(
          code: AdErrorCode.showFailed,
          message:
              _disposed
                  ? 'CSJ ad has already been disposed'
                  : 'CSJ ad has already been shown',
        ),
      );
    }
    _shown = true;
    final controller = StreamController<AdEvent>();
    _eventRouter.attach(_adId, source, controller);

    () async {
      try {
        await _hostApi.showRewardedAd(_adId);
      } on PlatformException catch (e) {
        if (!controller.isClosed && !_eventRouter.hasShown(_adId)) {
          controller.addError(_mapPlatformException(e));
          await controller.close();
          _eventRouter.detach(_adId);
        }
      } catch (e) {
        if (!controller.isClosed && !_eventRouter.hasShown(_adId)) {
          controller.addError(
            AdError(code: AdErrorCode.showFailed, message: e.toString()),
          );
          await controller.close();
          _eventRouter.detach(_adId);
        }
      }
    }();

    return controller.stream;
  }

  @override
  Future<void> reportBidResult({required bool win, double? secondPrice}) async {
    final bidEcpm = ecpm;
    if (_disposed ||
        _useMediation ||
        bidEcpm == null ||
        !bidEcpm.isFinite ||
        bidEcpm <= 0) {
      return;
    }
    try {
      await _hostApi.reportBidResult(
        adId: _adId,
        win: win,
        secondPriceCents: secondPrice,
      );
    } catch (_) {
      // Best-effort bid reporting.
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _eventRouter.detach(_adId);
    try {
      await _hostApi.disposeAd(_adId);
    } catch (_) {
      // Best-effort cleanup.
    }
  }
}

class _CsjEventRouter implements CsjFlutterApi {
  final Map<String, _AttachedAd> _attached = {};

  void attach(
    String adId,
    AdSourceInfo source,
    StreamController<AdEvent> controller,
  ) {
    _attached[adId] = _AttachedAd(source: source, controller: controller);
  }

  bool hasShown(String adId) => _attached[adId]?.hasShown ?? false;

  void detach(String adId) {
    final removed = _attached.remove(adId);
    if (removed != null && !removed.controller.isClosed) {
      unawaited(removed.controller.close());
    }
  }

  @override
  void onAdEvent(CsjAdEventMessage event) {
    final target = _attached[event.adId];
    if (target == null || target.controller.isClosed) return;

    switch (event.type) {
      case CsjAdEventType.shown:
        _markShown(target);
      case CsjAdEventType.clicked:
        _markShown(target);
        target.controller.add(AdClicked(target.source));
      case CsjAdEventType.rewarded:
        _markShown(target);
        target.controller.add(AdRewarded(networkTransId: event.networkTransId));
      case CsjAdEventType.closed:
        target.controller.add(const AdClosed());
        unawaited(target.controller.close());
        _attached.remove(event.adId);
      case CsjAdEventType.showFailed:
        if (target.hasShown) return;
        target.controller.addError(
          AdError(
            code: _mapErrorCode(event.errorCode),
            message: event.errorMessage ?? 'CSJ show failed',
            networkCode: event.networkErrorCode ?? event.errorCode,
          ),
        );
        unawaited(target.controller.close());
        _attached.remove(event.adId);
    }
  }

  static void _markShown(_AttachedAd target) {
    if (!target.hasShown) {
      target.hasShown = true;
      target.controller.add(AdShown(target.source));
    }
  }
}

class _AttachedAd {
  _AttachedAd({required this.source, required this.controller});

  final AdSourceInfo source;
  final StreamController<AdEvent> controller;
  bool hasShown = false;
}

AdError _mapPlatformException(PlatformException e) {
  final details = e.details;
  final networkCode = details is String ? details : null;
  return AdError(
    code: _mapErrorCode(e.code),
    message: e.message ?? 'CSJ SDK error',
    networkCode: networkCode,
  );
}

AdErrorCode _mapErrorCode(String? code) {
  switch (code) {
    case 'no_fill':
      return AdErrorCode.noFill;
    case 'network':
      return AdErrorCode.network;
    case 'timeout':
      return AdErrorCode.timeout;
    case 'invalid_config':
      return AdErrorCode.invalidConfig;
    case 'show_failed':
      return AdErrorCode.showFailed;
    default:
      return AdErrorCode.internal;
  }
}
