import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wassalni_v2_app/main.dart';

void main() {
  testWidgets('no session -> splash gate lands on role selection',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const WassalniApp());
    await tester.pump(const Duration(milliseconds: 1800));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('راكب'), findsOneWidget);
    expect(find.text('سائق'), findsOneWidget);
  });
}
