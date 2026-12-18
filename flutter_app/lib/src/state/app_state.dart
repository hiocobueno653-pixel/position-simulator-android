import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/engine.dart';
import '../core/models.dart';
import '../core/motion_sim.dart';
import '../core/ndef_codec.dart';
import '../core/route_geometry.dart';
import '../platform/native_bridge.dart';
import '../platform/amap.dart';
import '../core/geo.dart';
import '../platform/elevation.dart';

/// 全局应用状态：Dart 引擎 + 路线库 + 记录 + 与 Android 平台桥的状态。
class AppState extends ChangeNotifier {
  AppState({this.autoLocate = true});
  final bool autoLocate;
  bool _disposed = false, _resuming = false, _overlayStartRequested = false;
  int _realEpoch = 0;
  Coord? realLocation;
  double? realAccuracy;
  bool locatingReal = false, previewSelectedRoute = false;
  String? realLocationError;
  bool get showingTarget => running || previewSelectedRoute;
  Coord? get realMapCoordinate =>
      realLocation == null ? null : Geo.wgsToGcj(realLocation!);
  final Stopwatch _clock = Stopwatch()..start();
  final int _origin = DateTime.now().millisecondsSinceEpoch;
  int _now() => _origin + _clock.elapsedMilliseconds;
  late final CampusRunEngine engine = CampusRunEngine(nowProvider: _now);
  final AmapSettings maps = AmapSettings();
  final ElevationService elevation = ElevationService();
  bool elevationConsent = false;
  String appVersion = '5.1.2';
  final MotionSimulator motion = MotionSimulator();
  SharedPreferences? _prefs;

  List<SavedRoute> routes = [];
  String selectedId = '';
  List<RunRecord> records = [];
  Map<String, dynamic> native = {};

  bool initialized = false;
  String? message;
  Timer? _timer;
  int _tickCount = 0;
  bool _lastRunNotified = false;
  bool _tickBusy = false;
  Future<bool>? _startTask;
  int _generation = 0;

  // ---- persistence keys ----
  static const _kRoutes = 'position_simulator.routes.v1';
  static const _kSelected = 'position_simulator.selected.v1';
  static const _kRecords = 'position_simulator.records.v1';
  static const _kConfig = 'position_simulator.config.v1';
  static const _kRoute = 'position_simulator.route.v1';
  static const _kNfcText = 'position_simulator.nfc.text';
  static const _kNfcUri = 'position_simulator.nfc.uriMode';
  static const _kNfcEnabled = 'position_simulator.nfc.enabled';

  String nfcText = '位置模拟 NFC';
  bool nfcUriMode = false;
  bool nfcEnabled = false;
  String nfcReadResult = '';
  String nfcWriteResult = '';

  void touch() => notifyListeners();

  bool get running => engine.running;
  bool get mockAllowed => native['mockAllowed'] == true;
  bool get locationEnabled => native['locationEnabled'] == true;
  bool get fineLocation => native['fineLocation'] == true;
  bool get overlayAllowed => native['overlayAllowed'] == true;
  bool get overlayVisible => native['overlayVisible'] == true;
  bool get hasNfc => native['hasNfc'] == true;
  bool get nfcOn => native['nfcEnabled'] == true;
  bool get hceSupported => native['hceSupported'] == true;
  String get lastReadback => '${native['lastReadback'] ?? ''}';
  int get lastDelivered => (native['lastDelivered'] as num?)?.toInt() ?? 0;

  String get currentRouteName {
    for (final r in routes) {
      if (r.id == selectedId) return r.name;
    }
    return '当前路线';
  }

