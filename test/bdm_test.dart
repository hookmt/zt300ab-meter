import '../lib/protocol/bdm.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
 test('BDM documented and synthetic frames', () {
  final decoder = BdmDecoder();
  const key = [0x41,0x21,0x73,0x55,0xa2,0xc1,0x32,0x71,0x66,0xaa,0x3b];
  List<int> frame(List<int> decoded) => List.generate(11, (i) => decoded[i] ^ key[i]);
  void check(bool ok, String name) { if (!ok) throw StateError(name); }
  final temp = decoder.decode([0x1b,0x84,0x70,0xb1,0x49,0x6a,0x9f,0x3c,0x66,0xaa,0x3b]);
  check(temp?.value == 22 && temp?.unit == '°C', 'documented 22 °C frame');
  // Decoded bytes in the original author's ZT-300AB table: DC volts, 00.00.
  final dc = decoder.decode(frame([90,165,3,228,235,251,235,11,0,80,0]));
  check(dc?.value == 0 && dc?.unit == 'V' && dc?.acdc == 'DC', 'documented DC frame');
  final amp = decoder.decode(frame([90,165,3,228,251,235,235,11,0,192,1]));
  check(amp?.value == 0 && amp?.unit == 'A' && amp?.acdc == 'DC', 'documented current frame');
  List<int> withBits(List<int> input, Map<int,bool> changes) {
    final output = List<int>.of(input);
    for (final change in changes.entries) {
      final mask = 1 << (7 - (change.key % 8));
      if (change.value) { output[change.key ~/ 8] |= mask; }
      else { output[change.key ~/ 8] &= ~mask; }
    }
    return output;
  }
  final base = [90,165,3,228,235,251,235,11,0,80,0];
  final ac = decoder.decode(frame(withBits(base, {68:true,73:false})));
  check(ac?.acdc == 'AC' && ac?.unit == 'V', 'AC flags');
  final resistance = decoder.decode(frame(withBits(base, {75:false,73:false,78:true})));
  check(resistance?.unit == 'Ω', 'resistance flag');
  final continuity = decoder.decode(frame(withBits(base, {75:false,73:false,78:true,28:true})));
  check(continuity?.flags['continuity'] == true, 'continuity flag');
  final negative = decoder.decode(frame(withBits(base, {27:true})));
  check(negative?.text.startsWith('-') == true, 'negative sign');
  var ol = List<int>.of(base);
  for (var n = 0; n < 4; n++) {
    final glyph = n == 0 ? '0010111' : n == 1 ? '0110001' : '0000000';
    final changes = <int,bool>{(n+3)*8+3:false};
    for (var bit = 0; bit < 3; bit++) { changes[(n+3)*8+bit] = glyph[bit] == '1'; }
    for (var bit = 0; bit < 4; bit++) { changes[(n+4)*8+4+bit] = glyph[bit+3] == '1'; }
    ol = withBits(ol, changes);
  }
  final overload = decoder.decode(frame(ol));
  check(overload?.overload == true && overload?.value == null, 'OL overload');
  check(decoder.decode([0,1,2]) == null, 'invalid header');
  check(decoder.decode([0x1b,0x84,0x70]) == null, 'truncated frame');
  check(decoder.decode([0x1b,0x84,0x72,0,0,0,0,0,0,0]) == null, 'unknown type');
 });
}
