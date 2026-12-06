import 'dart:async';

import '../adapter/rewarded_adapter.dart';
import '../config/adkit_config.dart';
import '../models/events.dart';
import '../models/log.dart';
import '../models/outcome.dart';
import '../models/privacy.dart';
import '../models/source.dart';
import 'circuit_breaker.dart';

/// Orchestrates route matching, SDK warm-up, single-loop tiered waterfall
/// loading, single-winner auction reporting, and presentation for rewarded ads.
class RewardedScheduler {
  /// Creates a [RewardedScheduler].
  RewardedScheduler({
    required Map<String, RewardedAdapter> adapters,
    required String platform,
    required AdPrivacy initialPrivacy,
    required AdKitConfig initialConfig,
    void Function(AdTelemetryEvent)? onEvent,
    void Function(AdLogRecord)? logger,
    DateTime Function()? now,
  }) : _adapters = Map.unmodifiable(adapters),
       _platform = platform,
       _privacy = initialPrivacy,
       _config = initialConfig,
       _onEvent = onEvent,
       _logger = logger,
       _now = now ?? DateTime.now,
       _circuitBreaker = CircuitBreaker(now: now);

  final Map<String, RewardedAdapter> _adapters;
  final String _platform;
  final void Function(AdTelemetryEvent)? _onEvent;
  final void Function(AdLogRecord)? _logger;
  final DateTime Function() _now;
  final CircuitBreaker _circuitBreaker;

  final Map<String, Future<void>> _adapterInitFutures = {};
  final Set<String> _initializedAdapters = {};

  AdPrivacy _privacy;
  AdKitConfig _config;
  bool _isShowing = false;
  int _sessionSeq = 0;

  /// Current active configuration.
  AdKitConfig get config => _config;

  /// Current privacy configuration.
  AdPrivacy get privacy => _privacy;

  /// Replaces the active configuration (e.g. after remote fetch).
  void updateConfig(AdKitConfig newConfig) {
    _config = newConfig;
    _log(AdLogLevel.info, 'Updated config to version=${newConfig.version}');
  }

  /// Updates privacy preferences and propagates to initialized adapters.
  Future<void> updatePrivacy(AdPrivacy privacy) async {
    _privacy = privacy;
    for (final network in _initializedAdapters.toList(growable: false)) {
      final adapter = _adapters[network];
      if (adapter == null) continue;
      try {
        await adapter.updatePrivacy(privacy);
      } catch (e) {
        _log(
          AdLogLevel.warning,
          'Failed to update privacy for adapter "$network"',
          error: e,
        );
      }
    }
  }

  /// Concurrently initializes all registered adapters when `config.enabled` is
  /// `true`, without requesting any ad inventory.
  ///
  /// Errors are caught and logged internally so host screens are never blocked.
  Future<void> warmUp() async {
    if (!_config.enabled || _adapters.isEmpty) return;
    await Future.wait(
      _adapters.values.map((adapter) async {
        try {
          await _ensureAdapterInitialized(adapter);
        } catch (e) {
          _log(
            AdLogLevel.warning,
            'Failed to warm up adapter "${adapter.network}"',
            error: e,
          );
        }
      }),
    );
  }

  /// Starts a rewarded video show session for [placement].
  AdSession showRewarded({
    required String placement,
    ServerSideVerification? verification,
  }) {
    final sessionId = 'sess_${++_sessionSeq}_${_now().millisecondsSinceEpoch}';
    final eventsController = StreamController<AdEvent>.broadcast();
    final outcomeCompleter = Completer<RewardedOutcome>();

    Future.microtask(() async {
      final startedAt = _now();
      try {
        final outcome = await _runShowSession(
          sessionId: sessionId,
          placement: placement,
          verification: verification,
          startedAt: startedAt,
          emitEvent: (event) {
            if (!eventsController.isClosed) {
              eventsController.add(event);
            }
          },
        );
        if (!outcomeCompleter.isCompleted) {
          outcomeCompleter.complete(outcome);
        }
      } catch (e) {
        final outcome = AdFailed(
          error: AdError(
            code: AdErrorCode.internal,
            message: 'Unexpected scheduler error: $e',
          ),
          waited: _now().difference(startedAt),
        );
        if (!outcomeCompleter.isCompleted) {
          outcomeCompleter.complete(outcome);
        }
      } finally {
        await eventsController.close();
      }
    });

    return AdSession(
      sessionId: sessionId,
      events: eventsController.stream,
      outcome: outcomeCompleter.future,
    );
  }

