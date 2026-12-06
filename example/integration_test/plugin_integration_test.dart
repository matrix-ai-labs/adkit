import 'package:adkit/adkit.dart';
import 'package:adkit_fake/adkit_fake.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('AdKit smoke test with fake adapter', (tester) async {
    await AdKit.reset();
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
                    {'network': 'fake', 'unit_id': 'u_smoke'},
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
      defaultConfig: cfg,
      platformOverride: 'ios',
    );
    final outcome =
        await AdKit.instance.showRewarded(placement: 'reward_main').outcome;
    expect(outcome, isA<RewardEarned>());
  });
}
