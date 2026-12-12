import 'dart:async';

import 'package:adkit/adkit.dart';
import 'package:adkit_fake/adkit_fake.dart';
import 'package:test/test.dart';

class _InMemoryConfigCache implements AdConfigCache {
  Map<String, Object?>? data;
  Completer<Map<String, Object?>?>? readGate;
  bool throwOnWrite = false;

  @override
  Future<Map<String, Object?>?> read() async {
    if (readGate != null) {
      return readGate!.future;
    }
    return data;
  }

  @override
  Future<void> write(Map<String, Object?> json) async {
    if (throwOnWrite) {
      throw StateError('disk full');
    }
    data = json;
  }
}

void main() {
  tearDown(() async {
    await AdKit.reset();
  });

  test(
    'initialize is idempotent and does not eagerly initialize SDKs',
    () async {
      expect(AdKit.isInitialized, isFalse);
      expect(() => AdKit.instance, throwsStateError);

      final adapter = FakeRewardedAdapter();
      final defaultCfg = AdKitConfig.fromJson({
        'version': 1,
        'placements': {
          'reward_main': {
            'routes': [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'sources': [
                      {'network': 'fake', 'unit_id': 'u_1'},
                    ],
                  },
                ],
              },
            ],
          },
        },
      });

      final f1 = AdKit.initialize(
        adapters: [adapter],
        defaultConfig: defaultCfg,
        platformOverride: 'ios',
      );
      final f2 = AdKit.initialize(
        adapters: [adapter],
        defaultConfig: defaultCfg,
        platformOverride: 'ios',
      );

      final inst1 = await f1;
      final inst2 = await f2;
      expect(identical(inst1, inst2), isTrue);
      expect(AdKit.isInitialized, isTrue);
      expect(adapter.initCount, 0);
    },
  );

  test(
    'loads cached config and enforces monotonic remote config version',
    () async {
      final cache =
          _InMemoryConfigCache()
            ..data = {
              'version': 2,
              'placements': {
                'reward_main': {'routes': <Object>[]},
              },
            };

      var remoteVersion = 5;
      final defaultCfg = AdKitConfig.fromJson({
        'version': 1,
        'placements': {
          'reward_main': {'routes': <Object>[]},
        },
      });

      await AdKit.initialize(
        adapters: [FakeRewardedAdapter()],
        defaultConfig: defaultCfg,
        configCache: cache,
        remoteConfigFetcher:
            () async => {
              'version': remoteVersion,
              'placements': {
                'reward_main': {
                  'routes': [
                    {
                      'when': {
                        'platform': ['ios'],
                      },
                      'tiers': [
                        {
                          'sources': [
                            {'network': 'fake', 'unit_id': 'u_remote'},
                          ],
                        },
                      ],
                    },
                  ],
                },
              },
            },
        platformOverride: 'ios',
      );

      // Immediately uses cached version 2.
      expect(AdKit.instance.config.version, 2);

      // Background remote fetch updates to version 5 and writes cache.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(AdKit.instance.config.version, 5);
      expect(cache.data?['version'], 5);

      // Older remote version (< 5) is rejected.
      remoteVersion = 4;
      expect(await AdKit.instance.refreshConfig(), isFalse);
      expect(AdKit.instance.config.version, 5);

      // Same or newer version (>= 5) is accepted.
      remoteVersion = 5;
      expect(await AdKit.instance.refreshConfig(), isTrue);
    },
  );

  test(
    'warmUp initializes adapters idempotently without requesting ads and isolates errors',
    () async {
      final healthyAdapter = FakeRewardedAdapter(
        network: 'gdt',
        initDelay: const Duration(milliseconds: 20),
      );
      final brokenAdapter = FakeRewardedAdapter(
        network: 'csj',
        initError: StateError('SDK init failure'),
      );
      final logs = <AdLogRecord>[];

      final cfg = AdKitConfig.fromJson({
        'version': 1,
        'enabled': true,
        'placements': {
          'reward_main': {
            'routes': [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'sources': [
                      {'network': 'gdt', 'unit_id': 'u_1'},
                    ],
                  },
                ],
              },
            ],
          },
        },
      });

      await AdKit.initialize(
        adapters: [healthyAdapter, brokenAdapter],
        defaultConfig: cfg,
        platformOverride: 'ios',
        logger: logs.add,
      );

      // warmUp completes without throwing despite brokenAdapter failing.
      await AdKit.instance.warmUp();
      expect(healthyAdapter.initCount, 1);
      expect(brokenAdapter.initCount, 1);
      expect(healthyAdapter.loadRequests, isEmpty);
      expect(brokenAdapter.loadRequests, isEmpty);
      expect(logs.any((l) => l.level == AdLogLevel.warning), isTrue);

      // Second warmUp reuses healthyAdapter's completed init future idempotently,
      // while retrying the previously failed adapter.
      await AdKit.instance.warmUp();
      expect(healthyAdapter.initCount, 1);
      expect(brokenAdapter.initCount, 2);
      expect(healthyAdapter.loadRequests, isEmpty);
    },
  );

  test('warmUp is a no-op when config.enabled is false', () async {
    final adapter = FakeRewardedAdapter();
    final disabledCfg = AdKitConfig.fromJson({
      'version': 1,
      'enabled': false,
      'placements': {
        'reward_main': {'routes': <Object>[]},
      },
    });

    await AdKit.initialize(
      adapters: [adapter],
      defaultConfig: disabledCfg,
      platformOverride: 'ios',
    );

    await AdKit.instance.warmUp();
    expect(adapter.initCount, 0);
  });

  test(
    'updatePrivacy propagates to initialized adapters and syncs in-flight warmUp',
    () async {
      final adapter = FakeRewardedAdapter(
        initDelay: const Duration(milliseconds: 40),
      );
      final cfg = AdKitConfig.fromJson({
        'version': 1,
        'placements': {
          'reward_main': {
            'routes': [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'sources': [
                      {'network': 'fake', 'unit_id': 'u_1'},
                    ],
                  },
                ],
              },
            ],
          },
        },
      });

      await AdKit.initialize(
        adapters: [adapter],
        defaultConfig: cfg,
        platformOverride: 'ios',
        privacy: const AdPrivacy(trackingAuthorized: false),
      );

      final warmUpFuture = AdKit.instance.warmUp();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      // Update privacy while warmUp initialize() is still in flight.
      await AdKit.instance.updatePrivacy(
        const AdPrivacy(trackingAuthorized: true),
      );
      await warmUpFuture;

      expect(adapter.lastPrivacy?.trackingAuthorized, isTrue);

      // Subsequent updatePrivacy also propagates immediately.
      await AdKit.instance.updatePrivacy(
        const AdPrivacy(trackingAuthorized: false, childDirected: true),
      );
      expect(adapter.lastPrivacy?.trackingAuthorized, isFalse);
      expect(adapter.lastPrivacy?.childDirected, isTrue);
    },
  );

  test(
    'refreshConfig succeeds even if cache write throws, and reset cancels in-flight initialize',
    () async {
      final cache =
          _InMemoryConfigCache()
            ..readGate = Completer<Map<String, Object?>?>()
            ..throwOnWrite = true;
      final defaultCfg = AdKitConfig.fromJson({
        'version': 1,
        'placements': {
          'reward_main': {'routes': <Object>[]},
        },
      });

      // Start initialize gated on cache.read(), then reset() mid-flight.
      final initFuture = AdKit.initialize(
        adapters: [FakeRewardedAdapter()],
        defaultConfig: defaultCfg,
        configCache: cache,
        platformOverride: 'ios',
      );
      await AdKit.reset();
      cache.readGate!.complete(null);
      await initFuture;
      expect(AdKit.isInitialized, isFalse);

      // Re-initialize cleanly and verify refreshConfig survives cache write error.
      cache.readGate = null;
      await AdKit.initialize(
        adapters: [FakeRewardedAdapter()],
        defaultConfig: defaultCfg,
        configCache: cache,
        remoteConfigFetcher:
            () async => {
              'version': 3,
              'placements': {
                'reward_main': {'routes': <Object>[]},
              },
            },
        platformOverride: 'ios',
      );

      expect(await AdKit.instance.refreshConfig(), isTrue);
      expect(AdKit.instance.config.version, 3);
    },
  );

  test(
    'ignores stale cached config when bundled defaultConfig has a higher version',
    () async {
      final cache =
          _InMemoryConfigCache()
            ..data = {
              'version': 2,
              'placements': {
                'old_placement': {'routes': <Object>[]},
              },
            };
      final newerBundledCfg = AdKitConfig.fromJson({
        'version': 3,
        'placements': {
          'reward_main': {'routes': <Object>[]},
        },
      });

      await AdKit.initialize(
        adapters: [FakeRewardedAdapter()],
        defaultConfig: newerBundledCfg,
        configCache: cache,
        platformOverride: 'ios',
      );

      expect(AdKit.instance.config.version, 3);
      expect(AdKit.instance.config.resolvePlacement('reward_main'), isNotNull);
      expect(AdKit.instance.config.resolvePlacement('old_placement'), isNull);
    },
  );

  test(
    'AdLogBuffer enforces ring capacity, minLevel, isolation, and exportText',
    () {
      var forwarded = 0;
      final buffer = AdLogBuffer(
        maxEntries: 2,
        minLevel: AdLogLevel.info,
        onRecord: (_) {
          forwarded += 1;
          throw StateError('host sink error');
        },
      );
      final t0 = DateTime.utc(2026, 1, 1, 0, 0, 0);
      buffer(
        AdLogRecord(level: AdLogLevel.debug, message: 'skip', timestamp: t0),
      );
      buffer(
        AdLogRecord(level: AdLogLevel.info, message: 'first', timestamp: t0),
      );
      buffer(
        AdLogRecord(
          level: AdLogLevel.warning,
          message: 'second',
          timestamp: t0,
        ),
      );
      buffer(
        AdLogRecord(level: AdLogLevel.error, message: 'third', timestamp: t0),
      );

      expect(forwarded, 3);
      expect(buffer.records.map((r) => r.message), ['second', 'third']);
      final exported = buffer.exportText();
      expect(exported, contains('2026-01-01T00:00:00.000Z [WARNING] second'));
      expect(exported, contains('2026-01-01T00:00:00.000Z [ERROR] third'));

      buffer.clear();
      expect(buffer.records, isEmpty);
      expect(buffer.exportText(), isEmpty);
    },
  );

  test(
    'emits end-to-end debug logs without leaking SSV userId, customData, or transId',
    () async {
      final buffer = AdLogBuffer();
      final adapter = FakeRewardedAdapter(
        defaultBehavior: const FakeAdBehavior(
          ecpm: 3200,
          networkTransId: 'secret_tx_999',
        ),
      );
      final cfg = AdKitConfig.fromJson({
        'version': 1,
        'enabled': true,
        'placements': {
          'reward_main': {
            'routes': [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'sources': [
                      {'network': 'fake', 'unit_id': 'u_1'},
                    ],
                  },
                ],
              },
            ],
          },
        },
      });

      await AdKit.initialize(
        adapters: [adapter],
        defaultConfig: cfg,
        platformOverride: 'ios',
        logger: buffer.call,
      );
      await AdKit.instance.warmUp();
      final session = AdKit.instance.showRewarded(
        placement: 'reward_main',
        verification: const ServerSideVerification(
          userId: 'secret_user_123',
          customData: 'secret_ticket_456',
        ),
      );
      final outcome = await session.outcome;
      expect(outcome, isA<RewardEarned>());

      final text = buffer.exportText();
      expect(text, contains('init done:'));
      expect(text, contains('warmUp start:'));
      expect(text, contains('showRewarded start:'));
      expect(text, contains('load ok fake:u_1'));
      expect(text, contains('adShown fake:u_1'));
      expect(text, contains('adRewarded fake:u_1 (hasTransId=true)'));
      expect(text, contains('outcome=RewardEarned'));
      // Hard privacy redaction assertions:
      expect(text, isNot(contains('secret_user_123')));
      expect(text, isNot(contains('secret_ticket_456')));
      expect(text, isNot(contains('secret_tx_999')));
    },
  );
}