  /// Releases internal scheduler state.
  Future<void> dispose() async {
    _isShowing = false;
    _circuitBreaker.clear();
    _adapterInitFutures.clear();
    _initializedAdapters.clear();
  }

  Future<RewardedOutcome> _runShowSession({
    required String sessionId,
    required String placement,
    required ServerSideVerification? verification,
    required DateTime startedAt,
    required void Function(AdEvent) emitEvent,
  }) async {
    Duration elapsed() => _now().difference(startedAt);

    if (_isShowing) {
      return AdUnavailable(reason: UnavailableReason.busy, waited: elapsed());
    }

    if (!_config.enabled) {
      return AdUnavailable(
        reason: UnavailableReason.disabled,
        waited: elapsed(),
      );
    }

    final placementConfig = _config.resolvePlacement(placement);
    if (placementConfig == null) {
      return AdUnavailable(
        reason: UnavailableReason.noMatchingRoute,
        waited: elapsed(),
      );
    }

    final route = placementConfig.matchRoute(platform: _platform);
    if (route == null) {
      return AdUnavailable(
        reason: UnavailableReason.noMatchingRoute,
        waited: elapsed(),
      );
    }

    _isShowing = true;
    try {
      _telemetry(
        sessionId: sessionId,
        name: 'sessionStart',
        placement: placement,
      );

      final attempts = <AdAttempt>[];
      var totalBudgetExhausted = false;
      AdError? lastShowError;
      AdSourceInfo? lastFailedShowSource;

      for (var tierIndex = 0; tierIndex < route.tiers.length; tierIndex++) {
        final remainingTotal = placementConfig.totalTimeout - elapsed();
        if (remainingTotal <= Duration.zero) {
          totalBudgetExhausted = true;
          break;
        }

        final tier = route.tiers[tierIndex];
        final tierTimeout =
            tier.loadTimeout < remainingTotal
                ? tier.loadTimeout
                : remainingTotal;

        final tierResult =
            tier.parallel
                ? await _loadParallelTier(
                  tier: tier,
                  tierIndex: tierIndex,
                  timeout: tierTimeout,
                  verification: verification,
                  emitEvent: emitEvent,
                  sessionId: sessionId,
                  placement: placement,
                )
                : await _loadSequentialTier(
                  tier: tier,
                  tierIndex: tierIndex,
                  timeout: tierTimeout,
                  verification: verification,
                  emitEvent: emitEvent,
                  sessionId: sessionId,
                  placement: placement,
                );

        attempts.addAll(tierResult.attempts);

        if (tierResult.loaded.isEmpty) {
          continue;
        }

        final winner = await _selectWinnerAndSettleTier(tierResult.loaded);

        final presentResult = await _presentSingleAd(
          ad: winner,
          showTimeout: placementConfig.showTimeout,
          startedAt: startedAt,
          sessionId: sessionId,
          placement: placement,
          emitEvent: emitEvent,
        );

        if (presentResult.outcome != null) {
          return presentResult.outcome!;
        }

        final showError =
            presentResult.showError ??
            const AdError(
              code: AdErrorCode.showFailed,
              message: 'Ad failed to present on screen',
            );
        lastShowError = showError;
        lastFailedShowSource = winner.source;
        emitEvent(AdAttemptFailed(source: winner.source, error: showError));
        _telemetry(
          sessionId: sessionId,
          name: 'adShowFailed',
          placement: placement,
          network: winner.source.network,
          unitId: winner.source.unitId,
          tierIndex: winner.source.tierIndex,
          errorCode: showError.code.name,
          detail: showError.networkCode,
        );
      }

      if (lastShowError != null) {
        _telemetry(
          sessionId: sessionId,
          name: 'sessionOutcome',
          placement: placement,
          network: lastFailedShowSource?.network,
          unitId: lastFailedShowSource?.unitId,
          errorCode: lastShowError.code.name,
          latencyMs: elapsed().inMilliseconds,
        );
        return AdFailed(
          error: lastShowError,
          waited: elapsed(),
          source: lastFailedShowSource,
        );
      }

      final sessionTimedOut =
          totalBudgetExhausted ||
          elapsed() >= placementConfig.totalTimeout ||
          (attempts.isNotEmpty &&
              attempts.every((a) => a.error?.code == AdErrorCode.timeout));
      final reason =
          sessionTimedOut
              ? UnavailableReason.timeout
              : UnavailableReason.noFill;
      _telemetry(
        sessionId: sessionId,
        name: 'sessionOutcome',
        placement: placement,
        detail: 'unavailable:${reason.name}',
        latencyMs: elapsed().inMilliseconds,
      );
      return AdUnavailable(
        reason: reason,
        waited: elapsed(),
        attempts: List.unmodifiable(attempts),
      );
    } finally {
      _isShowing = false;
    }
  }

