import 'dart:async';
import 'dart:io' show Platform;

import 'adapter/rewarded_adapter.dart';
import 'config/adkit_config.dart';
import 'models/events.dart';
import 'models/log.dart';
import 'models/outcome.dart';
import 'models/privacy.dart';
import 'models/source.dart';
import 'scheduler/rewarded_scheduler.dart';

/// Main entry point for AdKit rewarded video mediation.
class AdKit {
  AdKit._(
    this._scheduler,
    this._remoteConfigFetcher,
    this._configCache,
    this._logger,
    this._now,
  );

  static AdKit? _instance;
  static Future<AdKit>? _initializing;

  final RewardedScheduler _scheduler;
  final Future<Map<String, Object?>> Function()? _remoteConfigFetcher;
  final AdConfigCache? _configCache;
  final void Function(AdLogRecord)? _logger;
  final DateTime Function() _now;

  /// Returns the initialized [AdKit] singleton.
  ///
  /// Throws [StateError] if [initialize] has not completed yet.
  static AdKit get instance {
    final inst = _instance;
    if (inst == null) {
      throw StateError(
        'AdKit.initialize() must be called before AdKit.instance',
      );
    }
    return inst;
  }

  /// Whether [AdKit] has been initialized.
  static bool get isInitialized => _instance != null;

  /// Initializes the [AdKit] singleton idempotently.
  ///
  /// Loads [configCache] (if available) or [defaultConfig] immediately without
  /// initializing native ad SDKs or blocking on [remoteConfigFetcher]. Remote
  /// config fetching runs asynchronously in the background.
  static Future<AdKit> initialize({
    required List<RewardedAdapter> adapters,
    required AdKitConfig defaultConfig,
    Future<Map<String, Object?>> Function()? remoteConfigFetcher,
    AdConfigCache? configCache,
    String? platformOverride,
    AdPrivacy privacy = const AdPrivacy(),
    void Function(AdTelemetryEvent)? onEvent,
    void Function(AdLogRecord)? logger,
    DateTime Function()? now,
  }) {
    if (_instance != null) return Future.value(_instance!);
    if (_initializing != null) return _initializing!;

    final clock = now ?? DateTime.now;
    final completer = Completer<AdKit>();
    final initFuture = completer.future;
    _initializing = initFuture;

    () async {
      try {
        var initialConfig = defaultConfig;
        var configSource = 'default';
        if (configCache != null) {
          try {
            final cachedJson = await configCache.read();
            if (cachedJson != null) {
              final cachedConfig = AdKitConfig.fromJson(cachedJson);
              if (cachedConfig.version >= defaultConfig.version) {
                initialConfig = cachedConfig;
                configSource = 'cache';
              }
            }
          } catch (e) {
            _safeCallLogger(
              logger,
              AdLogRecord(
                level: AdLogLevel.warning,
                message: 'Failed to load cached config, using defaultConfig',
                timestamp: clock(),
                error: e,
              ),
            );
          }
        }

        final adapterMap = <String, RewardedAdapter>{
          for (final adapter in adapters) adapter.network: adapter,
        };

        final resolvedPlatform = platformOverride ?? _detectPlatform();
        final scheduler = RewardedScheduler(
          adapters: adapterMap,
          platform: resolvedPlatform,
          initialPrivacy: privacy,
          initialConfig: initialConfig,
          onEvent: onEvent,
          logger: logger,
          now: clock,
        );

        final hub = AdKit._(
          scheduler,
          remoteConfigFetcher,
          configCache,
          logger,
          clock,
        );

        // Guard against AdKit.reset() called while configCache.read() was awaiting.
        if (!identical(_initializing, initFuture)) {
          await scheduler.dispose();
          completer.complete(hub);
          return;
        }

        _instance = hub;
        _safeCallLogger(
          logger,
          AdLogRecord(
            level: AdLogLevel.info,
            message:
                'init done: version=${initialConfig.version} '
                'enabled=${initialConfig.enabled} platform=$resolvedPlatform '
                'source=$configSource '
                'adapters=[${adapterMap.keys.join(',')}]',
            timestamp: clock(),
          ),
        );
        completer.complete(hub);

        // Kick off non-blocking remote config refresh.
        if (remoteConfigFetcher != null) {
          unawaited(hub.refreshConfig());
        }
      } catch (e, st) {
        if (identical(_initializing, initFuture)) {
          _initializing = null;
        }
        completer.completeError(e, st);
      }
    }();

    return initFuture;
  }

  /// Active configuration currently used by the scheduler.
  AdKitConfig get config => _scheduler.config;

  /// Fetches and applies a fresh remote configuration if configured.
  ///
  /// Applies and persists the remote config only when `version >= current.version`.
  /// Returns `true` if a valid config was applied; otherwise returns `false`.
  Future<bool> refreshConfig() async {
    final fetcher = _remoteConfigFetcher;
    if (fetcher == null) return false;
    try {
      final json = await fetcher();
      final parsed = AdKitConfig.fromJson(json);
      if (parsed.version < _scheduler.config.version) {
        _safeCallLogger(
          _logger,
          AdLogRecord(
            level: AdLogLevel.debug,
            message:
                'refreshConfig skipped: remoteVersion=${parsed.version} '
                '< currentVersion=${_scheduler.config.version}',
            timestamp: _now(),
          ),
        );
        return false;
      }
      _scheduler.updateConfig(parsed);
      if (_configCache != null) {
        try {
          await _configCache.write(json);
        } catch (e) {
          _safeCallLogger(
            _logger,
            AdLogRecord(
              level: AdLogLevel.warning,
              message: 'Failed to persist remote config to cache',
              timestamp: _now(),
              error: e,
            ),
          );
        }
      }
      return true;
    } catch (e) {
      _safeCallLogger(
        _logger,
        AdLogRecord(
          level: AdLogLevel.warning,
          message: 'Failed to refresh remote config',
          timestamp: _now(),
          error: e,
        ),
      );
      return false;
    }
  }

  /// Updates user privacy preferences and notifies initialized adapters.
  Future<void> updatePrivacy(AdPrivacy privacy) =>
      _scheduler.updatePrivacy(privacy);

  /// Lightly warms up registered native ad SDKs when [AdKitConfig.enabled] is `true`.
  ///
  /// Recommended to be called when entering a screen with a rewarded ad entry
  /// point. Concurrently triggers idempotent SDK initialization across all
  /// registered adapters without requesting any ad inventory (zero wasted
  /// impressions). All internal errors are caught and logged so host screens
  /// are never disrupted.
  Future<void> warmUp() => _scheduler.warmUp();

  /// Presents a rewarded video ad for [placement] and returns an [AdSession].
  ///
  /// Every session starts strictly from tier `0` (highest floor price) and
  /// binds [verification] directly at load time.
  AdSession showRewarded({
    required String placement,
    ServerSideVerification? verification,
  }) =>
      _scheduler.showRewarded(placement: placement, verification: verification);

  /// Resets the singleton instance and internal scheduler state (primarily for tests).
  static Future<void> reset() async {
    final inst = _instance;
    _instance = null;
    _initializing = null;
    if (inst != null) {
      await inst._scheduler.dispose();
    }
  }

  static String _detectPlatform() {
    if (Platform.isIOS) return 'ios';
    if (Platform.isAndroid) return 'android';
    return Platform.operatingSystem;
  }

  static void _safeCallLogger(
    void Function(AdLogRecord)? logger,
    AdLogRecord record,
  ) {
    if (logger == null) return;
    try {
      logger(record);
    } catch (_) {
      // Never allow host logger callbacks to disrupt AdKit control flow.
    }
  }
}
