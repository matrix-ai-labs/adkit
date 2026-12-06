import 'package:adkit/adkit.dart';
import 'package:adkit_ks/adkit_ks.dart';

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
                  {'network': 'ks', 'unit_id': 'YOUR_KS_UNIT_ID'},
                ],
              },
            ],
          },
        ],
      },
    },
  });

  await AdKit.initialize(
    adapters: [KsAdapter(appId: 'YOUR_KS_APP_ID')],
    defaultConfig: config,
  );

  final session = AdKit.instance.showRewarded(placement: 'reward_main');
  await session.outcome;
}
