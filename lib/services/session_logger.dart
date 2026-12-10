import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../protocol/bdm.dart';

class SessionLogger {
  File? _file;
  Future<void> _pending = Future.value();
  DateTime? started;
  int sampleCount = 0;
  bool get isRecording => _file != null;
  Future<void> start(String name, String note) async {
    if (isRecording) throw StateError('A session is already recording');
    _pending = Future.value();
    final now = DateTime.now();
    final dir = Directory(
      '${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}ZT300AB${Platform.pathSeparator}sessions',
    );
    await dir.create(recursive: true);
    final file = File(
      '${dir.path}${Platform.pathSeparator}${now.toUtc().microsecondsSinceEpoch}.jsonl',
    );
    await file.writeAsString(
      '${jsonEncode({'type': 'session', 'name': name, 'note': note, 'started': now.toUtc().toIso8601String()})}\n',
      flush: true,
    );
    _file = file;
    started = now;
    sampleCount = 0;
  }

  Future<void> append(BdmReading reading, DateTime time) async {
    final file = _file;
    final start = started;
    if (file == null || start == null) return;
    final row = {
      'type': 'sample',
      'timestamp_iso': time.toUtc().toIso8601String(),
      'elapsed_s': time.difference(start).inMicroseconds / 1000000,
      'value': reading.value,
      'unit': reading.unit,
      'mode': reading.acdc,
      'flags': [
        ...reading.flags.entries.where((e) => e.value).map((e) => e.key),
        if (reading.overload) 'overload',
      ],
      'display': reading.text,
    };
    _pending = _pending.then((_) async {
      await file.writeAsString(
        '${jsonEncode(row)}\n',
        mode: FileMode.append,
        flush: true,
      );
      sampleCount++;
    });
    await _pending;
  }

  Future<void> stop() async {
    _file = null;
    started = null;
    await _pending;
  }

  Future<List<File>> sessions() async {
    final directory = Directory(
      '${(await getApplicationDocumentsDirectory()).path}${Platform.pathSeparator}ZT300AB${Platform.pathSeparator}sessions',
    );
    if (!await directory.exists()) return [];
    final files = await directory
        .list()
        .where((e) => e is File && e.path.endsWith('.jsonl'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    return files;
  }

  Future<Map<String, dynamic>> metadata(File file) async {
    final first = await file
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .first;
    return Map<String, dynamic>.from(jsonDecode(first) as Map);
  }

  Future<List<Map<String, dynamic>>> read(File file) async {
    final lines = await file.readAsLines();
    return lines
        .where((line) => line.trim().isNotEmpty)
        .map((line) => Map<String, dynamic>.from(jsonDecode(line) as Map))
        .toList();
  }

  static String csv(Iterable<Map<String, dynamic>> rows, String separator) {
    if (separator != ',' && separator != ';')
      throw ArgumentError('Invalid separator');
    String quote(Object? v) {
      final s = v?.toString() ?? '';
      return '"${s.replaceAll('"', '""')}"';
    }

    const headers = [
      'timestamp_iso',
      'elapsed_s',
      'value',
      'unit',
      'mode',
      'flags',
    ];
    return [
      headers.join(separator),
      ...rows
          .where((r) => r['type'] == 'sample')
          .map(
            (r) => headers
                .map(
                  (h) => quote(h == 'flags' ? (r[h] as List).join('|') : r[h]),
                )
                .map((v) => v)
                .join(separator),
          ),
    ].join('\r\n');
  }
}