  SavedRoute? get selectedRoute {
    for (final r in routes) {
      if (r.id == selectedId) return r;
    }
    return null;
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _readAll();
    elevationConsent = _prefs?.getBool('terrain.consent') ?? false;
    NativeBridge.attach();
    NativeBridge.onEvent = (method, args) {
      if (method == 'stopSimulation') stopSimulation();
      if (method == 'startSimulation') unawaited(startSimulation());
      if (method == 'togglePause' && running) pauseOrResume();
      if (method == 'onResume' || method == 'onPermissionResult') {
        if (initialized) unawaited(_resumeNative());
      }
      if (method == 'overlayChanged') unawaited(refreshStatus());
      if (method == 'nfcTag' && args is Map) {
        try {
          final list = (args['bytes'] as List).cast<int>();
          final bytes = Uint8List.fromList(list);
          final entries = NdefCodec.decode(bytes);
          nfcReadResult =
              'UID：${args['uid'] ?? ''}\n技术：${args['tech'] ?? ''}\nNDEF：${bytes.length} 字节\n\n'
              '${entries.map((e) => '${e.kind}\n${e.value}').join('\n\n')}';
        } catch (e) {
          nfcReadResult = '已读到标签，但 NDEF 解码失败：$e';
        }
        notifyListeners();
      }
      if (method == 'nfcError') {
        nfcReadResult = '${args ?? 'NFC 读取失败'}';
        notifyListeners();
      }
      if (method == 'nfcWriteResult' && args is Map) {
        nfcWriteResult = '${args['message'] ?? ''}';
        notifyListeners();
      }
    };
    await refreshStatus();
    initialized = true;
    await maps.refresh();
    try {
      final v = await NativeBridge.call('appVersion');
      if (v is String && v.isNotEmpty) appVersion = v;
    } catch (_) {}
    notifyListeners();
    unawaited(_resumeNative(requestPermission: autoLocate));
  }

  Future<void> _resumeNative({bool requestPermission = false}) async {
    if (_resuming || _disposed) return;
    _resuming = true;
    try {
      await refreshStatus();
      if (_disposed) return;
      final pending = await NativeBridge.call('takeOverlayStart');
      if (_disposed) return;
      _overlayStartRequested = _overlayStartRequested || pending == true;
      if (_overlayStartRequested) {
        final ok = await startSimulation();
        _overlayStartRequested = !ok && !fineLocation;
      } else if (autoLocate &&
          !previewSelectedRoute &&
          !running &&
          native['mockActive'] != true &&
          realLocation == null) {
        unawaited(locateReal(requestPermission: requestPermission));
      }
    } catch (_) {
      // A missing Android bridge must not block rendering the app.
    } finally {
      _resuming = false;
    }
  }

  Future<void> locateReal({bool requestPermission = false}) async {
    if (_disposed || locatingReal || running || native['mockActive'] == true) {
      return;
    }
    if (!fineLocation) {
      realLocationError = '请允许精确定位权限，以获取真实位置';
      if (requestPermission) await callNative('requestLocationPermission');
      if (!_disposed) notifyListeners();
      return;
    }
    final epoch = ++_realEpoch;
    locatingReal = true;
    realLocationError = null;
    notifyListeners();
    try {
      final result = await NativeBridge.call('getRealLocation');
      if (_disposed || epoch != _realEpoch || running) return;
      if (result is! Map || result['lat'] is! num || result['lng'] is! num) {
        throw StateError('未获取到真实位置，请开启系统定位后重试');
      }
      final p = Coord(
        (result['lat'] as num).toDouble(),
        (result['lng'] as num).toDouble(),
        altitude: (result['altitude'] as num?)?.toDouble(),
      );
      validateCoordinate(p);
      realLocation = p;
      realAccuracy = (result['accuracy'] as num?)?.toDouble();
      previewSelectedRoute = false;
    } catch (e) {
      if (!_disposed && epoch == _realEpoch) {
        realLocationError = e.toString().replaceFirst('Bad state: ', '');
      }
    } finally {
      if (!_disposed && epoch == _realEpoch) {
        locatingReal = false;
        notifyListeners();
      }
    }
  }

