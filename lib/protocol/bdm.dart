// BDM decoding based on libreble/multimeter, MIT, Copyright (c) 2026 ble-multimeter.
class BdmReading {
  const BdmReading(this.text, this.value, this.unit, this.acdc, this.flags);
  final String text, unit, acdc;
  final double? value;
  final Map<String, bool> flags;
  bool get overload => text.contains('L');
}

class BdmDecoder {
  static const _key = [0x41,0x21,0x73,0x55,0xa2,0xc1,0x32,0x71,0x66,0xaa,0x3b];
  static const _segments = {
    '0000000':' ', '1111110':'A', '0010011':'U', '0110101':'T',
    '0010111':'O', '1110101':'E', '1110100':'F', '0110001':'L',
    '0000100':'-', '1111011':'0', '0001010':'1', '1011101':'2',
    '1001111':'3', '0101110':'4', '1100111':'5', '1110111':'6',
    '1001010':'7', '1111111':'8', '1101111':'9',
  };
  BdmReading? decode(List<int> raw) {
    if (raw.length < 3 || raw.any((v) => v < 0 || v > 255) || raw[0] != 0x1b || raw[1] != 0x84) return null;
    final type = raw[2] ^ _key[2];
    if ((type == 3 && raw.length != 11) || (type == 2 && raw.length != 10) || (type != 2 && type != 3)) return null;
    final bits = List.generate(raw.length, (i) => (raw[i] ^ _key[i]).toRadixString(2).padLeft(8, '0')).join();
    bool on(int i) => bits[i] == '1';
    final text = List.generate(4, (n) {
      final a = (n + 3) * 8;
      final b = (n + 4) * 8 + 4;
      final prefix = on(a + 3) ? (n == 0 ? '-' : '.') : '';
      return prefix + (_segments[bits.substring(a, a + 3) + bits.substring(b, b + 4)] ?? '?');
    }).join().trim();
    String unit = '';
    if (type == 3) {
      const units = {57:'°C',58:'°F',74:'m',75:'V',64:'n',65:'m',66:'µ',67:'F',69:'%',76:'M',77:'k',78:'Ω',79:'Hz',85:'µ',84:'m',72:'A'};
      for (final entry in units.entries) { if (on(entry.key)) unit += entry.value; }
    } else {
      unit = (on(71) ? 'n' : on(64) ? 'µ' : on(76) ? 'M' : on(77) ? 'm' : on(78) ? 'k' : '') +
          (on(70) ? 'V' : on(65) ? 'A' : on(67) ? 'F' : on(79) ? 'Ω' : on(74) ? 'Hz' : on(73) ? '°F' : on(72) ? '°C' : '');
    }
    final acdc = on(68) ? 'AC' : on(type == 3 ? 73 : 69) ? 'DC' : '';
    final flags = <String,bool>{
      'diode': on(type == 3 ? 56 : 66), 'continuity': on(28),
      'hold': on(type == 3 ? 59 : 30), 'rel': on(type == 3 ? 30 : 29),
      'lowBattery': on(31),
      if (type == 3) ...{'min': on(70), 'max': on(71), 'auto': on(87)},
    };
    return BdmReading(text, text.contains('L') ? null : double.tryParse(text), unit, acdc, flags);
  }
}
