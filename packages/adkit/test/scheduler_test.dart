import 'dart:async';

import 'package:adkit/adkit.dart';
import 'package:adkit_fake/adkit_fake.dart';
import 'package:test/test.dart';

AdKitConfig _buildConfig({
  bool enabled = true,
  int totalTimeoutMs = 5000,
  int showTimeoutMs = 500,
  int failureThreshold = 4,
  int cooldownSeconds = 60,
  List<Map<String, Object?>>? routes,
}) {
  return AdKitConfig.fromJson({
    'version': 1,
    'enabled': enabled,
    'circuit_breaker': {
      'failure_threshold': failureThreshold,
      'cooldown_seconds': cooldownSeconds,
    },
    'placements': {
      'reward_main': {
        'total_timeout_ms': totalTimeoutMs,
        'show_timeout_ms': showTimeoutMs,
        'routes':
            routes ??
            [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'parallel': true,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_a1',
                        'floor_ecpm': 10000,
                      },
                      {
                        'network': 'fake_b',
                        'unit_id': 'u_b1',
                        'floor_ecpm': 10000,
                      },
                    ],
                  },
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {'network': 'fake_a', 'unit_id': 'u_a2', 'floor_ecpm': 0},
                    ],
                  },
                ],
              },
            ],
      },
      'reward_alias': {'alias_of': 'reward_main'},
    },
  });
}

