import 'package:flutter_test/flutter_test.dart';
import 'package:zt300ab_meter/protocol/quantity.dart';
void main() {
  test('unit prefixes preserve physical quantity across ranges', () {
    expect(normalizeUnit('mV').unit, 'V');
    expect(1000 * normalizeUnit('mV').factor, 1);
    expect(normalizeUnit('MΩ').factor, 1000000);
    expect(normalizeUnit('µA').factor, 0.000001);
    expect(normalizeUnit('°C').unit, '°C');
    expect(normalizeUnit('°C').factor, 1);
  });
}
