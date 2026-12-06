import 'package:adkit_example/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders AdKit Rewarded Demo', (tester) async {
    await tester.pumpWidget(const AdKitExampleApp());
    expect(find.text('AdKit Rewarded Demo'), findsOneWidget);
    expect(find.text('Show Rewarded'), findsOneWidget);
  });
}
