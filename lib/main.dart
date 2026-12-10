import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'protocol/quantity.dart';
import 'services/csv_log.dart';
import 'services/meter_service.dart';
import 'services/session_logger.dart';

void main() => runApp(const MeterApp());

class MeterApp extends StatefulWidget {
  const MeterApp({super.key});

  @override
  State<MeterApp> createState() => _MeterAppState();
}

class _MeterAppState extends State<MeterApp> {
  final meter = MeterService();
  bool polish = true;
  bool dark = true;

  double? min, max, sum;
  int count = 0;
  Timer? freshnessTimer;
  DateTime? lastSample;
  DateTime? statsStarted;
  String quantity = '';
  String statsUnit = '';

  final List<FlSpot> points = [];
  static const List<int> chartWindowOptions = [30, 60, 300, 900, 0];
  static const int maxChartPoints = 30000;
  int chartWindowSeconds = 60;
  bool chartPaused = false;
  double? pausedEndX;

  double? zoomStartX;
  double? zoomEndX;

  List<FlSpot>? importedPoints;
  String? importedCsvName;
  String? importedUnit;
  int importedSampleCount = 0;

  double? threshold;
  bool alarmActive = false;
  bool sessionActionBusy = false;

  final chartKey = GlobalKey();
  final thresholdController = TextEditingController();
  static const recordingChannel = MethodChannel(
    'org.hookmt.zt300ab_meter/recording',
  );

  String tr(String pl, String en) => polish ? pl : en;

  bool get fresh =>
      meter.reading != null &&
      meter.lastFrame != null &&
      DateTime.now().difference(meter.lastFrame!).inSeconds < 5;

