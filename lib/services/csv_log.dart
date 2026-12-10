// Parses CSV files exported by the app and prepares one homogeneous series.
import '../protocol/quantity.dart';

import 'package:fl_chart/fl_chart.dart';

class ImportedCsvLog {
  const ImportedCsvLog({
    required this.points,
    required this.unit,
    required this.sampleCount,
    required this.durationSeconds,
  });

  final List<FlSpot> points;
  final String unit;
  final int sampleCount;
  final double durationSeconds;
}

class CsvLogParser {
  static ImportedCsvLog parse(String source) {
    final text = source.startsWith('\uFEFF') ? source.substring(1) : source;
    final firstLine = text.split(RegExp(r'\r?\n')).first;
    final delimiter = firstLine.split(';').length > firstLine.split(',').length
        ? ';'
        : ',';
    final rows = _records(text, delimiter);
    if (rows.isEmpty) throw const FormatException('CSV is empty');

    final headers = rows.first.map((value) => value.trim()).toList();
    const required = [
      'timestamp_iso',
      'elapsed_s',
      'value',
      'unit',
      'mode',
      'flags',
    ];
    final indexes = <String, int>{};
    for (final header in required) {
      final index = headers.indexOf(header);
      if (index < 0) throw FormatException('Missing CSV column: ' + header);
      indexes[header] = index;
    }

    final points = <FlSpot>[];
    String? seriesKey;
    String? displayUnit;
    double previousElapsed = -1;
    for (final row in rows.skip(1)) {
      if (row.isEmpty || row.every((cell) => cell.trim().isEmpty)) continue;
      if (row.length < headers.length)
        throw const FormatException('Malformed CSV row');
      final rawValue = row[indexes['value']!].trim();
      if (rawValue.isEmpty) continue;
      final elapsed = double.tryParse(row[indexes['elapsed_s']!].trim());
      final value = double.tryParse(rawValue);
      if (elapsed == null ||
          !elapsed.isFinite ||
          elapsed < 0 ||
          value == null ||
          !value.isFinite) {
        throw const FormatException('CSV contains an invalid measurement');
      }
      if (elapsed < previousElapsed)
        throw const FormatException('CSV rows are not in time order');
      previousElapsed = elapsed;

      final rawUnit = row[indexes['unit']!].trim();
      final normalized = rawUnit.isEmpty
          ? const NormalizedQuantity('', 1)
          : normalizeUnit(rawUnit);
      final mode = row[indexes['mode']!].trim();
      final flags = row[indexes['flags']!]
          .split('|')
          .map((flag) => flag.trim())
          .toSet();
      final key =
          normalized.unit +
          ':' +
          mode +
          ':' +
          flags.contains('diode').toString() +
          ':' +
          flags.contains('continuity').toString() +
          ':' +
          flags.contains('rel').toString();
      if (seriesKey != null && key != seriesKey) {
        throw const FormatException(
          'CSV contains more than one measurement mode',
        );
      }
      seriesKey = key;
      displayUnit = normalized.unit;
      points.add(FlSpot(elapsed, value * normalized.factor));
    }

    if (points.isEmpty || displayUnit == null) {
      throw const FormatException('CSV contains no numeric measurements');
    }
    return ImportedCsvLog(
      points: points,
      unit: displayUnit,
      sampleCount: points.length,
      durationSeconds: points.last.x,
    );
  }

  static List<List<String>> _records(String text, String delimiter) {
    final records = <List<String>>[];
    var row = <String>[];
    var cell = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final char = text[i];
      if (char == '"') {
        if (quoted && i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (!quoted && char == delimiter) {
        row.add(cell.toString());
        cell = StringBuffer();
      } else if (!quoted && (char == '\n' || char == '\r')) {
        if (char == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(cell.toString());
        cell = StringBuffer();
        records.add(row);
        row = <String>[];
      } else {
        cell.write(char);
      }
    }
    if (quoted) throw const FormatException('CSV has an unclosed quoted field');
    if (cell.length > 0 || row.isNotEmpty) {
      row.add(cell.toString());
      records.add(row);
    }
    return records;
  }
}
