import 'package:adkit/adkit.dart';
import 'package:adkit_csj/adkit_csj.dart';

Future<void> main() async {
  final config = AdKitConfig.fromJson({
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
                  {'network': 'csj', 'unit_id': 'YOUR_CSJ_UNIT_ID'},
                ],
              },
            ],
          },
        ],
      },
    },
  });

  await AdKit.initialize(
    adapters: [CsjAdapter(appId: 'YOUR_CSJ_APP_ID')],
    defaultConfig: config,
  );

  final session = AdKit.instance.showRewarded(placement: 'reward_main');
  await session.outcome;
}