  void _readAll() {
    final p = _prefs;
    if (p == null) return;
    try {
      final rawRoutes = p.getString(_kRoutes);
      if (rawRoutes != null && rawRoutes.isNotEmpty) {
        routes = (jsonDecode(rawRoutes) as List)
            .map(
              (e) => SavedRoute.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList();
      }
      selectedId = p.getString(_kSelected) ?? '';
      final rawRecords = p.getString(_kRecords);
      if (rawRecords != null && rawRecords.isNotEmpty) {
        records = (jsonDecode(rawRecords) as List)
            .map((e) => RunRecord.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList();
      }
      final cfg = p.getString(_kConfig);
      if (cfg != null && cfg.isNotEmpty) {
        engine.applyConfig(
          EngineConfig.fromJson(
            Map<String, dynamic>.from(jsonDecode(cfg) as Map),
          ),
        );
      }
      final routeRaw = p.getString(_kRoute);
      if (routeRaw != null && routeRaw.isNotEmpty) {
        final pts = (jsonDecode(routeRaw) as List).map((e) {
          final m = Map<String, dynamic>.from(e as Map);
          return Coord(
            (m['lat'] as num).toDouble(),
            (m['lng'] as num).toDouble(),
            altitude: (m['altitude'] as num?)?.toDouble(),
          );
        }).toList();
        if (pts.isNotEmpty) engine.replaceRoute(pts);
      }
      nfcText = p.getString(_kNfcText) ?? '位置模拟 NFC';
      nfcUriMode = p.getBool(_kNfcUri) ?? false;
      nfcEnabled = p.getBool(_kNfcEnabled) ?? false;
      motion.enabled = p.getBool('position_simulator.motion.enabled') ?? false;
      motion.profile = p.getInt('position_simulator.motion.profile') ?? 0;
    } catch (_) {
      // corrupt storage: keep clean defaults
    }
  }

  Future<void> refreshStatus() async {
    try {
      final result = await NativeBridge.getStatus();
      if (_disposed) return;
      native = result;
      notifyListeners();
    } catch (_) {}
  }

  Future<void> callNative(String method) async {
    try {
      await NativeBridge.call(method);
      await refreshStatus();
    } catch (e) {
      if (!_disposed) {
        message = e.toString();
        notifyListeners();
      }
    }
  }

  void saveSettings() {
    final p = _prefs;
    if (p == null) return;
    p.setString(_kConfig, jsonEncode(engine.toConfig().toJson()));
    p.setString(
      _kRoute,
      jsonEncode([
        for (final c in engine.snapshotRoute())
          {
            'lat': c.lat,
            'lng': c.lng,
            if (c.altitude != null) 'altitude': c.altitude,
          },
      ]),
    );
  }

  void saveNfc() {
    _prefs?.setString(_kNfcText, nfcText);
    _prefs?.setBool(_kNfcUri, nfcUriMode);
    _prefs?.setBool(_kNfcEnabled, nfcEnabled);
  }

  Future<void> allowElevation() async {
    elevationConsent = true;
    await _prefs?.setBool('terrain.consent', true);
    notifyListeners();
  }

  Future<void> revokeElevation() async {
    elevationConsent = false;
    await _prefs?.setBool('terrain.consent', false);
    notifyListeners();
  }

  void _saveRoutes() {
    _prefs?.setString(
      _kRoutes,
      jsonEncode([for (final r in routes) r.toJson()]),
    );
    _prefs?.setString(_kSelected, selectedId);
  }

  void _saveRecords() {
    _prefs?.setString(
      _kRecords,
      jsonEncode([for (final r in records) r.toJson()]),
    );
  }

  // ===================== route library =====================

  SavedRoute saveRoute(String name, List<Coord> points, {String? id}) {
    if (running) throw StateError('请先停止模拟再编辑路线');
    if (points.isEmpty ||
        points.length > 2000 ||
        points.any(
          (p) =>
              !p.lat.isFinite ||
              !p.lng.isFinite ||
              p.lat < -85 ||
              p.lat > 85 ||
              p.lng < -180 ||
              p.lng > 180,
        )) {
      throw ArgumentError('路线坐标无效或点位过多');
    }
    if (points.length > 1 && RouteGeometry.build(points).closedLength < 30.0) {
      throw ArgumentError('路线至少需要 30 米');
    }
    final useId = id ?? '${DateTime.now().microsecondsSinceEpoch}';
    final r = SavedRoute(
      id: useId,
      name: name.trim().isEmpty ? '未命名路线' : name.trim(),
      points: List.unmodifiable(points),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    routes.removeWhere((e) => e.id == useId);
    routes.insert(0, r);
    _saveRoutes();
    notifyListeners();
    return r;
  }

  void deleteRoute(String id) {
    if (running) throw StateError('请先停止模拟再删除路线');
    routes.removeWhere((r) => r.id == id);
    if (selectedId == id) {
      selectedId = '';
      engine.clearRoute();
      saveSettings();
    }
    _saveRoutes();
    notifyListeners();
  }

  void selectRoute(SavedRoute r) {
    if (engine.running) throw StateError('请先停止模拟再切换路线');
    engine.replaceRoute(r.points);
    _realEpoch++;
    locatingReal = false;
    unawaited(NativeBridge.call('cancelRealLocation'));
    engine.fixedMode = r.points.length == 1;
    previewSelectedRoute = true;
    selectedId = r.id;
    saveSettings();
    _saveRoutes();
    notifyListeners();
  }

  // ===================== simulation =====================

  Future<bool> startSimulation() async {
    if (running) return true;
    if (_startTask != null) return _startTask!;
    final task = _startSafely();
    _startTask = task;
    try {
      return await task;
    } finally {
      _startTask = null;
    }
  }

  Future<bool> _startSafely() async {
    try {
      return await _startCore();
    } catch (e) {
      message = e.toString().replaceFirst('Bad state: ', '');
      engine.stopWithReason(message!);
      try {
        await NativeBridge.call('mockStop');
      } catch (_) {}
      try {
        await NativeBridge.call('stopKeepAlive');
      } catch (_) {}
      notifyListeners();
      return false;
    }
  }

  Future<bool> _startCore() async {
    final generation = _generation;
    await refreshStatus();
    if (!fineLocation) {
      message = '请先允许精确定位权限';
      await NativeBridge.call('requestLocationPermission');
      notifyListeners();
      return false;
    }
    if (!mockAllowed) {
      message = '请到开发者选项把「位置模拟」设为模拟位置信息应用';
      notifyListeners();
      return false;
    }
    if (!locationEnabled) {
      message = '请先开启系统定位服务';
      notifyListeners();
      return false;
    }
    if (engine.fixedMode && engine.routeSize < 1) {
      message = '请先选择一个定点位置';
      notifyListeners();
      return false;
    }
    if (engine.routeSize < 1) {
      message = '请先创建路线或在路线页选择定位';
      notifyListeners();
      return false;
    }
    if (!engine.fixedMode &&
        (engine.routeSize < 2 || engine.routeLength < 30)) {
      message = '请选择至少 30 米的路线';
      notifyListeners();
      return false;
    }
    _realEpoch++;
    locatingReal = false;
    await NativeBridge.call('cancelRealLocation');
    final ms = await NativeBridge.mockStart();
    if (generation != _generation) throw StateError('模拟启动已取消');
    if (ms['ok'] != true) {
      message = '${ms['error'] ?? '系统拒绝启用模拟定位'}';
      notifyListeners();
      return false;
    }
    try {
      await NativeBridge.call('startKeepAlive');
    } catch (e) {
      // 前台服务启动失败：必须回滚已经安装的 TestProvider，并给 UI 返回错误。
      try {
        await NativeBridge.call('mockStop');
      } catch (_) {}
      message = '无法启动前台服务：$e';
      notifyListeners();
      return false;
    }
    if (generation != _generation) throw StateError('模拟启动已取消');
    native = {...native, 'activeProviders': ms['providers'] ?? const []};
    if (!engine.start(_now())) {
      try {
        await NativeBridge.call('mockStop');
        await NativeBridge.call('stopKeepAlive');
      } catch (_) {}
      message = engine.lastStopReason ?? '启动失败';
      notifyListeners();
      return false;
    }
    _lastRunNotified = false;
    _tickCount = 0;
    // 首次定位点必须在 startSimulation 返回成功之前送进系统：否则到下一 tick 前有 1 秒空窗。
    final first = await NativeBridge.mockPush(engine.makeLocation().toMap());
    _readPush(first);
    if (first['ok'] != true) {
      message = '${first['error'] ?? '位置输出失败'}';
      engine.stopWithReason(message ?? '位置输出失败');
      await _finishRun();
      return false;
    }
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    await NativeBridge.call('overlayState', false);
    message = null;
    notifyListeners();
    return true;
  }

  Future<void> _tick() async {
    if (!engine.running || _tickBusy) return;
    _tickBusy = true;
    final generation = _generation;
    try {
      engine.tick(_now());
      final loc = engine.makeLocation();
      final res = await NativeBridge.mockPush(loc.toMap());
      if (generation != _generation) return;
      _readPush(res);
      if (res['ok'] != true) {
        message = '${res['error'] ?? '模拟定位中断'}';
        engine.stopWithReason(message ?? '模拟定位中断');
      }
      motion.tick(.25, engine.effectiveCadence());
      _tickCount++;
      if (_tickCount % 20 == 0 && engine.running) saveSettings();
      if (!engine.running) await _finishRun();
      notifyListeners();
    } catch (e) {
      if (generation != _generation) return;
      message = '系统定位输出失败：$e';
      engine.stopWithReason(message!);
      await _finishRun();
    } finally {
      _tickBusy = false;
    }
  }

  void pauseOrResume() {
    engine.togglePause(_now());
    unawaited(NativeBridge.call('overlayState', engine.userPaused));
    // Publish speed=0 immediately instead of waiting for the next timer tick.
    if (running) unawaited(_tick());
    notifyListeners();
  }

  void _readPush(Map<String, dynamic> data) {
    native = {
      ...native,
      'mockActive': data['ok'] == true,
      'lastReadback': data['readback'],
      'lastDelivered': data['delivered'],
      'lastReadbackAltitude': data['altitude'],
    };
  }

  Future<void> stopSimulation() async {
    _generation++;
    engine.stop();
    await _finishRun();
  }

  Future<void> _finishRun() async {
    if (_lastRunNotified) return;
    _lastRunNotified = true;
    _timer?.cancel();
    _timer = null;
    previewSelectedRoute = false;
    try {
      await NativeBridge.call('mockStop');
    } catch (_) {}
    try {
      await NativeBridge.call('stopKeepAlive');
    } catch (_) {}
    if (engine.startDate > 0) {
      records.insert(
        0,
        RunRecord(
          id: engine.startDate,
          endedAt: DateTime.now().millisecondsSinceEpoch,
          routeName: currentRouteName,
          distance: engine.totalDistance,
          steps: engine.totalStepsIntValue(),
          laps: engine.laps,
          duration: engine.elapsedMillis ~/ 1000,
          reason: engine.lastStopReason ?? '停止',
        ),
      );
      if (records.length > 200) records = records.sublist(0, 200);
      _saveRecords();
    }
    await refreshStatus();
    await NativeBridge.call('overlayState', false);
    if (autoLocate && !_disposed) unawaited(locateReal());
    notifyListeners();
  }

  void clearRecords() {
    records.clear();
    _saveRecords();
    notifyListeners();
  }

  // ===================== NFC =====================

  Future<Map<String, dynamic>> nfcSetEnabled(bool on) async {
    if (on) await nfcConfigure(nfcText, nfcUriMode);
    final r = await NativeBridge.call('nfcSetEnabled', on);
    if (r is Map && r['ok'] == true) {
      nfcEnabled = on;
      saveNfc();
      await refreshStatus();
    }
    return r is Map ? Map<String, dynamic>.from(r) : {'ok': false};
  }

  Future<void> nfcConfigure(String text, bool uriMode) async {
    final bytes = uriMode ? NdefCodec.uri(text) : NdefCodec.text(text);
    if (bytes.length > 4096) throw ArgumentError('模拟标签最多支持 4096 个 NDEF 字节');
    nfcText = text;
    nfcUriMode = uriMode;
    saveNfc();
    await NativeBridge.call('nfcConfigure', {'text': text, 'uri': uriMode});
    notifyListeners();
  }

  // ===================== summaries =====================

  String get statusLabel {
    if (message != null && message!.isNotEmpty && !engine.running) {
      return message!;
    }
    if (engine.running && engine.userPaused) return '已暂停 · 位置保持不动';
    if (engine.running && engine.fixedMode) return '定点模拟运行中 · 位置保持不动';
    if (engine.running) {
      return engine.closedRoute ? '模拟定位运行中 · ${engine.laps} 圈' : '单程模拟运行中';
    }
    if (!fineLocation || !mockAllowed) return '完成权限设置，即可开始';
    if (engine.routeSize < 1) return '准备就绪 · 请先创建路线';
    return engine.lastStopReason ?? '准备就绪 · 可以开始模拟';
  }

  double get routeLength => engine.routeLength;
  double get speedPace => engine.speed;
  String get formattedCoordinate {
    if (!showingTarget && realLocation != null) {
      final p = realLocation!;
      return '真实位置 · WGS-84 ${p.lat.toStringAsFixed(6)}, ${p.lng.toStringAsFixed(6)}';
    }
    if (engine.routeSize == 0) return '尚未选择模拟位置';
    final w = Geo.mapToSystem(engine.currentCoordinate());
    return 'WGS-84 ${w.lat.toStringAsFixed(6)}, ${w.lng.toStringAsFixed(6)}';
  }

  String durationText(int seconds) {
    final m = seconds ~/ 60;
    final s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  static String fmtDistance(double d) => d.toStringAsFixed(0);
  static String fmtPace(double speed) {
    if (speed <= 0) return '--';
    final sec = (1000 / speed).round();
    return '${sec ~/ 60}\'${(sec % 60).toString().padLeft(2, '0')}"';
  }

  static double clampNum(double v, double lo, double hi) =>
      math.min(math.max(v, lo), hi);

  @override
  void dispose() {
    _disposed = true;
    _realEpoch++;
    _timer?.cancel();
    NativeBridge.onEvent = null;
    maps.dispose();
    super.dispose();
  }
}