  Future<_TierLoadResult> _loadParallelTier({
    required TierConfig tier,
    required int tierIndex,
    required Duration timeout,
    required ServerSideVerification? verification,
    required void Function(AdEvent) emitEvent,
    required String sessionId,
    required String placement,
  }) async {
    final futures = <Future<_SingleLoadResult>>[];
    for (final sourceConfig in tier.sources) {
      final source = sourceConfig.toSourceInfo(tierIndex);
      if (_circuitBreaker.shouldSkip(source)) {
        _log(AdLogLevel.debug, 'Circuit open, skipping ${source.key}');
        continue;
      }
      futures.add(
        _loadSingleSource(
          source: source,
          timeout: timeout,
          verification: verification,
          emitEvent: emitEvent,
          sessionId: sessionId,
          placement: placement,
        ),
      );
    }

    if (futures.isEmpty) {
      return const _TierLoadResult(loaded: [], attempts: []);
    }

    final results = await Future.wait(futures);
    final loaded = <LoadedRewardedAd>[];
    final attempts = <AdAttempt>[];
    for (final res in results) {
      attempts.add(res.attempt);
      if (res.ad != null) {
        loaded.add(res.ad!);
      }
    }

    return _TierLoadResult(loaded: loaded, attempts: attempts);
  }

  Future<_TierLoadResult> _loadSequentialTier({
    required TierConfig tier,
    required int tierIndex,
    required Duration timeout,
    required ServerSideVerification? verification,
    required void Function(AdEvent) emitEvent,
    required String sessionId,
    required String placement,
  }) async {
    final attempts = <AdAttempt>[];
    final startedAt = _now();

    for (final sourceConfig in tier.sources) {
      final remaining = timeout - _now().difference(startedAt);
      if (remaining <= Duration.zero) {
        break;
      }

      final source = sourceConfig.toSourceInfo(tierIndex);
      if (_circuitBreaker.shouldSkip(source)) {
        _log(AdLogLevel.debug, 'Circuit open, skipping ${source.key}');
        continue;
      }

      final res = await _loadSingleSource(
        source: source,
        timeout: remaining,
        verification: verification,
        emitEvent: emitEvent,
        sessionId: sessionId,
        placement: placement,
      );
      attempts.add(res.attempt);
      if (res.ad != null) {
        return _TierLoadResult(loaded: [res.ad!], attempts: attempts);
      }
    }

    return _TierLoadResult(loaded: const [], attempts: attempts);
  }