  @override
  void initState() {
    super.initState();
    _loadChartWindow();
    meter.addListener(onUpdate);
    meter.initialize();
    freshnessTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _loadChartWindow() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt('chart_window_seconds');
      if (saved != null && chartWindowOptions.contains(saved) && mounted) {
        setState(() => chartWindowSeconds = saved);
      }
    } catch (_) {}
  }

  Future<void> _setChartWindow(int seconds) async {
    setState(() {
      chartWindowSeconds = seconds;
      zoomStartX = null;
      zoomEndX = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('chart_window_seconds', seconds);
    } catch (_) {}
  }

  bool get isZoomed => zoomStartX != null && zoomEndX != null;

  void _resetZoom() {
    setState(() {
      zoomStartX = null;
      zoomEndX = null;
    });
  }

  (double, double) _baseRange(List<FlSpot> source) {
    if (source.isEmpty) {
      final span = chartWindowSeconds == 0 ? 30.0 : chartWindowSeconds.toDouble();
      return (0.0, span);
    }
    if (importedPoints != null) {
      final first = source.first.x;
      final last = source.last.x;
      return (first, last > first ? last : first + 1.0);
    }
    final latest = chartPaused && pausedEndX != null ? pausedEndX! : source.last.x;
    if (chartWindowSeconds == 0) {
      final first = source.first.x;
      return (first, latest > first ? latest : first + 1.0);
    }
    final span = chartWindowSeconds.toDouble();
    final minX = math.max(0.0, latest - span);
    final maxX = math.max(span, latest);
    return (minX, maxX);
  }

  (double, double) _effectiveRange(List<FlSpot> source) {
    final (baseMin, baseMax) = _baseRange(source);
    if (!isZoomed) return (baseMin, baseMax);
    final s = zoomStartX!.clamp(baseMin, baseMax);
    final e = zoomEndX!.clamp(baseMin, baseMax);
    if (e - s < 0.2) return (baseMin, baseMax);
    return (s, e);
  }

  List<FlSpot> _visiblePointsForRange(
    List<FlSpot> source,
    double minX,
    double maxX,
  ) {
    if (source.isEmpty) return const [];
    return source.where((p) => p.x >= minX && p.x <= maxX).toList();
  }

  String _formatElapsed(double seconds) {
    final total = seconds.round().clamp(0, 86400 * 30);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  String _formatAxisValue(double v, double ySpan) {
    final abs = v.abs();
    if (abs >= 1e6) return '${(v / 1e6).toStringAsFixed(2)}M';
    if (abs >= 1e3) return '${(v / 1e3).toStringAsFixed(1)}k';
    if (abs > 0 && abs < 0.01) return v.toStringAsExponential(1);
    if (ySpan > 0 && ySpan < 0.02) return v.toStringAsFixed(4);
    if (ySpan > 0 && ySpan < 0.2) return v.toStringAsFixed(3);
    return v.toStringAsFixed(abs >= 100 ? 1 : 2);
  }

  String _formatValueWithUnit(double v, String baseUnit) {
    final abs = v.abs();
    if (baseUnit == '°C' || baseUnit == '°F') {
      return '${v.toStringAsFixed(1)} $baseUnit';
    }
    if (baseUnit.isEmpty) return v.toStringAsPrecision(4);
    if (abs >= 1e6) return '${(v / 1e6).toStringAsFixed(3)} M$baseUnit';
    if (abs >= 1e3) return '${(v / 1e3).toStringAsFixed(2)} k$baseUnit';
    if (abs > 0 && abs < 1e-6) return '${(v * 1e9).toStringAsFixed(1)} n$baseUnit';
    if (abs > 0 && abs < 1e-3) return '${(v * 1e6).toStringAsFixed(1)} µ$baseUnit';
    if (abs > 0 && abs < 1) return '${(v * 1e3).toStringAsFixed(1)} m$baseUnit';
    return '${v.toStringAsPrecision(4)} $baseUnit';
  }

  void _zoomByFactor(double factor, List<FlSpot> source) {
    if (source.length < 2) return;
    final (baseMin, baseMax) = _baseRange(source);
    final totalSpan = baseMax - baseMin;
    if (totalSpan <= 0.5) return;
    final (curMin, curMax) = _effectiveRange(source);
    final center = (curMin + curMax) / 2;
    final newSpan = ((curMax - curMin) * factor).clamp(0.5, totalSpan);
    if (newSpan >= totalSpan * 0.99) {
      _resetZoom();
      return;
    }
    var nextMin = center - newSpan / 2;
    var nextMax = center + newSpan / 2;
    if (nextMin < baseMin) {
      nextMax += baseMin - nextMin;
      nextMin = baseMin;
    }
    if (nextMax > baseMax) {
      nextMin -= nextMax - baseMax;
      nextMax = baseMax;
    }
    setState(() {
      zoomStartX = nextMin.clamp(baseMin, baseMax);
      zoomEndX = nextMax.clamp(baseMin, baseMax);
    });
  }

  void _panByDelta(double dx, double chartWidth, List<FlSpot> source) {
    if (!isZoomed || chartWidth <= 0 || source.isEmpty) return;
    final (baseMin, baseMax) = _baseRange(source);
    final (curMin, curMax) = _effectiveRange(source);
    final span = curMax - curMin;
    final shift = -(dx / chartWidth) * span;
    var nextMin = curMin + shift;
    var nextMax = curMax + shift;
    if (nextMin < baseMin) {
      nextMin = baseMin;
      nextMax = baseMin + span;
    }
    if (nextMax > baseMax) {
      nextMax = baseMax;
      nextMin = baseMax - span;
    }
    setState(() {
      zoomStartX = nextMin;
      zoomEndX = nextMax;
    });
  }

  void onUpdate() {
    final r = meter.reading;
    if (r != null && meter.lastFrame != null && meter.lastFrame != lastSample) {
      lastSample = meter.lastFrame;
      final normalized = normalizeUnit(r.unit);
      final baseUnit = normalized.unit;
      final factor = normalized.factor;
      final key =
          '$baseUnit:${r.acdc}:${r.flags['diode']}:${r.flags['continuity']}:${r.flags['rel']}';

      // Nie czysc wykresu przy chwilowym OL, pustej ramce AUTO ani w trakcie pauzy.
      if (!r.overload && (r.value != null || baseUnit.isNotEmpty)) {
        if (baseUnit.isNotEmpty) statsUnit = baseUnit;
        if (baseUnit.isNotEmpty && key != quantity && !chartPaused) {
          quantity = key;
          min = max = sum = null;
          count = 0;
          statsStarted = meter.lastFrame;
          points.clear();
          zoomStartX = null;
          zoomEndX = null;
          alarmActive = false;
          threshold = null;
          thresholdController.clear();
        }
        if (r.value != null && !chartPaused) {
          final value = r.value! * factor;
          statsStarted ??= meter.lastFrame;
          min = min == null ? value : (value < min! ? value : min);
          max = max == null ? value : (value > max! ? value : max);
          sum = (sum ?? 0) + value;
          count++;
          points.add(
            FlSpot(
              meter.lastFrame!.difference(statsStarted!).inMicroseconds /
                  1000000,
              value,
            ),
          );
          if (points.length > maxChartPoints) points.removeRange(0, 3000);
          final exceeded = threshold != null && value.abs() > threshold!;
          if (exceeded && !alarmActive) {
            SystemSound.play(SystemSoundType.alert);
          }
          alarmActive = exceeded;
        }
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> saveChart(BuildContext ctx) async {
    try {
      final boundary =
          chartKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;
      final image = await boundary.toImage(pixelRatio: 2);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('PNG encoding failed');
      final bytes = data.buffer.asUint8List();
      if (Platform.isAndroid) {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(bytes, mimeType: 'image/png', name: 'chart.png'),
            ],
          ),
        );
      } else {
        final outPath = await FilePicker.saveFile(
          fileName: 'chart.png',
          bytes: bytes,
          mimeType: 'image/png',
        );
        if (outPath != null) {
          await File.fromUri(outPath).writeAsBytes(bytes);
        }
      }
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> exportCurrentCsv(BuildContext ctx) async {
    try {
      final exportPoints = importedPoints ?? points;
      if (exportPoints.isEmpty) {
        if (ctx.mounted) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            SnackBar(
              content: Text(
                tr('Brak danych na wykresie do eksportu', 'No chart data to export'),
              ),
            ),
          );
        }
        return;
      }
      final unit = importedPoints != null ? (importedUnit ?? '') : statsUnit;
      final start = statsStarted ?? DateTime.now();
      final mode = meter.reading?.acdc ?? '';
      final rows = exportPoints.map((spot) {
        final ts = start.add(Duration(microseconds: (spot.x * 1000000).round()));
        return <String, dynamic>{
          'type': 'sample',
          'timestamp_iso': ts.toUtc().toIso8601String(),
          'elapsed_s': spot.x,
          'value': spot.y,
          'unit': unit,
          'mode': mode,
          'flags': const <String>[],
        };
      });
      final bytes = Uint8List.fromList(utf8.encode(SessionLogger.csv(rows, ';')));
      if (Platform.isAndroid) {
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(
                bytes,
                mimeType: 'text/csv',
                name: 'measurements.csv',
              ),
            ],
          ),
        );
      } else {
        final outPath = await FilePicker.saveFile(
          fileName: 'measurements.csv',
          bytes: bytes,
          mimeType: 'text/csv',
        );
        if (outPath != null) {
          await File.fromUri(outPath).writeAsBytes(bytes);
        }
      }
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  Future<void> importCsv(BuildContext ctx) async {
    try {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final imported = CsvLogParser.parse(utf8.decode(bytes));
      if (!mounted) return;
      setState(() {
        importedPoints = imported.points;
        importedCsvName = file.name;
        importedUnit = imported.unit;
        importedSampleCount = imported.sampleCount;
        zoomStartX = null;
        zoomEndX = null;
      });
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(
            content: Text(
              tr('Nie udało się wczytać CSV: ', 'Could not load CSV: ') +
                  e.toString(),
            ),
          ),
        );
      }
    }
  }

  Future<void> history(BuildContext ctx) async {
    final sessionsFuture = meter.logger.sessions();
    if (!ctx.mounted) return;
    await showDialog<void>(
      context: ctx,
      builder: (dialogCtx) => FutureBuilder<List<File>>(
        future: sessionsFuture,
        builder: (dialogCtx, snapshot) {
          final files = snapshot.data ?? <File>[];
          final Widget content;
          if (snapshot.connectionState == ConnectionState.waiting) {
            content = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
                Text(tr('Wczytuję sesje…', 'Loading sessions…')),
              ],
            );
          } else if (snapshot.hasError) {
            content = SelectableText(snapshot.error.toString());
          } else if (files.isEmpty) {
            content = Text(
              tr(
                'Brak zapisanych sesji. Kliknij "Nagrywaj sesję", aby utworzyć log.',
                'No recorded sessions. Click "Record session" to create a log.',
              ),
            );
          } else {
            content = ListView.builder(
              shrinkWrap: true,
              itemCount: files.length,
              itemBuilder: (dialogCtx, index) =>
                  FutureBuilder<Map<String, dynamic>>(
                    future: meter.logger.metadata(files[index]),
                    builder: (dialogCtx, metadataSnapshot) {
                      final meta = metadataSnapshot.data ?? <String, dynamic>{};
                      return ListTile(
                        title: Text(
                          meta['name']?.toString() ??
                              files[index].uri.pathSegments.last,
                        ),
                        subtitle: Text(meta['started']?.toString() ?? ''),
                        trailing: PopupMenuButton<String>(
                          tooltip: tr('Eksportuj log CSV', 'Export CSV log'),
                          onSelected: (separator) async {
                            try {
                              final all = await meter.logger.read(files[index]);
                              final bytes = Uint8List.fromList(
                                utf8.encode(SessionLogger.csv(all, separator)),
                              );
                              if (Platform.isAndroid) {
                                await SharePlus.instance.share(
                                  ShareParams(
                                    files: [
                                      XFile.fromData(
                                        bytes,
                                        mimeType: 'text/csv',
                                        name: 'measurements.csv',
                                      ),
                                    ],
                                  ),
                                );
                              } else {
                                final outPath = await FilePicker.saveFile(
                                  fileName: 'measurements.csv',
                                  bytes: bytes,
                                  mimeType: 'text/csv',
                                );
                                if (outPath != null) {
                                  await File.fromUri(outPath).writeAsBytes(bytes);
                                }
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(content: Text(e.toString())),
                                );
                              }
                            }
                          },
                          itemBuilder: (dialogCtx) => [
                            PopupMenuItem(
                              value: ';',
                              child: Text(tr('CSV (Excel ;)', 'CSV (Excel ;)')),
                            ),
                            PopupMenuItem(
                              value: ',',
                              child: Text(tr('CSV (przecinek ,)', 'CSV (comma ,)')),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
            );
          }
          return AlertDialog(
            title: Text(tr('Historia sesji', 'Session history')),
            content: SizedBox(width: 440, child: content),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: Text(tr('Zamknij', 'Close')),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _toggleSessionRecording(BuildContext ctx) async {
    final wasRecording = meter.logger.isRecording;
    setState(() => sessionActionBusy = true);
    try {
      if (wasRecording) {
        await meter.logger.stop();
        if (Platform.isAndroid) {
          await recordingChannel.invokeMethod<void>('stop');
        }
      } else {
        final name = TextEditingController();
        final note = TextEditingController();
        final details = await showDialog<List<String>>(
          context: ctx,
          builder: (dialogCtx) => AlertDialog(
            title: Text(tr('Nowa sesja nagrywania', 'New recording session')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  decoration: InputDecoration(
                    labelText: tr('Nazwa', 'Name'),
                  ),
                ),
                TextField(
                  controller: note,
                  decoration: InputDecoration(
                    labelText: tr('Notatka', 'Note'),
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: Text(tr('Anuluj', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(
                  dialogCtx,
                  [name.text, note.text],
                ),
                child: Text(tr('Nagrywaj', 'Record')),
              ),
            ],
          ),
        );
        name.dispose();
        note.dispose();
        if (details == null) return;
        await meter.logger.start(
          details[0].isEmpty ? 'Session' : details[0],
          details[1],
        );
        if (Platform.isAndroid) {
          try {
            await Permission.notification.request();
            await recordingChannel.invokeMethod<void>('start');
          } catch (_) {
            await meter.logger.stop();
            rethrow;
          }
        }
      }
      if (ctx.mounted) {
        setState(() {});
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(
            content: Text(
              wasRecording
                  ? tr('Nagrywanie sesji zakończone', 'Session recording stopped')
                  : tr('Nagrywanie sesji rozpoczęte', 'Session recording started'),
            ),
          ),
        );
      }
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(
              '${tr('Nie udało się uruchomić nagrywania', 'Could not record session')}: $e',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => sessionActionBusy = false);
      }
    }
  }

  Widget _buildChartPanel(BuildContext context, {required bool expandHeight}) {
    final source = importedPoints ?? points;
    final activeUnit = importedPoints != null ? (importedUnit ?? '') : statsUnit;
    final (baseMinX, baseMaxX) = _baseRange(source);
    final (minX, maxX) = _effectiveRange(source);
    final visible = _visiblePointsForRange(source, minX, maxX);
    final duration = maxX - minX;
    final interval = duration <= 0
        ? 5.0
        : duration <= 10
            ? 2.0
            : duration <= 40
                ? 5.0
                : duration <= 90
                    ? 10.0
                    : duration <= 400
                        ? 60.0
                        : 180.0;

    double? yMin;
    double? yMax;
    double ySpan = 0;
    if (visible.isNotEmpty) {
      var lo = visible.first.y;
      var hi = visible.first.y;
      for (final p in visible) {
        if (p.y < lo) lo = p.y;
        if (p.y > hi) hi = p.y;
      }
      final span = (hi - lo).abs();
      final pad = span > 0 ? span * 0.14 : (hi.abs() * 0.05).clamp(0.01, 10.0);
      yMin = lo - pad;
      yMax = hi + pad;
      ySpan = yMax - yMin;
    }

    final Widget chartCanvas = RepaintBoundary(
      key: chartKey,
      child: visible.isEmpty
          ? Center(
              child: Text(
                tr('Oczekiwanie na dane', 'Waiting for data'),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            )
          : LayoutBuilder(
              builder: (context, constraints) => Listener(
                onPointerSignal: (event) {
                  if (event is PointerScrollEvent) {
                    _zoomByFactor(
                      event.scrollDelta.dy < 0 ? 0.75 : 1.33,
                      source,
                    );
                  }
                },
                child: GestureDetector(
                  onHorizontalDragUpdate: isZoomed
                      ? (details) => _panByDelta(
                            details.delta.dx,
                            constraints.maxWidth,
                            source,
                          )
                      : null,
                  child: LineChart(
                    LineChartData(
                      minX: minX,
                      maxX: maxX,
                      minY: yMin,
                      maxY: yMax,
                      clipData: const FlClipData.all(),
                      lineTouchData: LineTouchData(
                        touchTooltipData: LineTouchTooltipData(
                          fitInsideHorizontally: true,
                          fitInsideVertically: true,
                          tooltipMargin: 8,
                          getTooltipItems: (spots) => spots
                              .map(
                                (s) => LineTooltipItem(
                                  '${_formatValueWithUnit(s.y, activeUnit)}\n${_formatElapsed(s.x)}',
                                  const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w600,
                                    fontSize: 12,
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                      titlesData: FlTitlesData(
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 58,
                            getTitlesWidget: (value, meta) => Text(
                              _formatAxisValue(value, ySpan),
                              style: const TextStyle(fontSize: 10),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          axisNameWidget: const Text(
                            't',
                            style: TextStyle(fontSize: 11),
                          ),
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 24,
                            interval: interval,
                            getTitlesWidget: (value, meta) => Text(
                              duration >= 90
                                  ? _formatElapsed(value)
                                  : '${value.toStringAsFixed(duration <= 15 ? 1 : 0)}s',
                              style: const TextStyle(fontSize: 10),
                            ),
                          ),
                        ),
                        topTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                        rightTitles: const AxisTitles(
                          sideTitles: SideTitles(showTitles: false),
                        ),
                      ),
                      borderData: FlBorderData(show: true),
                      lineBarsData: [
                        LineChartBarData(
                          spots: visible,
                          dotData: const FlDotData(show: false),
                          isCurved: false,
                          barWidth: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Text(
                  importedPoints != null
                      ? '${tr('Podgląd CSV', 'CSV preview')}: ${importedCsvName ?? ''}'
                      : tr('Wykres na żywo', 'Live chart'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    if (importedPoints != null)
                      FilledButton.tonalIcon(
                        onPressed: () => setState(() {
                          importedPoints = null;
                          importedCsvName = null;
                          importedUnit = null;
                          importedSampleCount = 0;
                          zoomStartX = null;
                          zoomEndX = null;
                        }),
                        icon: const Icon(Icons.sensors, size: 18),
                        label: Text(tr('Wróć do pomiarów', 'Back to live')),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => saveChart(context),
                      icon: const Icon(Icons.image_outlined, size: 18),
                      label: Text(tr('Eksport PNG', 'Export PNG')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => exportCurrentCsv(context),
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: Text(tr('Eksport CSV', 'Export CSV')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => importCsv(context),
                      icon: const Icon(Icons.file_open_outlined, size: 18),
                      label: Text(tr('Import CSV', 'Import CSV')),
                    ),
                    if (importedPoints == null)
                      OutlinedButton.icon(
                        onPressed: () => setState(() {
                          chartPaused = !chartPaused;
                          if (chartPaused) {
                            pausedEndX = points.isNotEmpty ? points.last.x : 0.0;
                          } else {
                            pausedEndX = null;
                          }
                        }),
                        icon: Icon(
                          chartPaused ? Icons.play_arrow : Icons.pause,
                          size: 18,
                        ),
                        label: Text(
                          chartPaused
                              ? tr('Wznów', 'Resume')
                              : tr('Pauza', 'Pause'),
                        ),
                      ),
                  ],
                ),
              ],
            ),
            if (importedPoints != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${importedSampleCount} ${tr('próbek', 'samples')} · ${importedUnit ?? ''}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 10),
            if (expandHeight)
              Expanded(child: chartCanvas)
            else
              SizedBox(height: 280, child: chartCanvas),
            const SizedBox(height: 10),
            if (source.length >= 2 && (baseMaxX - baseMinX) > 0.5)
              Row(
                children: [
                  Text(
                    tr('Zakres', 'Zoom'),
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  Expanded(
                    child: RangeSlider(
                      min: baseMinX,
                      max: baseMaxX,
                      values: RangeValues(
                        minX.clamp(baseMinX, baseMaxX),
                        maxX.clamp(baseMinX, baseMaxX),
                      ),
                      onChanged: (values) {
                        if (values.end - values.start < 0.2) return;
                        setState(() {
                          if (values.start <= baseMinX + 0.01 &&
                              values.end >= baseMaxX - 0.01) {
                            zoomStartX = null;
                            zoomEndX = null;
                          } else {
                            zoomStartX = values.start;
                            zoomEndX = values.end;
                          }
                        });
                      },
                    ),
                  ),
                  if (isZoomed)
                    TextButton.icon(
                      onPressed: _resetZoom,
                      icon: const Icon(Icons.zoom_out_map, size: 16),
                      label: Text(tr('Pełny widok', 'Reset zoom')),
                    ),
                ],
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final sec in chartWindowOptions)
                  ChoiceChip(
                    label: Text(
                      sec == 0
                          ? tr('Całość', 'All')
                          : sec >= 60
                              ? '${sec ~/ 60} min'
                              : '$sec s',
                    ),
                    selected: importedPoints == null && chartWindowSeconds == sec,
                    onSelected: importedPoints == null
                        ? (_) => _setChartWindow(sec)
                        : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControlsColumn(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          meter.connected == null
                              ? tr('Brak połączenia', 'Disconnected')
                              : tr('Połączono', 'Connected'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      if (meter.frequency != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: Text('${meter.frequency!.toStringAsFixed(1)} Hz'),
                        ),
                      if (meter.connected != null)
                        OutlinedButton(
                          onPressed: meter.disconnect,
                          child: Text(tr('Rozłącz', 'Disconnect')),
                        )
                      else
                        FilledButton.icon(
                          onPressed: meter.scanning
                              ? meter.stopScan
                              : meter.startScan,
                          icon: Icon(
                            meter.scanning
                                ? Icons.stop
                                : Icons.bluetooth_searching,
                          ),
                          label: Text(
                            meter.scanning
                                ? tr('Zatrzymaj', 'Stop')
                                : tr('Szukaj miernika', 'Find meter'),
                          ),
                        ),
                    ],
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(tr('Połącz automatycznie', 'Auto-connect')),
                    value: meter.autoConnect,
                    onChanged: meter.setAutoConnect,
                  ),
                  if (meter.error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: SelectableText(
                        meter.error!,
                        style: const TextStyle(color: Colors.red),
                      ),
                    ),
                  ...meter.devices.values.map(
                    (d) => ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(d.name ?? 'BDM'),
                      subtitle: Text(
                        'RSSI (${tr('skan', 'scan')}): ${d.rssi ?? '—'} dBm',
                      ),
                      trailing: FilledButton(
                        onPressed: () => meter.connect(d),
                        child: Text(tr('Połącz', 'Connect')),
                      ),
                    ),
                  ),
                  if (meter.connected != null || meter.logger.isRecording) ...[
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: sessionActionBusy
                          ? null
                          : () => _toggleSessionRecording(context),
                      icon: Icon(
                        sessionActionBusy
                            ? Icons.hourglass_top
                            : meter.logger.isRecording
                                ? Icons.stop_circle_outlined
                                : Icons.fiber_manual_record,
                        color: meter.logger.isRecording ? Colors.red : null,
                      ),
                      label: Text(
                        sessionActionBusy
                            ? tr('Proszę czekać…', 'Please wait…')
                            : meter.logger.isRecording
                                ? tr('Zatrzymaj nagrywanie', 'Stop recording')
                                : tr('Nagrywaj sesję', 'Record session'),
                      ),
                    ),
                  ],
                  if (meter.logger.isRecording && meter.logger.started != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '${tr('Nagrywanie', 'Recording')} · ${_formatDuration(DateTime.now().difference(meter.logger.started!))} · ${meter.logger.sampleCount} ${tr('próbek', 'samples')}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              child: Column(
                children: [
                  FittedBox(
                    child: Text(
                      fresh && meter.reading!.text.isNotEmpty
                          ? meter.reading!.text
                          : '—',
                      style: const TextStyle(
                        fontSize: 72,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (meter.connected != null &&
                      meter.lastFrame != null &&
                      DateTime.now().difference(meter.lastFrame!).inSeconds >= 5)
                    Text(
                      tr('Brak nowych danych', 'No recent data'),
                      style: const TextStyle(color: Colors.orange),
                    ),
                  Text(
                    fresh
                        ? (meter.reading?.unit == '°C' ||
                                meter.reading?.unit == '°F'
                            ? '${tr('Temperatura', 'Temperature')} (${meter.reading!.unit})'
                            : '${meter.reading?.unit ?? ''}  ${meter.reading?.acdc ?? ''}')
                        : '',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: (fresh
                            ? meter.reading!.flags.entries
                            : <MapEntry<String, bool>>[])
                        .where((e) => e.value)
                        .map((e) => Chip(label: Text(e.key.toUpperCase())))
                        .toList(),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr('Statystyki sesji', 'Session statistics'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 14,
                    runSpacing: 8,
                    children: [
                      Text(
                        'MIN: ${min == null ? '—' : _formatValueWithUnit(min!, statsUnit)}',
                      ),
                      Text(
                        'MAX: ${max == null ? '—' : _formatValueWithUnit(max!, statsUnit)}',
                      ),
                      Text(
                        'AVG: ${count == 0 ? '—' : _formatValueWithUnit(sum! / count, statsUnit)}',
                      ),
                      Text('${tr('Próbki', 'Samples')}: $count'),
                      Text(
                        '${tr('Czas', 'Duration')}: ${statsStarted == null || lastSample == null ? '—' : lastSample!.difference(statsStarted!).toString().split('.').first}',
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: thresholdController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      isDense: true,
                      labelText:
                          '${tr('Próg alarmu (wartość bezwzględna)', 'Alarm threshold (absolute value)')} ($statsUnit)',
                      errorText: alarmActive && fresh
                          ? tr('Przekroczono próg', 'Threshold exceeded')
                          : null,
                    ),
                    onChanged: (v) => setState(() {
                      threshold = double.tryParse(v.replaceAll(',', '.'));
                      alarmActive = false;
                    }),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    onPressed: () => setState(() {
                      min = max = sum = null;
                      count = 0;
                      statsStarted = null;
                      points.clear();
                      zoomStartX = null;
                      zoomEndX = null;
                    }),
                    child: Text(tr('Reset statystyk', 'Reset statistics')),
                  ),
                ],
              ),
            ),
          ),
        ],
      );

  @override
  void dispose() {
    freshnessTimer?.cancel();
    thresholdController.dispose();
    meter.removeListener(onUpdate);
    meter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorSchemeSeed: Colors.teal,
          brightness: dark ? Brightness.dark : Brightness.light,
          useMaterial3: true,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            appBar: AppBar(
              title: const Text('ZT-300AB Meter v0.2.0'),
              actions: [
                TextButton(
                  onPressed: () => setState(() => polish = !polish),
                  child: Text(polish ? 'PL / EN' : 'EN / PL'),
                ),
                IconButton(
                  onPressed: () => history(context),
                  tooltip: tr(
                    'Historia nagrań i eksport CSV',
                    'Recording history and CSV export',
                  ),
                  icon: const Icon(Icons.history),
                ),
                IconButton(
                  onPressed: () => setState(() => dark = !dark),
                  icon: Icon(dark ? Icons.light_mode : Icons.dark_mode),
                ),
              ],
            ),
            body: LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 920) {
                  return Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 360,
                          child: SingleChildScrollView(
                            child: _buildControlsColumn(context),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: _buildChartPanel(context, expandHeight: true),
                        ),
                      ],
                    ),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.all(14),
                  children: [
                    _buildControlsColumn(context),
                    const SizedBox(height: 10),
                    _buildChartPanel(context, expandHeight: false),
                  ],
                );
              },
            ),
          ),
        ),
      );
}

String _formatDuration(Duration d) {
  final h = d.inHours.toString().padLeft(2, '0');
  final m = (d.inMinutes % 60).toString().padLeft(2, '0');
  final s = (d.inSeconds % 60).toString().padLeft(2, '0');
  return '$h:$m:$s';
}
