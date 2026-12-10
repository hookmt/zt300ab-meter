import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:universal_ble/universal_ble.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../protocol/bdm.dart';
import 'session_logger.dart';

class MeterService extends ChangeNotifier {
  final _decoder = BdmDecoder();
  final logger = SessionLogger();
  final Map<String, BleDevice> devices = {};
  StreamSubscription<BleDevice>? _scan;
  StreamSubscription<Uint8List>? _values;
  StreamSubscription<bool>? _connection;
  BleDevice? connected;
  BdmReading? reading;
  String? error;
  DateTime? lastFrame;
  double? frequency;
  bool scanning = false;
  bool autoConnect = false;
  bool _connecting = false;
  String? _lastId;
  Timer? _retry;
  int _retrySeconds = 3;
  bool _disposed = false;
  Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _lastId = prefs.getString('last_meter');
    autoConnect = prefs.getBool('auto_connect') ?? false;
    if (!_disposed && autoConnect && _lastId != null) await startScan();
    if (!_disposed) notifyListeners();
  }
  Future<void> setAutoConnect(bool enabled) async {
    autoConnect = enabled;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('auto_connect', enabled);
    if (!enabled) _retry?.cancel();
    if (!_disposed) notifyListeners();
  }
  void _scheduleReconnect() {
    if (!autoConnect || _lastId == null || _disposed) return;
    _retry?.cancel();
    final delay = _retrySeconds;
    _retrySeconds = (_retrySeconds * 2).clamp(3, 60);
    _retry = Timer(Duration(seconds: delay), () async {
      if (!_disposed && connected == null && !scanning && !_connecting) await startScan();
    });
  }

  Future<void> startScan() async {
    error = null;
    devices.clear();
    await _scan?.cancel();
    _scan = UniversalBle.scanStream.listen((device) {
      final name = device.name ?? '';
      if (name.toUpperCase().startsWith('BDM') || device.services.any((s) => s.toLowerCase().contains('0000fff0'))) {
        devices[device.deviceId] = device;
        notifyListeners();
        if (autoConnect && !_connecting && connected == null && device.deviceId == _lastId) {
          _connecting = true;
          connect(device).whenComplete(() => _connecting = false);
        }
      }
    });
    try {
      await UniversalBle.requestPermissions(withAndroidFineLocation: false);
      scanning = true;
      notifyListeners();
      await UniversalBle.startScan();
    } catch (e) { scanning = false; error = e.toString(); _scheduleReconnect(); notifyListeners(); }
  }
  Future<void> stopScan() async {
    if (scanning) await UniversalBle.stopScan();
    scanning = false;
    notifyListeners();
  }
  Future<void> connect(BleDevice device) async {
    try {
      await stopScan();
      await disconnect();
      await device.connect();
      connected = device;
      _connection = device.connectionStream.listen((active) {
        if (!active) { connected = null; reading = null; lastFrame = null; frequency = null; _scheduleReconnect(); notifyListeners(); }
      });
      final characteristic = await device.getCharacteristic('fff4', service: 'fff0');
      _values = characteristic.onValueReceived.listen((bytes) {
        final decoded = _decoder.decode(bytes);
        if (decoded == null) return;
        final now = DateTime.now();
        if (lastFrame != null) {
          final delta = now.difference(lastFrame!).inMicroseconds;
          if (delta > 0) frequency = 1000000 / delta;
        }
        lastFrame = now;
        reading = decoded;
        if (logger.isRecording) {
          logger.append(decoded, now).catchError((Object e) { error = e.toString(); notifyListeners(); });
        }
        notifyListeners();
      });
      await characteristic.notifications.subscribe();
      error = null;
      _retrySeconds = 3;
      _lastId = device.deviceId;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('last_meter', device.deviceId);
      notifyListeners();
    } catch (e) { error = e.toString(); await disconnect(); _scheduleReconnect(); notifyListeners(); }
  }
  Future<void> disconnect() async {
    _retry?.cancel();
    await _values?.cancel(); _values = null;
    await _connection?.cancel(); _connection = null;
    final old = connected; connected = null;
    if (old != null) { try { await old.disconnect(); } catch (_) {} }
    reading = null; lastFrame = null; frequency = null;
    notifyListeners();
  }
  @override
  void dispose() {
    _disposed = true; _retry?.cancel();
    _scan?.cancel(); _values?.cancel(); _connection?.cancel();
    super.dispose();
  }
}