  Future<_SingleLoadResult> _loadSingleSource({
    required AdSourceInfo source,
    required Duration timeout,
    required ServerSideVerification? verification,
    required void Function(AdEvent) emitEvent,
    required String sessionId,
    required String placement,
  }) async {
    final startedAt = _now();
    final adapter = _adapters[source.network];
    if (adapter == null) {
      final error = AdError(
        code: AdErrorCode.invalidConfig,
        message: 'No adapter registered for network "${source.network}"',
      );
      _circuitBreaker.recordFailure(
        source.key,
        error.code,
        _config.circuitBreaker,
      );
      emitEvent(AdAttemptFailed(source: source, error: error));
      return _SingleLoadResult(
        attempt: AdAttempt(
          source: source,
          succeeded: false,
          latency: Duration.zero,
          error: error,
        ),
      );
    }

    emitEvent(AdLoading(source));
    _telemetry(
      sessionId: sessionId,
      name: 'attemptStart',
      placement: placement,
      network: source.network,
      unitId: source.unitId,
      tierIndex: source.tierIndex,
    );

    Future<LoadedRewardedAd>? loadFuture;
    try {
      await _ensureAdapterInitialized(adapter).timeout(timeout);
      final remainingAfterInit = timeout - _now().difference(startedAt);
      if (remainingAfterInit <= Duration.zero) {
        throw TimeoutException('Ad load timed out during initialization');
      }
      loadFuture = adapter.load(
        RewardedLoadRequest(
          source: source,
          timeout: remainingAfterInit,
          verification: verification,
        ),
      );
      final ad = await loadFuture.timeout(remainingAfterInit);

      final latency = _now().difference(startedAt);
      _circuitBreaker.recordSuccess(source.key);
      emitEvent(AdLoaded(source));
      _telemetry(
        sessionId: sessionId,
        name: 'attemptResult',
        placement: placement,
        network: source.network,
        unitId: source.unitId,
        tierIndex: source.tierIndex,
        latencyMs: latency.inMilliseconds,
        detail: 'loaded',
      );
      return _SingleLoadResult(
        ad: ad,
        attempt: AdAttempt(source: source, succeeded: true, latency: latency),
      );
    } on TimeoutException {
      if (loadFuture != null) {
        unawaited(
          loadFuture.then((ad) => _safeDispose(ad), onError: (Object _) {}),
        );
      }
      final latency = _now().difference(startedAt);
      const error = AdError(
        code: AdErrorCode.timeout,
        message: 'Ad load timed out',
      );
      _circuitBreaker.recordFailure(
        source.key,
        error.code,
        _config.circuitBreaker,
      );
      emitEvent(AdAttemptFailed(source: source, error: error));
      _telemetry(
        sessionId: sessionId,
        name: 'attemptResult',
        placement: placement,
        network: source.network,
        unitId: source.unitId,
        tierIndex: source.tierIndex,
        latencyMs: latency.inMilliseconds,
        errorCode: error.code.name,
      );
      return _SingleLoadResult(
        attempt: AdAttempt(
          source: source,
          succeeded: false,
          latency: latency,
          error: error,
        ),
      );
    } on AdLoadException catch (e) {
      final latency = _now().difference(startedAt);
      _circuitBreaker.recordFailure(
        source.key,
        e.error.code,
        _config.circuitBreaker,
      );
      emitEvent(AdAttemptFailed(source: source, error: e.error));
      _telemetry(
        sessionId: sessionId,
        name: 'attemptResult',
        placement: placement,
        network: source.network,
        unitId: source.unitId,
        tierIndex: source.tierIndex,
        latencyMs: latency.inMilliseconds,
        errorCode: e.error.code.name,
        detail: e.error.networkCode,
      );
      return _SingleLoadResult(
        attempt: AdAttempt(
          source: source,
          succeeded: false,
          latency: latency,
          error: e.error,
        ),
      );
    } catch (e) {
      final latency = _now().difference(startedAt);
      final error = AdError(
        code: AdErrorCode.internal,
        message: 'Unexpected load error: $e',
      );
      _circuitBreaker.recordFailure(
        source.key,
        error.code,
        _config.circuitBreaker,
      );
      emitEvent(AdAttemptFailed(source: source, error: error));
      _telemetry(
        sessionId: sessionId,
        name: 'attemptResult',
        placement: placement,
        network: source.network,
        unitId: source.unitId,
        tierIndex: source.tierIndex,
        latencyMs: latency.inMilliseconds,
        errorCode: error.code.name,
      );
      return _SingleLoadResult(
        attempt: AdAttempt(
          source: source,
          succeeded: false,
          latency: latency,
          error: error,
        ),
      );
    }
  }

  /// Selects the single highest-value ad in [loaded], immediately reports loss
  /// and disposes all non-winners, and awaits win notification on the winner
  /// right before `show()`.
  Future<LoadedRewardedAd> _selectWinnerAndSettleTier(
    List<LoadedRewardedAd> loaded,
  ) async {
    assert(loaded.isNotEmpty);
    if (loaded.length == 1) {
      final sole = loaded.first;
      if (_hasPositiveEcpm(sole)) {
        await _safeReportBid(sole, win: true);
      }
      return sole;
    }

    final indexed = loaded.indexed.toList(growable: false)..sort((a, b) {
      final scoreCmp = _rankingScoreOf(b.$2).compareTo(_rankingScoreOf(a.$2));
      if (scoreCmp != 0) return scoreCmp;
      return a.$1.compareTo(b.$1);
    });
    final sorted = [for (final entry in indexed) entry.$2];

    final winner = sorted.first;
    final winnerScore = _positivePriceOf(winner);
    final runnerUpScore = _positivePriceOf(sorted[1]);

    for (var i = 1; i < sorted.length; i++) {
      final loser = sorted[i];
      if (_hasPositiveEcpm(loser)) {
        await _safeReportBid(loser, win: false, secondPrice: winnerScore);
      }
      await _safeDispose(loser);
    }

    if (_hasPositiveEcpm(winner)) {
      await _safeReportBid(winner, win: true, secondPrice: runnerUpScore);
    }

    return winner;
  }

