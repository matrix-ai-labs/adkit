import 'dart:async';

import 'package:adkit/adkit.dart';
import 'package:flutter/services.dart';

import 'ks_messages.g.dart';

/// Kuaishou Alliance (`KSAdSDK`) implementation of [RewardedAdapter].
class KsAdapter implements RewardedAdapter {
  /// Creates a [KsAdapter] for the given Kuaishou [appId].
  KsAdapter({
    required this.appId,
    this.videoMuted = false,
    KsHostApi? hostApi,
    void Function(KsFlutterApi?)? registerFlutterApi,
  }) : _hostApi = hostApi ?? KsHostApi(),
       _registerFlutterApi = registerFlutterApi ?? KsFlutterApi.setUp;

  /// Application ID assigned in the Kuaishou Alliance console.
  final String appId;

  /// Whether rewarded videos should play muted by default.
  final bool videoMuted;

  final KsHostApi _hostApi;
  final void Function(KsFlutterApi?) _registerFlutterApi;
  final _KsEventRouter _eventRouter = _KsEventRouter();
  bool _flutterApiRegistered = false;

  @override
  String get network => 'ks';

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
      );
    } on PlatformException catch (e) {
      throw AdLoadException(_mapPlatformException(e));
    } on MissingPluginException catch (e) {
      throw AdLoadException(
        AdError(
          code: AdErrorCode.invalidConfig,
          message: e.message ?? 'adkit_ks native plugin is not registered',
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
          message: e.message ?? 'adkit_ks native plugin is not registered',
        ),
      );
    }
  }

  @override
  Future<LoadedRewardedAd> load(RewardedLoadRequest request) async {
    try {
      final loaded = await _hostApi.loadRewardedAd(
        KsLoadRequestMessage(
          unitId: request.source.unitId,
          timeoutMs: request.timeout.inMilliseconds,
          videoMuted: videoMuted,
          userId: request.verification?.userId,
          customData: request.verification?.customData,
        ),
      );
      final rawEcpm = loaded.ecpmCents;
      final effectiveEcpm =
          (rawEcpm != null && rawEcpm.isFinite && rawEcpm > 0) ? rawEcpm : null;
      return _KsLoadedRewardedAd(
        source: request.source,
        adId: loaded.adId,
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
          message: e.message ?? 'adkit_ks native plugin is not registered',
        ),
      );
    }
  }

  static KsPrivacyMessage _toPrivacyMessage(AdPrivacy privacy) {
    final personalized =
        !privacy.childDirected &&
        (privacy.gdprConsent ?? true) &&
        privacy.ccpaDoNotSell != true;
    return KsPrivacyMessage(
      trackingAuthorized: privacy.trackingAuthorized,
      personalizedAdsEnabled: personalized,
    );
  }
}

class _KsLoadedRewardedAd implements LoadedRewardedAd {
  _KsLoadedRewardedAd({
    required this.source,
    required String adId,
    required this.ecpm,
    required KsHostApi hostApi,
    required _KsEventRouter eventRouter,
  }) : _adId = adId,
       _hostApi = hostApi,
       _eventRouter = eventRouter;

  @override
  final AdSourceInfo source;

  @override
  final double? ecpm;

  final String _adId;
  final KsHostApi _hostApi;
  final _KsEventRouter _eventRouter;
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
                  ? 'KS ad has already been disposed'
                  : 'KS ad has already been shown',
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
    if (_disposed || bidEcpm == null || !bidEcpm.isFinite || bidEcpm <= 0) {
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

class _KsEventRouter implements KsFlutterApi {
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
  void onAdEvent(KsAdEventMessage event) {
    final target = _attached[event.adId];
    if (target == null || target.controller.isClosed) return;

    switch (event.type) {
      case KsAdEventType.shown:
        _markShown(target);
      case KsAdEventType.clicked:
        _markShown(target);
        target.controller.add(AdClicked(target.source));
      case KsAdEventType.rewarded:
        _markShown(target);
        target.controller.add(AdRewarded(networkTransId: event.networkTransId));
      case KsAdEventType.closed:
        target.controller.add(const AdClosed());
        unawaited(target.controller.close());
        _attached.remove(event.adId);
      case KsAdEventType.showFailed:
        if (target.hasShown) return;
        target.controller.addError(
          AdError(
            code: _mapErrorCode(event.errorCode),
            message: event.errorMessage ?? 'KS show failed',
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
    message: e.message ?? 'KS SDK error',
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
