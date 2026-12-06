import 'package:adkit/adkit.dart';
import 'package:adkit_fake/adkit_fake.dart';

Future<void> main() async {
  final config = AdKitConfig.fromJson({
    'version': 1,
    'enabled': true,
    'placements': {
      'reward_main': {
        'total_timeout_ms': 30000,
        'show_timeout_ms': 5000,
        'routes': [
          {
            'when': {
              'platform': ['*'],
            },
            'tiers': [
              {
                'parallel': false,
                'load_timeout_ms': 3000,
                'sources': [
                  {'network': 'fake', 'unit_id': 'demo_unit'},
                ],
              },
            ],
          },
        ],
      },
    },
  });

  await AdKit.initialize(
    adapters: [FakeRewardedAdapter()],
    defaultConfig: config,
  );

  await AdKit.instance.warmUp();
  final session = AdKit.instance.showRewarded(placement: 'reward_main');
  final outcome = await session.outcome;
  // Handle RewardEarned, AdDismissed, AdUnavailable, or AdFailed.
  assert(outcome is RewardEarned || outcome is AdDismissed);
  await AdKit.reset();
}