  static bool _hasPositiveEcpm(LoadedRewardedAd ad) {
    final ecpm = ad.ecpm;
    return ecpm != null && ecpm.isFinite && ecpm > 0;
  }

  static double _rankingScoreOf(LoadedRewardedAd ad) {
    final ecpm = ad.ecpm;
    if (ecpm != null && ecpm.isFinite && ecpm > 0) return ecpm;
    final floor = ad.source.floorEcpm;
    if (floor != null && floor.isFinite && floor > 0) return floor;
    return 0;
  }

  static double? _positivePriceOf(LoadedRewardedAd ad) {
    final ecpm = ad.ecpm;
    if (ecpm != null && ecpm.isFinite && ecpm > 0) return ecpm;
    final floor = ad.source.floorEcpm;
    if (floor != null && floor.isFinite && floor > 0) return floor;
    return null;
  }

  Future<void> _safeReportBid(
    LoadedRewardedAd ad, {
    required bool win,
    double? secondPrice,
  }) async {
    try {
      await ad.reportBidResult(win: win, secondPrice: secondPrice);
    } catch (_) {
      // Best-effort bid reporting.
    }
  }

  Future<void> _safeDispose(LoadedRewardedAd ad) async {
    try {
      await ad.dispose();
    } catch (_) {
      // Best-effort cleanup.
    }
  }

  Future<_PresentResult> _presentSingleAd({
    required LoadedRewardedAd ad,
    required Duration showTimeout,
    required DateTime startedAt,
    required String sessionId,
    required String placement,
    required void Function(AdEvent) emitEvent,
  }) async {
    final completer = Completer<_PresentResult>();
    var shown = false;
    var closedEmitted = false;
    var rewarded = false;
    String? networkTransId;
    DateTime? shownAt;
    StreamSubscription<AdEvent>? sub;

    final showTimer = Timer(showTimeout, () {
      if (!shown && !completer.isCompleted) {
        completer.complete(
          const _PresentResult(
            showError: AdError(
              code: AdErrorCode.timeout,
              message: 'Timed out waiting for ad presentation',
            ),
          ),
        );
      }
    });

    void markShownIfNeeded() {
      if (shown) return;
      shown = true;
      shownAt = _now();
      showTimer.cancel();
      emitEvent(AdShown(ad.source));
      _telemetry(
        sessionId: sessionId,
        name: 'adShown',
        placement: placement,
        network: ad.source.network,
        unitId: ad.source.unitId,
        latencyMs: shownAt!.difference(startedAt).inMilliseconds,
      );
    }

    void completeAfterClose() {
      if (completer.isCompleted) return;
      final waited = _now().difference(startedAt);
      final watchMs =
          shownAt != null ? _now().difference(shownAt!).inMilliseconds : 0;
      _telemetry(
        sessionId: sessionId,
        name: 'adClosed',
        placement: placement,
        network: ad.source.network,
        unitId: ad.source.unitId,
        latencyMs: watchMs,
      );
      final outcome =
          rewarded
              ? RewardEarned(
                source: ad.source,
                waited: waited,
                networkTransId: networkTransId,
              )
              : AdDismissed(source: ad.source, waited: waited);
      _telemetry(
        sessionId: sessionId,
        name: 'sessionOutcome',
        placement: placement,
        network: ad.source.network,
        unitId: ad.source.unitId,
        latencyMs: waited.inMilliseconds,
        detail: rewarded ? 'rewardEarned' : 'dismissed',
      );
      completer.complete(_PresentResult(outcome: outcome));
    }

    try {
      sub = ad.show().listen(
        (event) {
          switch (event) {
            case AdShown():
              markShownIfNeeded();
            case AdClicked():
              markShownIfNeeded();
              emitEvent(event);
            case AdRewarded(networkTransId: final txId):
              markShownIfNeeded();
              if (!rewarded) {
                rewarded = true;
                networkTransId = txId;
                emitEvent(event);
                _telemetry(
                  sessionId: sessionId,
                  name: 'adRewarded',
                  placement: placement,
                  network: ad.source.network,
                  unitId: ad.source.unitId,
                );
              } else if (networkTransId == null && txId != null) {
                networkTransId = txId;
              }
            case AdClosed():
              if (!shown) {
                // Never emit an orphan AdClosed without AdShown; treat premature
                // close prior to visibility as a pre-show failure.
                showTimer.cancel();
                if (!completer.isCompleted) {
                  completer.complete(
                    const _PresentResult(
                      showError: AdError(
                        code: AdErrorCode.showFailed,
                        message: 'Ad closed before becoming visible',
                      ),
                    ),
                  );
                }
                return;
              }
              if (!closedEmitted) {
                closedEmitted = true;
                emitEvent(event);
              }
              completeAfterClose();
            case AdLoading() || AdLoaded() || AdAttemptFailed():
              emitEvent(event);
          }
        },
        onError: (Object error) {
          if (shown) {
            // Invariant 4: Once AdShown has been emitted, ignore mid-play
            // stream errors and wait strictly for user dismissal (AdClosed).
            _log(
              AdLogLevel.warning,
              'Ignored mid-play error after AdShown for ${ad.source.key}',
              error: error,
            );
            return;
          }
          showTimer.cancel();
          final adError =
              error is AdError
                  ? error
                  : AdError(
                    code: AdErrorCode.showFailed,
                    message: error.toString(),
                  );
          if (!completer.isCompleted) {
            completer.complete(_PresentResult(showError: adError));
          }
        },
        onDone: () {
          showTimer.cancel();
          if (completer.isCompleted) return;
          if (shown) {
            // Guarantee strict AdShown <-> AdClosed 1:1 pairing even if a
            // custom adapter closes its stream without emitting AdClosed.
            if (!closedEmitted) {
              closedEmitted = true;
              emitEvent(const AdClosed());
            }
            completeAfterClose();
          } else {
            completer.complete(
              const _PresentResult(
                showError: AdError(
                  code: AdErrorCode.showFailed,
                  message: 'Ad show stream ended before AdShown',
                ),
              ),
            );
          }
        },
        cancelOnError: false,
      );

      return await completer.future;
    } catch (e) {
      if (!shown) {
        final adError =
            e is AdError
                ? e
                : AdError(code: AdErrorCode.showFailed, message: e.toString());
        return _PresentResult(showError: adError);
      }
      rethrow;
    } finally {
      showTimer.cancel();
      await sub?.cancel();
      await _safeDispose(ad);
    }
  }