void main() {
  tearDown(() async {
    await AdKit.reset();
  });

  group('RewardedScheduler', () {
    test(
      'returns RewardEarned, binds SSV at load time, and emits paired AdShown/AdClosed',
      () async {
        final adapterA = FakeRewardedAdapter(network: 'fake_a');
        final adapterB = FakeRewardedAdapter(
          network: 'fake_b',
          defaultBehavior: const FakeAdBehavior(
            loadError: AdError(code: AdErrorCode.noFill, message: 'no fill'),
          ),
        );
        adapterA.enqueue('u_a1', [
          const FakeAdBehavior(
            ecpm: 30000,
            emitClick: true,
            networkTransId: 'tx_999',
          ),
        ]);

        final telemetry = <AdTelemetryEvent>[];
        await AdKit.initialize(
          adapters: [adapterA, adapterB],
          defaultConfig: _buildConfig(),
          platformOverride: 'ios',
          onEvent: telemetry.add,
        );

        final session = AdKit.instance.showRewarded(
          placement: 'reward_alias',
          verification: const ServerSideVerification(
            userId: 'u_1',
            customData: 'ticket_1',
          ),
        );

        final events = <AdEvent>[];
        final sub = session.events.listen(events.add);
        final outcome = await session.outcome;
        await sub.cancel();

        expect(outcome, isA<RewardEarned>());
        final earned = outcome as RewardEarned;
        expect(earned.source.unitId, 'u_a1');
        expect(earned.networkTransId, 'tx_999');

        expect(events.whereType<AdLoading>(), isNotEmpty);
        expect(events.whereType<AdShown>(), hasLength(1));
        expect(events.whereType<AdClicked>(), hasLength(1));
        expect(events.whereType<AdRewarded>(), hasLength(1));
        expect(events.whereType<AdClosed>(), hasLength(1));

        expect(adapterA.loadedAds.single.verification?.userId, 'u_1');
        expect(adapterA.loadedAds.single.verification?.customData, 'ticket_1');
        expect(adapterA.loadedAds.single.disposed, isTrue);
        expect(telemetry.any((e) => e.name == 'sessionOutcome'), isTrue);
      },
    );

    test(
      'always starts from tier 0 on every session (no low-floor cache cannibalization)',
      () async {
        final trace = <String>[];
        final adapter = FakeRewardedAdapter(
          network: 'fake_a',
          eventTrace: trace,
        );
        // Session 1: tier 0 no-fill -> falls back to tier 1 (fallback).
        // Session 2: must start at tier 0 again and play high-floor tier 0!
        adapter.enqueue('u_high', [
          const FakeAdBehavior(
            loadError: AdError(code: AdErrorCode.noFill, message: 'no fill'),
          ),
          const FakeAdBehavior(networkTransId: 'tx_high_s2'),
        ]);
        adapter.enqueue('u_fallback', [
          const FakeAdBehavior(networkTransId: 'tx_fallback_s1'),
        ]);

        await AdKit.initialize(
          adapters: [adapter],
          defaultConfig: _buildConfig(
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_high',
                        'floor_ecpm': 26000,
                      },
                    ],
                  },
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_fallback',
                        'floor_ecpm': 0,
                      },
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        final first =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect((first as RewardEarned).networkTransId, 'tx_fallback_s1');

        final second =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect((second as RewardEarned).networkTransId, 'tx_high_s2');

        expect(adapter.loadRequests.map((r) => r.source.unitId).toList(), [
          'u_high',
          'u_fallback',
          'u_high',
        ]);
      },
    );

    test(
      'immediately sends loss+dispose to losers and awaits winner win before show()',
      () async {
        final trace = <String>[];
        final adapterA = FakeRewardedAdapter(
          network: 'fake_a',
          eventTrace: trace,
        );
        final adapterB = FakeRewardedAdapter(
          network: 'fake_b',
          eventTrace: trace,
        );
        adapterA.enqueue('u_a1', [
          const FakeAdBehavior(
            ecpm: 15000,
            bidReportDelay: Duration(milliseconds: 20),
          ),
        ]);
        adapterB.enqueue('u_b1', [
          const FakeAdBehavior(
            ecpm: 42000,
            bidReportDelay: Duration(milliseconds: 30),
            networkTransId: 'tx_b',
          ),
        ]);

        await AdKit.initialize(
          adapters: [adapterA, adapterB],
          defaultConfig: _buildConfig(),
          platformOverride: 'ios',
        );

        final outcome =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(outcome, isA<RewardEarned>());
        expect((outcome as RewardEarned).source.unitId, 'u_b1');

        // Verify bid report values.
        expect(adapterB.loadedAds.single.bidReports.single.win, isTrue);
        expect(adapterB.loadedAds.single.bidReports.single.secondPrice, 15000);
        expect(adapterA.loadedAds.single.bidReports.single.win, isFalse);
        expect(adapterA.loadedAds.single.bidReports.single.secondPrice, 42000);

        // Verify strict ordering: loser loss+dispose finishes, then winner win
        // finishes BEFORE winner.show() is called!
        final loserLossDone = trace.indexOf('u_a1:bid_loss_done:42000.0');
        final loserDispose = trace.indexOf('u_a1:dispose');
        final winnerWinDone = trace.indexOf('u_b1:bid_win_done:15000.0');
        final winnerShow = trace.indexOf('u_b1:show');
        final winnerDispose = trace.indexOf('u_b1:dispose');

        expect(loserLossDone, greaterThanOrEqualTo(0));
        expect(loserDispose, greaterThan(loserLossDone));
        expect(winnerWinDone, greaterThan(loserDispose));
        expect(winnerShow, greaterThan(winnerWinDone));
        expect(winnerDispose, greaterThan(winnerShow));
      },
    );

    test(
      'skips reportBidResult for fixed-floor/mediation units with null ecpm',
      () async {
        final adapterA = FakeRewardedAdapter(network: 'fake_a');
        final adapterB = FakeRewardedAdapter(network: 'fake_b');
        // u_a1 is fixed-floor 26000 (ecpm: null); u_b1 is bidding (ecpm: 18000).
        adapterA.enqueue('u_a1', [const FakeAdBehavior(ecpm: null)]);
        adapterB.enqueue('u_b1', [const FakeAdBehavior(ecpm: 18000)]);

        await AdKit.initialize(
          adapters: [adapterA, adapterB],
          defaultConfig: _buildConfig(
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'parallel': true,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_a1',
                        'floor_ecpm': 26000,
                      },
                      {'network': 'fake_b', 'unit_id': 'u_b1'},
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        final outcome =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(outcome, isA<RewardEarned>());
        expect((outcome as RewardEarned).source.unitId, 'u_a1');

        // Fixed-floor winner (ecpm == null) does not receive reportBidResult.
        expect(adapterA.loadedAds.single.bidReports, isEmpty);
        // Bidding loser receives loss with winner's floor price (26000) and is disposed.
        expect(adapterB.loadedAds.single.bidReports.single.win, isFalse);
        expect(adapterB.loadedAds.single.bidReports.single.secondPrice, 26000);
        expect(adapterB.loadedAds.single.disposed, isTrue);
      },
    );

    test(
      'advances to next tier when winner fails before AdShown (!hasShown)',
      () async {
        final adapterA = FakeRewardedAdapter(network: 'fake_a');
        adapterA.enqueue('u_tier0', [
          const FakeAdBehavior(
            showError: AdError(
              code: AdErrorCode.showFailed,
              message: 'expired before show',
            ),
          ),
        ]);
        adapterA.enqueue('u_tier1', [
          const FakeAdBehavior(networkTransId: 'tx_recovered_tier1'),
        ]);

        await AdKit.initialize(
          adapters: [adapterA],
          defaultConfig: _buildConfig(
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier0',
                        'floor_ecpm': 26000,
                      },
                    ],
                  },
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier1',
                        'floor_ecpm': 0,
                      },
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        final outcome =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(outcome, isA<RewardEarned>());
        expect((outcome as RewardEarned).networkTransId, 'tx_recovered_tier1');
        expect(adapterA.loadedAds[0].disposed, isTrue);
        expect(adapterA.loadedAds[1].disposed, isTrue);
      },
    );

    test(
      'returns AdFailed when pre-show fails and subsequent tiers have no fill',
      () async {
        final adapterA = FakeRewardedAdapter(network: 'fake_a');
        adapterA.enqueue('u_tier0', [
          const FakeAdBehavior(hangBeforeShow: true),
        ]);
        adapterA.enqueue('u_tier1', [
          const FakeAdBehavior(
            loadError: AdError(code: AdErrorCode.noFill, message: 'empty'),
          ),
        ]);

        await AdKit.initialize(
          adapters: [adapterA],
          defaultConfig: _buildConfig(
            showTimeoutMs: 200,
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier0',
                        'floor_ecpm': 26000,
                      },
                    ],
                  },
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier1',
                        'floor_ecpm': 0,
                      },
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        final outcome =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(outcome, isA<AdFailed>());
        expect((outcome as AdFailed).error.code, AdErrorCode.timeout);
        expect(outcome.source?.unitId, 'u_tier0');
      },
    );

    test(
      'ignores mid-play stream error after AdShown and waits strictly for AdClosed',
      () async {
        final adapterA = FakeRewardedAdapter(network: 'fake_a');
        adapterA.enqueue('u_tier0', [
          const FakeAdBehavior(
            midPlayError: AdError(
              code: AdErrorCode.showFailed,
              message: 'video playback buffer error',
            ),
            earnReward: false,
            closeDelay: Duration(milliseconds: 30),
          ),
        ]);
        // Tier 1 MUST NOT be loaded because tier 0 already showed on screen!
        adapterA.enqueue('u_tier1', [
          const FakeAdBehavior(networkTransId: 'should_not_load'),
        ]);

        await AdKit.initialize(
          adapters: [adapterA],
          defaultConfig: _buildConfig(
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier0',
                        'floor_ecpm': 26000,
                      },
                    ],
                  },
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier1',
                        'floor_ecpm': 0,
                      },
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        final session = AdKit.instance.showRewarded(placement: 'reward_main');
        final events = <AdEvent>[];
        final sub = session.events.listen(events.add);
        final outcome = await session.outcome;
        await sub.cancel();

        expect(outcome, isA<AdDismissed>());
        expect((outcome as AdDismissed).source.unitId, 'u_tier0');
        expect(events.whereType<AdShown>(), hasLength(1));
        expect(events.whereType<AdClosed>(), hasLength(1));
        expect(adapterA.loadRequests.map((r) => r.source.unitId), ['u_tier0']);
      },
    );

    test(
      'synthesizes AdClosed if stream ends after AdShown without AdClosed',
      () async {
        final adapterA = FakeRewardedAdapter(
          network: 'fake_a',
          defaultBehavior: const FakeAdBehavior(
            omitClosedEvent: true,
            earnReward: true,
            networkTransId: 'tx_synth',
          ),
        );

        await AdKit.initialize(
          adapters: [adapterA],
          defaultConfig: _buildConfig(
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'sources': [
                      {'network': 'fake_a', 'unit_id': 'u_1'},
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        final session = AdKit.instance.showRewarded(placement: 'reward_main');
        final events = <AdEvent>[];
        final sub = session.events.listen(events.add);
        final outcome = await session.outcome;
        await sub.cancel();

        expect(outcome, isA<RewardEarned>());
        expect(events.whereType<AdShown>(), hasLength(1));
        expect(events.whereType<AdClosed>(), hasLength(1));
      },
    );

    test('returns AdUnavailable(busy) on concurrent showRewarded', () async {
      final adapterA = FakeRewardedAdapter(
        network: 'fake_a',
        defaultBehavior: const FakeAdBehavior(
          showDelay: Duration(milliseconds: 120),
        ),
      );

      await AdKit.initialize(
        adapters: [adapterA],
        defaultConfig: _buildConfig(
          routes: [
            {
              'when': {
                'platform': ['ios'],
              },
              'tiers': [
                {
                  'sources': [
                    {'network': 'fake_a', 'unit_id': 'u_1'},
                  ],
                },
              ],
            },
          ],
        ),
        platformOverride: 'ios',
      );

      final first = AdKit.instance.showRewarded(placement: 'reward_main');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final secondOutcome =
          await AdKit.instance.showRewarded(placement: 'reward_main').outcome;

      expect(secondOutcome, isA<AdUnavailable>());
      expect((secondOutcome as AdUnavailable).reason, UnavailableReason.busy);
      expect(await first.outcome, isA<RewardEarned>());
    });

    test(
      'circuit breaker trips high-floor source, exempts network/invalidConfig, and never skips fallback (floor <= 0)',
      () async {
        var fakeNow = DateTime(2026, 1, 1, 12, 0, 0);
        final adapterA = FakeRewardedAdapter(network: 'fake_a');

        // u_high (floor_ecpm: 26000):
        // 1) network error -> exempt
        // 2) invalidConfig error -> exempt
        // 3) noFill #1 -> count=1
        // 4) noFill #2 -> count=2 -> trips threshold(2)!
        // 5) skipped during cooldown!
        // 6) after cooldown -> succeeds!
        adapterA.enqueue('u_high', [
          const FakeAdBehavior(
            loadError: AdError(code: AdErrorCode.network, message: 'offline'),
          ),
          const FakeAdBehavior(
            loadError: AdError(
              code: AdErrorCode.invalidConfig,
              message: 'config err',
            ),
          ),
          const FakeAdBehavior(
            loadError: AdError(code: AdErrorCode.noFill, message: 'fail 1'),
          ),
          const FakeAdBehavior(
            loadError: AdError(code: AdErrorCode.noFill, message: 'fail 2'),
          ),
          const FakeAdBehavior(networkTransId: 'recovered_high'),
        ]);

        // u_fallback (floor_ecpm: 0): always fails noFill 5 times -> NEVER skipped!
        adapterA.enqueue('u_fallback', [
          for (var i = 0; i < 5; i++)
            const FakeAdBehavior(
              loadError: AdError(code: AdErrorCode.noFill, message: 'fb empty'),
            ),
        ]);

        await AdKit.initialize(
          adapters: [adapterA],
          defaultConfig: _buildConfig(
            failureThreshold: 2,
            cooldownSeconds: 60,
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_high',
                        'floor_ecpm': 26000,
                      },
                    ],
                  },
                  {
                    'parallel': false,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_fallback',
                        'floor_ecpm': 0,
                      },
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
          now: () => fakeNow,
        );

        // Calls 1..4: u_high is attempted all 4 times (first 2 were exempt).
        for (var i = 0; i < 4; i++) {
          expect(
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome,
            isA<AdUnavailable>(),
          );
        }
        expect(
          adapterA.loadRequests.where((r) => r.source.unitId == 'u_high'),
          hasLength(4),
        );
        expect(
          adapterA.loadRequests.where((r) => r.source.unitId == 'u_fallback'),
          hasLength(4),
        );

        // Call 5 (within cooldown): u_high is skipped, u_fallback is STILL called!
        expect(
          await AdKit.instance.showRewarded(placement: 'reward_main').outcome,
          isA<AdUnavailable>(),
        );
        expect(
          adapterA.loadRequests.where((r) => r.source.unitId == 'u_high'),
          hasLength(4),
        );
        expect(
          adapterA.loadRequests.where((r) => r.source.unitId == 'u_fallback'),
          hasLength(5),
        );

        // Call 6 (after cooldown): u_high is retried and succeeds!
        fakeNow = fakeNow.add(const Duration(seconds: 61));
        final recovered =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(recovered, isA<RewardEarned>());
        expect((recovered as RewardEarned).networkTransId, 'recovered_high');
        expect(
          adapterA.loadRequests.where((r) => r.source.unitId == 'u_high'),
          hasLength(5),
        );
      },
    );

    test(
      'returns AdUnavailable(disabled / noMatchingRoute / timeout) and disposes late-arriving ad',
      () async {
        final slowAdapter = FakeRewardedAdapter(
          network: 'fake_a',
          defaultBehavior: const FakeAdBehavior(
            loadDelay: Duration(milliseconds: 350),
          ),
        );

        await AdKit.initialize(
          adapters: [slowAdapter],
          defaultConfig: _buildConfig(
            totalTimeoutMs: 200,
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'sources': [
                      {'network': 'fake_a', 'unit_id': 'u_slow'},
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        // Unknown placement -> noMatchingRoute
        final missing =
            await AdKit.instance.showRewarded(placement: 'unknown').outcome;
        expect(missing, isA<AdUnavailable>());
        expect(
          (missing as AdUnavailable).reason,
          UnavailableReason.noMatchingRoute,
        );

        // Total timeout -> timeout & late-arriving ad gets disposed
        final timedOut =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(timedOut, isA<AdUnavailable>());
        expect((timedOut as AdUnavailable).reason, UnavailableReason.timeout);

        await Future<void>.delayed(const Duration(milliseconds: 250));
        expect(slowAdapter.loadedAds, isNotEmpty);
        expect(slowAdapter.loadedAds.first.disposed, isTrue);

        // Disabled config -> disabled
        await AdKit.reset();
        await AdKit.initialize(
          adapters: [slowAdapter],
          defaultConfig: _buildConfig(enabled: false),
          platformOverride: 'ios',
        );
        final disabled =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(disabled, isA<AdUnavailable>());
        expect((disabled as AdUnavailable).reason, UnavailableReason.disabled);
      },
    );

    test(
      'preserves AdLoadException error code when adapter initialize fails',
      () async {
        final failingInitAdapter = FakeRewardedAdapter(
          network: 'fake_a',
          initError: const AdLoadException(
            AdError(
              code: AdErrorCode.invalidConfig,
              message: 'bad app id',
              networkCode: '40001',
            ),
          ),
        );

        await AdKit.initialize(
          adapters: [failingInitAdapter],
          defaultConfig: _buildConfig(
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'sources': [
                      {'network': 'fake_a', 'unit_id': 'u_1'},
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        final outcome =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(outcome, isA<AdUnavailable>());
        final attempt = (outcome as AdUnavailable).attempts.first;
        expect(attempt.error?.code, AdErrorCode.invalidConfig);
        expect(attempt.error?.networkCode, '40001');
      },
    );

    test(
      'never emits orphan AdClosed on premature close before AdShown and falls back to next tier',
      () async {
        final adapterA = FakeRewardedAdapter(network: 'fake_a');
        adapterA.enqueue('u_tier0', [
          const FakeAdBehavior(prematureCloseBeforeShow: true),
        ]);
        adapterA.enqueue('u_tier1', [
          const FakeAdBehavior(
            rewardBeforeShow: true,
            networkTransId: 'tx_out_of_order',
          ),
        ]);

        await AdKit.initialize(
          adapters: [adapterA],
          defaultConfig: _buildConfig(
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier0',
                        'floor_ecpm': 26000,
                      },
                    ],
                  },
                  {
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier1',
                        'floor_ecpm': 0,
                      },
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        final session = AdKit.instance.showRewarded(placement: 'reward_main');
        final events = <AdEvent>[];
        final sub = session.events.listen(events.add);
        final outcome = await session.outcome;
        await sub.cancel();

        expect(outcome, isA<RewardEarned>());
        expect((outcome as RewardEarned).networkTransId, 'tx_out_of_order');
        // Strict 1:1 AdShown <-> AdClosed pairing!
        expect(events.whereType<AdShown>(), hasLength(1));
        expect(events.whereType<AdClosed>(), hasLength(1));
        expect(
          events.indexOf(events.whereType<AdShown>().single),
          lessThan(events.indexOf(events.whereType<AdRewarded>().single)),
        );
      },
    );

    test(
      'reports noFill (not timeout) when tier 0 times out but fallback tier returns noFill within totalTimeout',
      () async {
        final adapterA = FakeRewardedAdapter(network: 'fake_a');
        adapterA.enqueue('u_tier0', [
          const FakeAdBehavior(loadDelay: Duration(milliseconds: 250)),
        ]);
        adapterA.enqueue('u_tier1', [
          const FakeAdBehavior(
            loadError: AdError(code: AdErrorCode.noFill, message: 'empty'),
          ),
        ]);

        await AdKit.initialize(
          adapters: [adapterA],
          defaultConfig: _buildConfig(
            totalTimeoutMs: 5000,
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'load_timeout_ms': 120,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier0',
                        'floor_ecpm': 26000,
                      },
                    ],
                  },
                  {
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_tier1',
                        'floor_ecpm': 0,
                      },
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        // Also test synchronous back-to-back showRewarded call on the exact same tick!
        final s1 = AdKit.instance.showRewarded(placement: 'reward_main');
        final s2 = AdKit.instance.showRewarded(placement: 'reward_main');

        final o2 = await s2.outcome;
        expect(o2, isA<AdUnavailable>());
        expect((o2 as AdUnavailable).reason, UnavailableReason.busy);

        final o1 = await s1.outcome;
        expect(o1, isA<AdUnavailable>());
        final unavail = o1 as AdUnavailable;
        expect(unavail.reason, UnavailableReason.noFill);
        expect(unavail.attempts, hasLength(2));
        expect(unavail.attempts[0].error?.code, AdErrorCode.timeout);
        expect(unavail.attempts[1].error?.code, AdErrorCode.noFill);

        // Wait for late tier 0 ad to settle and confirm disposal.
        await Future<void>.delayed(const Duration(milliseconds: 200));
        expect(adapterA.loadedAds.single.disposed, isTrue);
      },
    );

    test(
      'isolates exceptions thrown by host onEvent and logger callbacks without wedging _isShowing',
      () async {
        final adapterA = FakeRewardedAdapter(
          network: 'fake_a',
          defaultBehavior: const FakeAdBehavior(
            earnReward: true,
            networkTransId: 'tx_safe',
          ),
        );

        await AdKit.initialize(
          adapters: [adapterA],
          defaultConfig: _buildConfig(
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'sources': [
                      {'network': 'fake_a', 'unit_id': 'u_1'},
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
          onEvent: (_) => throw StateError('host analytics crash'),
          logger: (_) => throw StateError('host logger crash'),
        );

        final o1 =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(o1, isA<RewardEarned>());
        expect((o1 as RewardEarned).networkTransId, 'tx_safe');

        // Subsequent session must not be stuck in UnavailableReason.busy.
        final o2 =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(o2, isA<RewardEarned>());
      },
    );

    test(
      'parallel tier tie-breaks equal floor/ecpm deterministically by configured source priority order',
      () async {
        // Primary source takes longer (60ms) than secondary source (10ms),
        // yet both tie at floor_ecpm=26000 -> primary must still win!
        final primarySlow = FakeRewardedAdapter(
          network: 'csj',
          defaultBehavior: const FakeAdBehavior(
            loadDelay: Duration(milliseconds: 60),
            networkTransId: 'tx_primary',
          ),
        );
        final secondaryFast = FakeRewardedAdapter(
          network: 'gdt',
          defaultBehavior: const FakeAdBehavior(
            loadDelay: Duration(milliseconds: 10),
            networkTransId: 'tx_secondary',
          ),
        );

        await AdKit.initialize(
          adapters: [primarySlow, secondaryFast],
          defaultConfig: _buildConfig(
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'parallel': true,
                    'load_timeout_ms': 1000,
                    'sources': [
                      {
                        'network': 'csj',
                        'unit_id': 'u_primary',
                        'floor_ecpm': 26000,
                      },
                      {
                        'network': 'gdt',
                        'unit_id': 'u_secondary',
                        'floor_ecpm': 26000,
                      },
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        final outcome =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(outcome, isA<RewardEarned>());
        final earned = outcome as RewardEarned;
        expect(earned.source.unitId, 'u_primary');
        expect(earned.networkTransId, 'tx_primary');
        expect(secondaryFast.loadedAds.single.disposed, isTrue);
      },
    );

    test(
      'adapter initialization timeout does not trip per-unit circuit breaker',
      () async {
        final adapterA = FakeRewardedAdapter(
          network: 'fake_a',
          initDelay: const Duration(milliseconds: 220),
          defaultBehavior: const FakeAdBehavior(
            earnReward: true,
            networkTransId: 'tx_after_init',
          ),
        );

        await AdKit.initialize(
          adapters: [adapterA],
          defaultConfig: _buildConfig(
            totalTimeoutMs: 1000,
            failureThreshold: 1,
            cooldownSeconds: 60,
            routes: [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'load_timeout_ms': 100,
                    'sources': [
                      {
                        'network': 'fake_a',
                        'unit_id': 'u_high',
                        'floor_ecpm': 30000,
                      },
                    ],
                  },
                ],
              },
            ],
          ),
          platformOverride: 'ios',
        );

        // First call times out while adapterA.initialize() is still running.
        final first =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(first, isA<AdUnavailable>());

        // Wait for the in-flight initialization to complete.
        await Future<void>.delayed(const Duration(milliseconds: 180));

        // Even with failure_threshold=1, u_high must NOT be circuit-broken.
        final second =
            await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
        expect(second, isA<RewardEarned>());
        expect((second as RewardEarned).networkTransId, 'tx_after_init');
      },
    );
  });
}
