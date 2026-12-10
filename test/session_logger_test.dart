import 'package:flutter_test/flutter_test.dart';
import 'package:zt300ab_meter/services/session_logger.dart';
void main() {
  test('CSV preserves separators, quotes and flags', () {
    final csv = SessionLogger.csv([
      {'type':'session','name':'x'},
      {'type':'sample','timestamp_iso':'2026-01-01T00:00:00Z','elapsed_s':1.25,'value':-12.5,'unit':'V','mode':'DC','flags':['hold','rel']},
    ], ';');
    expect(csv, contains('timestamp_iso;elapsed_s;value;unit;mode;flags'));
    expect(csv, contains('"1.25";"-12.5";"V";"DC";"hold|rel"'));
    expect(() => SessionLogger.csv([], '|'), throwsArgumentError);
  });
}