  Future<void> _ensureAdapterInitialized(RewardedAdapter adapter) {
    final existing = _adapterInitFutures[adapter.network];
    if (existing != null) return existing;

    final privacyAtStart = _privacy;
    final future = adapter
        .initialize(privacyAtStart)
        .then((_) async {
          _initializedAdapters.add(adapter.network);
          if (_privacy != privacyAtStart) {
            try {
              await adapter.updatePrivacy(_privacy);
            } catch (_) {
              // Best-effort sync of privacy updated during initialization.
            }
          }
        })
        .catchError((Object error) {
          _adapterInitFutures.remove(adapter.network);
          if (error is AdLoadException) {
            throw error;
          }
          throw AdLoadException(
            AdError(
              code: AdErrorCode.internal,
              message:
                  'Adapter "${adapter.network}" initialization failed: $error',
            ),
          );
        });

    _adapterInitFutures[adapter.network] = future;
    return future;
  }

  void _telemetry({
    required String sessionId,
    required String name,
    String? placement,
    String? network,
    String? unitId,
    int? tierIndex,
    int? latencyMs,
    String? errorCode,
    String? detail,
  }) {
    final callback = _onEvent;
    if (callback == null) return;
    try {
      callback(
        AdTelemetryEvent(
          sessionId: sessionId,
          name: name,
          timestamp: _now(),
          placement: placement,
          network: network,
          unitId: unitId,
          tierIndex: tierIndex,
          latencyMs: latencyMs,
          errorCode: errorCode,
          detail: detail,
        ),
      );
    } catch (_) {
      // Never allow host telemetry callbacks to disrupt ad scheduling.
    }
  }

  void _log(AdLogLevel level, String message, {Object? error}) {
    final callback = _logger;
    if (callback == null) return;
    try {
      callback(
        AdLogRecord(
          level: level,
          message: message,
          timestamp: _now(),
          error: error,
        ),
      );
    } catch (_) {
      // Never allow host logger callbacks to disrupt ad scheduling.
    }
  }
}

class _TierLoadResult {
  const _TierLoadResult({required this.loaded, required this.attempts});

  final List<LoadedRewardedAd> loaded;
  final List<AdAttempt> attempts;
}

class _SingleLoadResult {
  const _SingleLoadResult({required this.attempt, this.ad});

  final LoadedRewardedAd? ad;
  final AdAttempt attempt;
}

class _PresentResult {
  const _PresentResult({this.outcome, this.showError});

  final RewardedOutcome? outcome;
  final AdError? showError;
}
