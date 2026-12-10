import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zt300ab_meter/main.dart';

void main() {
  testWidgets('shows disconnected meter', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MeterApp());
    expect(find.textContaining('ZT-300AB Meter'), findsOneWidget);
    expect(find.text('Brak połączenia'), findsOneWidget);
  });
}
