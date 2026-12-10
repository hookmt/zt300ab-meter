class NormalizedQuantity {
  const NormalizedQuantity(this.unit, this.factor);
  final String unit;
  final double factor;
}
NormalizedQuantity normalizeUnit(String unit) {
  final match = RegExp(r'^(n|µ|m|k|M)(V|A|Ω|F|Hz)$').firstMatch(unit);
  const factors = {'n':1e-9, 'µ':1e-6, 'm':1e-3, 'k':1e3, 'M':1e6};
  return match == null ? NormalizedQuantity(unit, 1) : NormalizedQuantity(match.group(2)!, factors[match.group(1)]!);
}
