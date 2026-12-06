import 'package:adkit/adkit.dart';
import 'package:test/test.dart';

void main() {
  group('AdKitConfig', () {
    test('parses valid config with routes, floor_ecpm cents, and alias_of', () {
      final config = AdKitConfig.fromJson({
        'version': 3,
        'enabled': true,
        'circuit_breaker': {'failure_threshold': 4, 'cooldown_seconds': 60},
        'placements': {
          'reward_main': {
            'total_timeout_ms': 30000,
            'show_timeout_ms': 5000,
            'routes': [
              {
                'when': {
                  'platform': ['ios'],
                },
                'tiers': [
                  {
                    'parallel': false,
                    'load_timeout_ms': 3000,
                    'sources': [
                      {
                        'network': 'csj',
                        'unit_id': 'unit_high',
                        'floor_ecpm': 26000,
                      },
                    ],
                  },
                  {
                    'parallel': false,
                    'load_timeout_ms': 4500,
                    'sources': [
                      {
                        'network': 'gdt',
                        'unit_id': 'unit_fallback',
                        'floor_ecpm': 0,
                      },
                    ],
                  },
                ],
              },
            ],
          },
          'reward_secondary': {'alias_of': 'reward_main'},
        },
      });

      expect(config.version, 3);
      expect(config.enabled, isTrue);
      expect(config.circuitBreaker.failureThreshold, 4);
      expect(config.circuitBreaker.cooldown, const Duration(seconds: 60));

      final main = config.resolvePlacement('reward_main');
      final secondary = config.resolvePlacement('reward_secondary');
      expect(main, isNotNull);
      expect(secondary, same(main));
      expect(main!.totalTimeout, const Duration(milliseconds: 30000));
      expect(main.showTimeout, const Duration(milliseconds: 5000));

      final route = main.matchRoute(platform: 'ios');
      expect(route, isNotNull);
      expect(route!.tiers[0].sources.single.floorEcpm, 26000);
      expect(route.tiers[1].sources.single.floorEcpm, 0);
      expect(main.matchRoute(platform: 'android'), isNull);
    });

    test('rejects circular or missing alias_of targets', () {
      expect(
        () => AdKitConfig.fromJson({
          'placements': {
            'a': {'alias_of': 'b'},
            'b': {'alias_of': 'a'},
          },
        }),
        throwsFormatException,
      );

      expect(
        () => AdKitConfig.fromJson({
          'placements': {
            'a': {'alias_of': 'missing'},
          },
        }),
        throwsFormatException,
      );
    });

    test('rejects invalid source fields', () {
      expect(
        () => AdKitConfig.fromJson({
          'placements': {
            'p': {
              'routes': [
                {
                  'tiers': [
                    {
                      'sources': [
                        {'network': '', 'unit_id': 'u1'},
                      ],
                    },
                  ],
                },
              ],
            },
          },
        }),
        throwsFormatException,
      );
    });
    test(
      'accepts untyped nested Map<Object?, Object?> and sanitizes NaN floor_ecpm',
      () {
        final rawNested = <String, Object?>{
          'version': 2,
          'circuit_breaker': <Object?, Object?>{
            'failure_threshold': 3,
            'cooldown_seconds': 120,
          },
          'placements': <Object?, Object?>{
            'reward_main': <Object?, Object?>{
              'routes': <Object?>[
                <Object?, Object?>{
                  'when': <Object?, Object?>{
                    'platform': <Object?>['ios'],
                  },
                  'tiers': <Object?>[
                    <Object?, Object?>{
                      'sources': <Object?>[
                        <Object?, Object?>{
                          'network': 'gdt',
                          'unit_id': 'u1',
                          'floor_ecpm': double.nan,
                        },
                      ],
                    },
                  ],
                },
              ],
            },
          },
        };

        final cfg = AdKitConfig.fromJson(rawNested);
        expect(cfg.version, 2);
        expect(cfg.circuitBreaker.failureThreshold, 3);
        final source =
            cfg
                .resolvePlacement('reward_main')!
                .matchRoute(platform: 'ios')!
                .tiers
                .single
                .sources
                .single;
        expect(source.floorEcpm, isNull);
      },
    );
  });

  group('RouteMatcher', () {
    test('supports wildcard and case-insensitive matching', () {
      const matcher = RouteMatcher(platforms: ['iOS']);
      expect(matcher.matches(platform: 'ios'), isTrue);
      expect(matcher.matches(platform: 'android'), isFalse);

      const allPlatforms = RouteMatcher(platforms: ['*']);
      expect(allPlatforms.matches(platform: 'ios'), isTrue);
      expect(allPlatforms.matches(platform: 'android'), isTrue);
    });
  });
}
