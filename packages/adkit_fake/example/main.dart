import 'package:adkit/adkit.dart';
import 'package:adkit_fake/adkit_fake.dart';

Future<void> main() async {
  final adapter = FakeRewardedAdapter(
    defaultBehavior: const FakeAdBehavior(
      loadDelay: Duration(milliseconds: 100),
      ecpm: 3000, // Unified currency cents (e.g. 3000 = 30.00 CNY)
      networkTransId: 'demo_tx_001',
    ),
  );

  final config = AdKitConfig.fromJson({
    'version': 1,
    'enabled': true,
    'placements': {
      'reward_main': {
        'routes': [
          {
            'when': {
              'platform': ['*'],
            },
            'tiers': [
              {
                'sources': [
                  {'network': 'fake', 'unit_id': 'fake_unit'},
                ],
              },
            ],
          },
        ],
      },
    },
  });

  await AdKit.initialize(adapters: [adapter], defaultConfig: config);
  final outcome =
      await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
  assert(outcome is RewardEarned);
  await AdKit.reset();
}
