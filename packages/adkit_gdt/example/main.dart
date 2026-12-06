import 'package:adkit/adkit.dart';
import 'package:adkit_gdt/adkit_gdt.dart';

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
                  {'network': 'gdt', 'unit_id': 'YOUR_GDT_UNIT_ID'},
                ],
              },
            ],
          },
        ],
      },
    },
  });

  await AdKit.initialize(
    adapters: [GdtAdapter(appId: 'YOUR_GDT_APP_ID')],
    defaultConfig: config,
  );

  final session = AdKit.instance.showRewarded(placement: 'reward_main');
  await session.outcome;
}
