import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/engine.dart';
import '../core/formatting.dart';
import '../core/geo.dart';
import '../core/models.dart';
import '../core/motion_sim.dart';
import '../core/nfc_card.dart';
import '../core/route_geometry.dart';
import '../platform/amap.dart';
import '../platform/elevation.dart';
import '../platform/native_bridge.dart';
import 'health_step_writer.dart';
import 'nfc_card_store.dart';
import 'record_store.dart';
import 'route_store.dart';
import 'ui_preferences.dart';

/// 全局应用状态：Dart 引擎 + 路线库 + 记录 + 与 Android 平台桥的状态。
class AppState extends ChangeNotifier {
  AppState({this.autoLocate = true}) {
    _ui.onChanged = _notify;
    _health.onChanged = _notify;
  }
  final bool autoLocate;
  bool _disposed = false, _resuming = false;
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
  final UiPreferences _ui = UiPreferences();
  final RecordStore _records = RecordStore();
  final NfcCardStore _nfc = NfcCardStore();
  final RouteStore _routes = RouteStore();
  late final HealthStepWriter _health = HealthStepWriter(
    totalSteps: () => engine.totalStepsIntValue(),
    cadence: () => engine.effectiveCadence(),
    runStartDate: () => engine.startDate,
  );
  final AmapSettings maps = AmapSettings();
  final ElevationService elevation = ElevationService();
  bool elevationConsent = false;
  String appVersion = '6.1.4';
  final MotionSimulator motion = MotionSimulator();
  final List<double> sensorWaveSamples = <double>[];
  int sensorWaveRevision = 0;
  SharedPreferences? _prefs;
  String? _lastSavedConfig;
  String? _lastSavedRoute;

  List<SavedRoute> get routes => _routes.items;
  String get selectedId => _routes.selectedId;
  set selectedId(String value) => _routes.selectedId = value;
  List<RunRecord> get records => _records.items;
  set records(List<RunRecord> value) => _records.items = value;
  Map<String, dynamic> native = {};

  bool initialized = false;
  String? message;
  Timer? _timer;
  int _tickCount = 0;
  bool _lastRunNotified = true;
  bool _tickBusy = false;
  bool _pendingImmediatePush = false;
  bool _stopping = false;
  bool _sessionStarted = false;
  Future<bool>? _statusTask;
  Future<void>? _locateTask;
  Future<bool>? _startTask;
  int _generation = 0;
  bool _savedMotionEnabled = false;
  int _savedMotionProfile = 0;

  /// 最近一次切换路线/定位时的空间跳跃距离（米），供冷却提示参考。
  double? lastJumpDistanceMeters;

  /// 辅助功能、触感与 Prism 外观主题偏好（委托给 UiPreferences 持久化）。
  bool get reduceTransparency => _ui.reduceTransparency;
  bool get hapticFeedback => _ui.hapticFeedback;
  int get themeModeIndex => _ui.themeModeIndex;
  int get colorStyleIndex => _ui.colorStyleIndex;
  int get seedColorValue => _ui.seedColorValue;
  bool get pureBlackDark => _ui.pureBlackDark;
  bool get ultraGlass => _ui.ultraGlass;
  bool get fixedNavBar => _ui.fixedNavBar;
  int get tabTransitionIndex => _ui.tabTransitionIndex;
  int get textScaleMode => _ui.textScaleMode;
  double get textScaleValue => _ui.textScaleValue;
  int get updateChannelIndex => _ui.updateChannelIndex;

  /// NFC 卡片：读到的 NDEF 内容保存下来，点击即可自动运行（网址／应用跳转）。
  List<NfcCard> get nfcCards => _nfc.cards;
  String? get nfcHceCardId => _nfc.hceCardId; // 正在被用手机模拟（HCE）的卡片 id
  set nfcHceCardId(String? value) => _nfc.hceCardId = value;
  bool _hceBusy = false; // HCE 切换进行中，防止并发/重复点击
  bool _nfcReaderActive = false; // 当前是否有由本端发起的读卡会话
  NfcReadResult? nfcLastRead;
  int nfcReadSeq = 0;
  String nfcError = '';
  bool nfcWriting = false;
  String nfcWriteStatus = '';

  /// 是否把模拟步数与步频写入 Health Connect（其他应用可读），委托给 HealthStepWriter。
  bool get healthWrite => _health.write;
  int get healthStatus => _health.status;
  bool get healthGranted => _health.granted;
  int get healthWrittenSteps => _health.writtenSteps;
  String? get healthLastError => _health.lastError;
  int get healthPendingSteps => _health.pendingSteps;

  // ---- persistence keys（路线库 / 记录 / NFC / 外观 / 健康数据由各自仓储持久化）----
  static const _kConfig = 'position_simulator.config.v1';
  static const _kRoute = 'position_simulator.route.v1';
  static const _kMotionEnabled = 'position_simulator.motion.enabled';
  static const _kMotionProfile = 'position_simulator.motion.profile';

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void touch() {
    if (motion.enabled != _savedMotionEnabled ||
        motion.profile != _savedMotionProfile) {
      saveMotion();
    }
    _notify();
  }

  bool get running => engine.running;
  bool get starting => _startTask != null;
  bool get busy => running || starting;

  /// 已在起点开启模拟且当前加载了有效路线，再次点击即可沿路线移动。
  bool get waitingRouteStart =>
      running &&
      engine.fixedMode &&
      engine.routeSize >= 2 &&
      engine.routeLength >= 30.0;

  /// 当前是否加载了可沿途移动的有效路线。
  bool get hasMovableRoute =>
      engine.routeSize >= 2 && engine.routeLength >= 30.0;

  int get recommendedCooldownSeconds => lastJumpDistanceMeters == null
      ? 0
      : Geo.recommendedCooldownSeconds(lastJumpDistanceMeters!);

  bool get mockAllowed => native['mockAllowed'] == true;
  bool get locationEnabled => native['locationEnabled'] == true;
  bool get fineLocation => native['fineLocation'] == true;
  bool get notificationsAllowed => native['notificationsAllowed'] != false;
  bool get batteryOptimizationIgnored =>
      native['batteryOptimizationIgnored'] == true;

  /// 原生后台服务仍在注入定位，但当前页面重启后 Dart 引擎尚未接管。
  bool get backgroundMockRunning => !running && native['mockActive'] == true;
  bool get overlayAllowed => native['overlayAllowed'] == true;
  bool get overlayVisible => native['overlayVisible'] == true;
  bool get hasNfc => native['hasNfc'] == true;
  bool get nfcOn => native['nfcEnabled'] == true;
  bool get hceSupported => native['hceSupported'] == true;

  /// 原生磁盘快照中的 HCE 启用状态（不包含“是否已在前台注册首选服务”）。
  bool get hceActive => native['hceActive'] == true;

  /// 原生端当前是否已注册 HCE 首选服务；未知（旧版原生/测试桩）时按 true 处理。
  bool get hcePreferred => native['hcePreferred'] != false;

  /// 原生端记录的 HCE 卡片 id（旧版本可能为空，由 Dart 侧补齐）。
  String get hceNativeCardId => '${native['hceCardId'] ?? ''}';
  String get lastReadback => '${native['lastReadback'] ?? ''}';
  int get lastDelivered => (native['lastDelivered'] as num?)?.toInt() ?? 0;

  String get currentRouteName {
    for (final r in routes) {
      if (r.id == selectedId) return r.name;
    }
    return '当前路线';
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _readAll();
    elevationConsent = _prefs?.getBool('terrain.consent') ?? false;
    NativeBridge.attach();
    NativeBridge.onEvent = (method, args) {
      if (method == 'stopSimulation') unawaited(stopSimulation());
      if (method == 'speedDown') _overlaySpeedStep(-1);
      if (method == 'speedUp') _overlaySpeedStep(1);
      if (method == 'startSimulation') {
        unawaited(handleOverlayPrimaryAction().then(_overlayFeedback));
      }
      if (method == 'togglePause' && running) {
        if (waitingRouteStart) {
          unawaited(startRouteAfterPointSimulation().then(_overlayFeedback));
        } else {
          pauseOrResume();
        }
      }
      if (method == 'onResume' || method == 'onPermissionResult') {
        if (initialized) unawaited(_resumeNative());
      }
      if (method == 'overlayChanged') {
        unawaited(refreshStatus());
        unawaited(_syncOverlayState());
      }
      if (method == 'nfcTag') {
        // 读取已取消/已结束后的迟到回调直接丢弃，避免取消读卡后仍弹出保存框。
        if (_nfcReaderActive) _handleNfcTag(args);
      }
      if (method == 'nfcAdapterChanged') {
        // 系统 NFC 开关变化：刷新状态并重新对账 HCE 首选服务/读卡状态。
        if (initialized) unawaited(refreshNfcStatus());
      }
      if (method == 'nfcError') {
        if (!_nfcReaderActive) return;
        // 错误时清空上一次成功读取的缓存，避免界面把旧标签内容当作本次结果再次弹出保存框。
        nfcLastRead = null;
        nfcError = '${args ?? 'NFC 读取失败'}';
        nfcReadSeq++;
        _notify();
      }
      if (method == 'nfcWriteResult' && args is Map) {
        // 取消写入或已结束后才到达的迟到结果不再改写界面状态。
        if (!nfcWriting) return;
        nfcWriting = false;
        nfcWriteStatus =
            '${args['message'] ?? (args['ok'] == true ? '写入成功' : '写入失败')}';
        _notify();
      }
    };
    // 启动阶段的三个原生查询互不依赖：并行发起，缩短首帧前的串行等待。
    await Future.wait([refreshStatus(), maps.refresh(), _loadAppVersion()]);
    if (_disposed) return;
    await _reconcileHce();
    if (_disposed) return;
    unawaited(_syncOverlayState());
    initialized = true;
    _notify();
    unawaited(_resumeNative(requestPermission: autoLocate));
  }

  Future<void> _loadAppVersion() async {
    try {
      final v = await NativeBridge.call(
        'appVersion',
        null,
        const Duration(seconds: 4),
      );
      if (!_disposed && v is String && v.isNotEmpty) appVersion = v;
    } catch (_) {}
  }

  Future<void> _resumeNative({bool requestPermission = false}) async {
    if (_resuming || _disposed) return;
    _resuming = true;
    try {
      if (running && !engine.fixedMode && !engine.userPaused) {
        final prog = await NativeBridge.tryCall(
          'mockRouteProgress',
          null,
          const Duration(seconds: 3),
        );
        if (!_disposed && prog is Map) {
          final advanced = (prog['advanced'] as num?)?.toDouble() ?? 0.0;
          if (advanced > 0.5) {
            engine.syncFromBackground(
              traveledMeters:
                  (prog['traveled'] as num?)?.toDouble() ?? engine.traveled,
              reversingState: prog['reversing'] == true,
              completedLaps: (prog['laps'] as num?)?.toInt() ?? engine.laps,
              addedDistance: advanced,
              now: _now(),
            );
            if (!engine.running) {
              await _finishRun();
            } else {
              _publishStepBridge();
            }
          }
        }
      }
      await refreshStatus();
      if (_disposed) return;
      await _reconcileHce();
      if (_disposed) return;
      unawaited(_health.retryPending());
      unawaited(_syncOverlayState());
      if (autoLocate &&
          !previewSelectedRoute &&
          !busy &&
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

  Future<void> locateReal({bool requestPermission = false}) {
    if (_disposed || busy || native['mockActive'] == true) {
      return Future<void>.value();
    }
    // 已有真实定位请求在途时复用同一个 Future，调用方（如首次「模拟起点」）会等待它完成，
    // 而不是在 GPS 冷启动期间立即报“请先获取真实位置”。
    final pending = _locateTask;
    if (pending != null) return pending;
    late final Future<void> task;
    task = _locateRealNow(requestPermission: requestPermission)
        .whenComplete(() {
          if (identical(_locateTask, task)) _locateTask = null;
        });
    _locateTask = task;
    return task;
  }

  Future<void> _locateRealNow({required bool requestPermission}) async {
    if (_disposed || locatingReal || busy || native['mockActive'] == true) {
      return;
    }
    if (!fineLocation) {
      realLocationError = '请允许精确定位权限，以获取真实位置';
      if (requestPermission) await callNative('requestLocationPermission');
      _notify();
      return;
    }
    final epoch = ++_realEpoch;
    locatingReal = true;
    realLocationError = null;
    _notify();
    try {
      final result = await NativeBridge.call(
        'getRealLocation',
        null,
        const Duration(seconds: 20),
      );
      if (_disposed || epoch != _realEpoch || busy) return;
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
        realLocationError = _describeError(e);
      }
    } finally {
      if (!_disposed && epoch == _realEpoch) {
        locatingReal = false;
        _notify();
      }
    }
  }

  void _readAll() {
    final p = _prefs;
    if (p == null) return;

    // 各持久化分区独立隔离，避免单个键损坏导致其他设置/记录全部丢失。
    _routes.load(p);
    _records.load(p);
    _nfc.load(p);
    _ui.load(p);
    _health.load(p);

    try {
      final cfg = p.getString(_kConfig);
      if (cfg != null && cfg.isNotEmpty) {
        final decoded = jsonDecode(cfg);
        if (decoded is Map) {
          engine.applyConfig(
            EngineConfig.fromJson(Map<String, dynamic>.from(decoded)),
          );
        }
      }
    } catch (_) {}

    try {
      final routeRaw = p.getString(_kRoute);
      if (routeRaw != null && routeRaw.isNotEmpty) {
        final decoded = jsonDecode(routeRaw);
        if (decoded is List) {
          final pts = decoded.map((e) {
            final m = Map<String, dynamic>.from(e as Map);
            return Coord(
              (m['lat'] as num).toDouble(),
              (m['lng'] as num).toDouble(),
              altitude: (m['altitude'] as num?)?.toDouble(),
            );
          }).toList();
          if (pts.isNotEmpty) engine.replaceRoute(pts);
        }
      }
    } catch (_) {}

    try {
      motion.enabled = p.getBool(_kMotionEnabled) ?? false;
    } catch (_) {
      motion.enabled = false;
    }
    try {
      motion.profile = (p.getInt(_kMotionProfile) ?? 0).clamp(0, 3);
    } catch (_) {
      motion.profile = 0;
    }
    _savedMotionEnabled = motion.enabled;
    _savedMotionProfile = motion.profile;
  }

  /// 读取原生状态快照；返回是否拿到了有效快照（失败/超时时 `native` 保持旧值，不当作“全部关闭”）。
  /// 并发调用会合并到同一次查询，避免启动/恢复时重复请求原生状态。
  Future<bool> refreshStatus() {
    final pending = _statusTask;
    if (pending != null) return pending;
    late final Future<bool> task;
    task = _refreshStatusNow().whenComplete(() {
      if (identical(_statusTask, task)) _statusTask = null;
    });
    _statusTask = task;
    return task;
  }

  Future<bool> _refreshStatusNow() async {
    try {
      final result = await NativeBridge.getStatus();
      if (_disposed) return false;
      native = result;
      _notify();
      unawaited(refreshHealthState());
      return result.isNotEmpty;
    } catch (_) {
      unawaited(refreshHealthState());
      return false;
    }
  }

  Future<void> refreshHealthState() => _health.refreshState();

  /// NFC 页刷新按钮：刷新原生状态后立即对账 HCE，避免 Dart 关联与原生实际运行状态长期不一致。
  Future<void> refreshNfcStatus() async {
    final ok = await refreshStatus();
    if (ok && !_disposed) await _reconcileHce();
  }

  Future<void> callNative(String method) async {
    try {
      await NativeBridge.call(
        method,
        null,
        Duration(
          seconds: method == 'requestLocationPermission' ? 20 : 6,
        ),
      );
      await refreshStatus();
    } catch (e) {
      if (!_disposed) {
        message = _describeError(e);
        _notify();
      }
    }
  }

  /// 把异常转换成给用户看的中文提示：优先使用平台消息，其次是超时/状态错误。
  static String _describeError(Object e) {
    if (e is PlatformException) {
      final m = e.message?.trim() ?? '';
      if (m.isNotEmpty) return m;
      return '操作失败，请重试';
    }
    if (e is TimeoutException) return '操作超时，请重试';
    return _friendlyErrorText(e.toString());
  }

  /// 把底层异常转成可展示给用户的中文提示，避免原始 PlatformException 文本出现在界面上。
  static String _friendlyErrorText(String raw) {
    final text = raw.replaceFirst('Bad state: ', '');
    if (text.contains('TimeoutException')) return '操作超时，请重试';
    if (text.contains('No Activity found') ||
        text.contains('ActivityNotFoundException') ||
        text.contains('APPLICATION_DEVELOPMENT_SETTINGS')) {
      return '无法打开系统设置页面，请手动前往系统设置';
    }
    if (text.contains('PlatformException') ||
        text.contains('NATIVE_ERROR') ||
        text.contains('Exception')) {
      return '操作失败，请重试';
    }
    return text;
  }

  /// 可展示给用户的提示（自动过滤原始异常细节）。
  String? get displayMessage {
    final m = message;
    if (m == null || m.isEmpty) return null;
    return _friendlyErrorText(m);
  }

  void saveSettings() {
    final p = _prefs;
    if (p == null) return;
    final configJson = jsonEncode(engine.toConfig().toJson());
    if (configJson != _lastSavedConfig) {
      _lastSavedConfig = configJson;
      p.setString(_kConfig, configJson);
    }
    final routeJson = jsonEncode([
      for (final c in engine.snapshotRoute())
        {
          'lat': c.lat,
          'lng': c.lng,
          if (c.altitude != null) 'altitude': c.altitude,
        },
    ]);
    if (routeJson != _lastSavedRoute) {
      _lastSavedRoute = routeJson;
      p.setString(_kRoute, routeJson);
    }
    if (motion.enabled != _savedMotionEnabled ||
        motion.profile != _savedMotionProfile) {
      saveMotion();
    }
  }

  void saveMotion() {
    _savedMotionEnabled = motion.enabled;
    _savedMotionProfile = motion.profile;
    _prefs?.setBool(_kMotionEnabled, motion.enabled);
    _prefs?.setInt(_kMotionProfile, motion.profile);
  }

  void setReduceTransparency(bool value) => _ui.setReduceTransparency(value);

  void setHapticFeedback(bool value) => _ui.setHapticFeedback(value);

  void setThemeModeIndex(int value) => _ui.setThemeModeIndex(value);

  void setColorStyleIndex(int value) => _ui.setColorStyleIndex(value);

  void setSeedColorValue(int value) => _ui.setSeedColorValue(value);

  void setPureBlackDark(bool value) => _ui.setPureBlackDark(value);

  /// 液态玻璃档位：0 无（纯色浮层）/ 1 标准 / 2 极致。
  int get glassLevel => _ui.glassLevel;

  void setGlassLevel(int level) => _ui.setGlassLevel(level);

  void setFixedNavBar(bool value) => _ui.setFixedNavBar(value);

  void setTabTransitionIndex(int value) => _ui.setTabTransitionIndex(value);

  void setTextScaleMode(int value) => _ui.setTextScaleMode(value);

  void setTextScaleValue(double value) => _ui.setTextScaleValue(value);

  void setUpdateChannelIndex(int value) => _ui.setUpdateChannelIndex(value);

  Future<bool> allowElevation() => _setElevationConsent(true);

  Future<bool> revokeElevation() => _setElevationConsent(false);

  /// 地形海拔隐私授权：只有确认写入成功后才改变内存状态并通知界面，失败时保持原值。
  Future<bool> _setElevationConsent(bool value) async {
    final p = _prefs;
    if (p == null) {
      elevationConsent = value;
      _notify();
      return true;
    }
    try {
      final ok = await p.setBool('terrain.consent', value);
      if (!ok) return false;
    } catch (_) {
      return false;
    }
    elevationConsent = value;
    _notify();
    return true;
  }

  void _saveRoutes() => _routes.save();

  // ===================== route library =====================

  List<SavedRoute> get sortedRoutes => _routes.sorted;

  List<SavedRoute> filterRoutes(
    String query, {
    bool favoritesOnly = false,
    bool? fixedOnly,
  }) =>
      _routes.filter(query, favoritesOnly: favoritesOnly, fixedOnly: fixedOnly);

  SavedRoute saveRoute(
    String name,
    List<Coord> points, {
    String? id,
    bool? favorite,
    String? note,
  }) {
    if (busy) throw StateError('请先停止模拟再编辑路线');
    if (points.isEmpty) throw ArgumentError('路线坐标无效或点位过多');
    validateRoute(points);
    final existing = id == null ? null : _routes.byId(id);
    // 点集未变化（重命名 / 修改备注）时沿用既有路线，不再按当前路线模式重新校验长度，
    // 避免切换单程/往返后连重命名都被「至少 30 米」拦截。
    final unchanged =
        existing != null &&
        existing.points.length == points.length &&
        Iterable<int>.generate(points.length)
            .every((i) => existing.points[i] == points[i]);
    if (!unchanged && points.length > 1) {
      final closed = RouteGeometry.build(points, closed: true).length;
      final open = RouteGeometry.build(points, closed: false).length;
      if (math.max(closed, open) < 30.0) {
        throw ArgumentError('路线至少需要 30 米');
      }
    }
    final useId = id ?? _routes.nextId();
    final r = SavedRoute(
      id: useId,
      name: name.trim().isEmpty ? '未命名路线' : name.trim(),
      points: List.unmodifiable(points),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      favorite: favorite ?? existing?.favorite ?? false,
      note: (note ?? existing?.note ?? '').trim(),
    );
    _routes.put(r);
    _saveRoutes();
    _notify();
    return r;
  }

  void deleteRoute(String id) {
    if (busy) throw StateError('请先停止模拟再删除路线');
    _routes.remove(id);
    if (selectedId == id) {
      selectedId = '';
      previewSelectedRoute = false;
      lastJumpDistanceMeters = null;
      engine.clearRoute();
      saveSettings();
    }
    _saveRoutes();
    _notify();
  }

  void selectRoute(SavedRoute r) {
    if (busy) throw StateError('请先停止模拟再切换路线');
    final prevAnchor = showingTarget && engine.routeSize > 0
        ? engine.currentCoordinate()
        : realMapCoordinate;
    engine.replaceRoute(r.points);
    _realEpoch++;
    locatingReal = false;
    unawaited(NativeBridge.tryCall('cancelRealLocation'));
    engine.fixedMode = r.points.length == 1;
    previewSelectedRoute = true;
    selectedId = r.id;
    if (prevAnchor != null && r.points.isNotEmpty) {
      final jump = Geo.distance(
        Geo.mapToSystem(prevAnchor),
        Geo.mapToSystem(r.points.first),
      );
      lastJumpDistanceMeters = jump >= 1.0 ? jump : null;
    } else {
      lastJumpDistanceMeters = null;
    }
    saveSettings();
    _saveRoutes();
    _notify();
  }

  bool toggleFavoriteRoute(String id) {
    final next = _routes.toggleFavorite(id);
    if (next == null) return false;
    _notify();
    return next;
  }

  SavedRoute? duplicateRoute(String id) {
    if (busy) throw StateError('请先停止模拟再复制路线');
    final idx = routes.indexWhere((r) => r.id == id);
    if (idx < 0) return null;
    final src = routes[idx];
    return saveRoute(
      '${src.name} 副本',
      List<Coord>.of(src.points),
      favorite: false,
      note: src.note,
    );
  }

  SavedRoute? reverseRoute(String id) {
    if (busy) throw StateError('请先停止模拟再翻转路线');
    final idx = routes.indexWhere((r) => r.id == id);
    if (idx < 0) return null;
    final src = routes[idx];
    if (src.points.length < 2) return src;
    final reversed = src.points.reversed.toList();
    final updated = saveRoute(
      src.name,
      reversed,
      id: src.id,
      favorite: src.favorite,
      note: src.note,
    );
    if (selectedId == updated.id) {
      engine.replaceRoute(updated.points);
      saveSettings();
      _notify();
    }
    return updated;
  }

  // ===================== presets & joystick =====================

  SpeedPreset? get activeSpeedPreset {
    for (final preset in SpeedPreset.all) {
      if ((engine.speed - preset.speedMps).abs() <= 0.08) return preset;
    }
    return null;
  }

  /// 当前速度对应的预设档位下标；手动滑块时取最接近的档位。
  int get speedPresetIndex {
    final presets = SpeedPreset.all;
    final active = activeSpeedPreset;
    if (active != null) return presets.indexOf(active);
    var best = 0;
    var bestDiff = double.infinity;
    for (var i = 0; i < presets.length; i++) {
      final d = (presets[i].speedMps - engine.speed).abs();
      if (d < bestDiff) {
        bestDiff = d;
        best = i;
      }
    }
    return best;
  }

  // 最近一次切换的速度档位（用于悬浮窗/悬浮球提示文案）。
  SpeedPreset? lastSpeedPreset;

  void applySpeedPreset(SpeedPreset preset) {
    engine.activityMode = preset.activityMode;
    engine.speed = preset.speedMps;
    engine.cadence = preset.recommendedCadence;
    lastSpeedPreset = preset;
    saveSettings();
    unawaited(_syncOverlayState());
    if (engine.running) _requestImmediatePush();
    _notify();
  }

  /// 悬浮窗/悬浮球速度切换：在预设档位间前进或后退一档（步行→慢跑→快跑→骑行→驾车）。
  SpeedPreset stepSpeedPreset(int delta) {
    final presets = SpeedPreset.all;
    final next = (speedPresetIndex + delta).clamp(0, presets.length - 1);
    final preset = presets[next];
    applySpeedPreset(preset);
    return preset;
  }

  void _overlaySpeedStep(int delta) {
    final preset = stepSpeedPreset(delta);
    unawaited(
      NativeBridge.tryCall(
        'toast',
        '速度 ${AppState.fmtSpeedKmh(preset.speedMps)} · ${preset.label}',
      ),
    );
  }

  void applyJoystickStep(
    double bearingDegrees,
    double intensity, {
    double dtSeconds = 0.25,
  }) {
    engine.stepJoystick(
      bearingDegrees: bearingDegrees,
      intensity: intensity,
      dtSeconds: dtSeconds,
    );
    _requestImmediatePush();
    _notify();
  }

  void releaseJoystick() {
    engine.releaseJoystick();
    _requestImmediatePush();
    _notify();
  }

  void nudgePosition(double northMeters, double eastMeters) {
    engine.nudgeFixedBy(northMeters, eastMeters);
    _requestImmediatePush();
    _notify();
  }

  // ===================== simulation =====================

  Map<String, Object> _mockPushPayload(SimLocation loc, {bool prime = false}) =>
      {
        ...loc.toMap(),
        'traveled': engine.traveled,
        'reversing': engine.reversing,
        'laps': engine.laps,
        if (prime) 'prime': true,
      };

  Map<String, Object> _nativeRoutePayload() {
    if (engine.fixedMode || engine.routeSize < 2) {
      return const {'points': <Map<String, Object>>[]};
    }
    final pts = <Map<String, Object>>[];
    for (final c in engine.snapshotRoute()) {
      final w = Geo.mapToSystem(c);
      pts.add({
        'lat': w.lat,
        'lng': w.lng,
        if (c.altitude != null) 'altitude': c.altitude!,
      });
    }
    return {
      'points': pts,
      'closed': engine.closedRoute,
      'pingPong': engine.roundTrip,
      'traveled': engine.traveled,
      'reversing': engine.reversing,
      'laps': engine.laps,
      // Dart 侧以地图坐标（GCJ-02）计算路线弧长；原生按 WGS-84 计算后需缩放到同一里程基准，
      // 否则长期后台推进的 traveled / 圈数边界会与前台引擎漂移。
      'length': engine.routeLength,
    };
  }

  Future<void> _syncOverlayState() => NativeBridge.tryCall('overlayState', {
    'paused': engine.userPaused,
    'waitingRoute': waitingRouteStart,
    'speedKmh': engine.speed * 3.6,
  }, const Duration(seconds: 2));

  Future<bool> startSimulation() async {
    if (_stopping) return false;
    if (running) return true;
    if (_startTask != null) return _startTask!;
    final generation = _generation;
    final task = _startSafely(generation);
    _startTask = task;
    _notify();
    try {
      return await task;
    } finally {
      _startTask = null;
      _notify();
    }
  }

  /// 二段启动第一步：点击模拟时仅在起点开启定点模拟，不立即沿路线移动。
  Future<bool> startPointSimulation() async {
    if (_stopping) return false;
    if (running) return true;
    if (engine.routeSize > 0) {
      // 立即取消进行中的真实定位回调，防止覆盖即将锁定的起点。
      _realEpoch++;
      locatingReal = false;
      unawaited(NativeBridge.tryCall('cancelRealLocation'));
    } else {
      if (realMapCoordinate == null) await locateReal(requestPermission: true);
      final origin = realMapCoordinate;
      if (origin != null) engine.replaceRoute([origin]);
    }
    if (engine.routeSize == 0) {
      message = realLocationError ?? '请先获取真实位置，或在路线中选择一个起点';
      _notify();
      return false;
    }
    engine.traveled = 0;
    engine.fixedMode = true;
    previewSelectedRoute = true;
    saveSettings();
    _notify();
    return startSimulation();
  }

  /// 二段启动第二步：确认起点定位生效后，再次点击开始沿路线移动。
  Future<bool> startRouteAfterPointSimulation() async {
    if (_stopping) return false;
    if (!running) {
      engine.fixedMode = false;
      saveSettings();
      return startSimulation();
    }
    if (!engine.fixedMode) return true;
    // 先把定点阶段（摇杆微调）产生的步数尾段冲刷进 Health Connect，再切换到路线阶段的时间窗。
    await _health.flush(force: true);
    if (!engine.beginRouteFromFixed(_now())) {
      message = engine.lastStopReason ?? '请选择有效路线';
      _notify();
      return false;
    }
    previewSelectedRoute = true;
    message = null;
    _tickCount = 0;
    // 从定点起点切入路线移动时重置步数时间窗起点，避免把起点等待时长算进步频记录区间。
    await _health.resetAnchor(resetWritten: false);
    saveSettings();
    await NativeBridge.tryCall(
      'mockSetRoute',
      _nativeRoutePayload(),
      const Duration(seconds: 3),
    );
    final first = await NativeBridge.mockPush(
      _mockPushPayload(engine.makeLocation()),
    );
    _readPush(first);
    if (first['ok'] != true) {
      message = '${first['error'] ?? '位置输出失败'}';
      engine.stopWithReason(message ?? '位置输出失败');
      await _finishRun();
      return false;
    }
    await _syncOverlayState();
    _notify();
    return true;
  }

  /// 悬浮窗/快捷入口主按钮动作：待机→模拟起点；已模拟起点且有路线→开始路线；移动中→暂停/继续。
  Future<bool> handleOverlayPrimaryAction() async {
    if (starting || _stopping) return false;
    if (!running) {
      return startPointSimulation();
    }
    if (waitingRouteStart) {
      return startRouteAfterPointSimulation();
    }
    pauseOrResume();
    return true;
  }

  /// 后台悬浮窗操作失败时用系统 Toast 说明原因（此时应用界面不在前台，横幅不可见）。
  void _overlayFeedback(bool ok) {
    if (ok || _disposed) return;
    final text = message;
    if (text != null && text.isNotEmpty) {
      unawaited(NativeBridge.tryCall('toast', text));
    }
  }

  Future<bool> _startSafely(int generation) async {
    try {
      return await _startCore(generation);
    } catch (e) {
      final cancelled = generation != _generation || _disposed;
      if (!cancelled) {
        message = _describeError(e);
        engine.stopWithReason(message!);
      } else if (engine.running) {
        engine.stopWithReason('模拟启动已取消');
      }
      _timer?.cancel();
      _timer = null;
      // 启动未完成就失败/取消：复位会话标记，后续停止不应写入 0 秒空记录。
      _lastRunNotified = true;
      _sessionStarted = false;
      await NativeBridge.tryCall('mockStop', null, const Duration(seconds: 3));
      await NativeBridge.tryCall(
        'stopKeepAlive',
        null,
        const Duration(seconds: 3),
      );
      _notify();
      return false;
    }
  }

  Future<bool> _startCore(int generation) async {
    await refreshStatus();
    if (generation != _generation || _disposed) {
      throw StateError('模拟启动已取消');
    }
    if (!fineLocation) {
      message = '请先允许精确定位权限';
      // 原生会等用户在系统授权框做出选择后返回真实结果；授权成功则本次启动直接继续。
      await NativeBridge.tryCall(
        'requestLocationPermission',
        null,
        const Duration(seconds: 20),
      );
      await refreshStatus();
      if (generation != _generation || _disposed) {
        throw StateError('模拟启动已取消');
      }
      if (!fineLocation) {
        message = realLocationError ?? '请先允许精确定位权限';
        _notify();
        return false;
      }
      message = null;
    }
    if (!mockAllowed) {
      message = '请到开发者选项把「WaySpace」设为模拟位置信息应用';
      _notify();
      return false;
    }
    if (!locationEnabled) {
      message = '请先开启系统定位服务';
      _notify();
      return false;
    }
    if (engine.fixedMode && engine.routeSize < 1) {
      message = '请先选择一个定点位置';
      _notify();
      return false;
    }
    if (engine.routeSize < 1) {
      message = '请先创建路线或在路线页选择定位';
      _notify();
      return false;
    }
    if (!engine.fixedMode &&
        (engine.routeSize < 2 || engine.routeLength < 30)) {
      message = '请选择至少 30 米的路线';
      _notify();
      return false;
    }
    _realEpoch++;
    locatingReal = false;
    await NativeBridge.tryCall(
      'cancelRealLocation',
      null,
      const Duration(seconds: 2),
    );
    if (generation != _generation || _disposed) {
      throw StateError('模拟启动已取消');
    }
    final ms = await NativeBridge.mockStart();
    if (generation != _generation || _disposed) {
      throw StateError('模拟启动已取消');
    }
    if (ms['ok'] != true) {
      message = '${ms['error'] ?? '系统拒绝启用模拟定位'}';
      _notify();
      return false;
    }
    Object? keepAliveError;
    try {
      final raw = await NativeBridge.call(
        'startKeepAlive',
        null,
        const Duration(seconds: 6),
      );
      if (raw is Map && raw['ok'] == false) {
        keepAliveError = '${raw['error'] ?? '无法启动前台服务'}';
      } else if (raw == false) {
        keepAliveError = '无法启动前台服务';
      }
    } on TimeoutException {
      keepAliveError = '启动前台服务超时，请重试';
    } catch (e) {
      keepAliveError = e is PlatformException
          ? ((e.message?.trim().isNotEmpty == true)
                ? e.message!.trim()
                : '无法启动前台服务')
          : '无法启动前台服务';
    }
    if (keepAliveError != null) {
      // 前台服务启动失败（含异步 onCreate 失败与后台启动受限）：回滚 TestProvider 与残留服务。
      await NativeBridge.tryCall(
        'stopKeepAlive',
        null,
        const Duration(seconds: 3),
      );
      await NativeBridge.tryCall('mockStop', null, const Duration(seconds: 3));
      message = '$keepAliveError';
      _notify();
      return false;
    }
    if (generation != _generation || _disposed) {
      throw StateError('模拟启动已取消');
    }
    native = {...native, 'activeProviders': ms['providers'] ?? const []};
    if (!engine.start(_now())) {
      await NativeBridge.tryCall('mockStop', null, const Duration(seconds: 3));
      await NativeBridge.tryCall(
        'stopKeepAlive',
        null,
        const Duration(seconds: 3),
      );
      message = engine.lastStopReason ?? '启动失败';
      _notify();
      return false;
    }
    _lastRunNotified = false;
    _sessionStarted = false;
    _tickCount = 0;
    _pendingImmediatePush = false;
    await _health.resetAnchor(resetWritten: true);
    await NativeBridge.tryCall(
      'mockSetRoute',
      _nativeRoutePayload(),
      const Duration(seconds: 3),
    );
    // 首次定位点必须在 startSimulation 返回成功之前送进系统，并携带 prime 标记触发起点强锁定脉冲。
    final first = await NativeBridge.mockPush(
      _mockPushPayload(engine.makeLocation(), prime: true),
    );
    if (generation != _generation || _disposed) {
      throw StateError('模拟启动已取消');
    }
    _readPush(first);
    if (first['ok'] != true) {
      message = '${first['error'] ?? '位置输出失败'}';
      engine.stopWithReason(message ?? '位置输出失败');
      await _finishRun();
      return false;
    }
    _sessionStarted = true;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    await _syncOverlayState();
    message = null;
    _notify();
    return true;
  }

  void _requestImmediatePush() {
    if (!engine.running || _disposed || _resuming || _stopping) return;
    if (_tickBusy) {
      _pendingImmediatePush = true;
    } else {
      unawaited(_tick());
    }
  }

  Future<void> _tick() async {
    if (!engine.running || _tickBusy || _disposed || _resuming || _stopping) {
      return;
    }
    _tickBusy = true;
    final generation = _generation;
    try {
      final totalBefore = engine.totalDistance;
      engine.tick(_now());
      final loc = engine.makeLocation();
      final res = await NativeBridge.mockPush(_mockPushPayload(loc));
      // 切回前台对账/停止收尾期间到达的 tick 结果作废（原生会保留未消费的后台推进）。
      if (generation != _generation || _disposed || _resuming || _stopping) {
        return;
      }
      _readPush(res);
      if (res['ok'] != true) {
        message = '${res['error'] ?? '模拟定位中断'}';
        engine.stopWithReason(message ?? '模拟定位中断');
      } else {
        // 原生后台已推进而 Dart 本次推送落后时，mockPush 会保留原生进度并回传增量；
        // 这里把增量同步进引擎，避免轨迹回跳、圈数丢失或重复推进。
        final advanced = (res['advanced'] as num?)?.toDouble() ?? 0.0;
        if (advanced > 0.5 && engine.running) {
          final tickedDistance = math.max(
            0.0,
            engine.totalDistance - totalBefore,
          );
          final extra = math.max(0.0, advanced - tickedDistance);
          if (extra > 0.5) {
            engine.syncFromBackground(
              traveledMeters:
                  (res['traveled'] as num?)?.toDouble() ?? engine.traveled,
              reversingState: res['reversing'] == true,
              completedLaps: (res['laps'] as num?)?.toInt() ?? engine.laps,
              addedDistance: extra,
              now: _now(),
            );
          }
        }
      }
      motion.tick(
        .25,
        engine.effectiveCadence(),
        speed: engine.currentEffectiveSpeed(),
      );
      final acc = motion.acceleration;
      final mag = motion.enabled
          ? math.sqrt(acc[0] * acc[0] + acc[1] * acc[1] + acc[2] * acc[2])
          : 0.0;
      sensorWaveSamples.add(mag);
      if (sensorWaveSamples.length > 40) {
        sensorWaveSamples.removeRange(0, sensorWaveSamples.length - 40);
      }
      sensorWaveRevision++;
      _tickCount++;
      if (_tickCount % 4 == 0) _publishStepBridge();
      if (!engine.running) await _finishRun();
      // 4 次/秒的 tick 不再每次都通知全树；界面时间、进度按秒刷新即可。
      if (_tickCount % 4 == 0) _notify();
    } catch (e) {
      if (generation != _generation || _disposed) return;
      message = e is TimeoutException ? '定位输出超时，已停止模拟' : '系统定位输出失败，请重试';
      engine.stopWithReason(message!);
      await _finishRun();
    } finally {
      _tickBusy = false;
      if (_pendingImmediatePush && engine.running && !_disposed) {
        _pendingImmediatePush = false;
        unawaited(_tick());
      }
    }
  }

  void pauseOrResume() {
    if (!running || _stopping || _resuming) return;
    engine.togglePause(_now());
    unawaited(_syncOverlayState());
    if (engine.userPaused) {
      // 暂停前立刻把已产生的步数冲刷入库，避免暂停时段被拉长算进下一条步频记录。
      unawaited(_health.flush(force: true));
    } else {
      // 锚点重置排在暂停冲刷之后执行，避免快速“暂停→继续”抢先覆盖尚未写入的尾段。
      unawaited(_health.resetAnchor(resetWritten: false));
    }
    // 立即同步暂停状态到步频桥，避免目标应用在暂停后继续收到模拟步态。
    _publishStepBridge();
    // Publish speed=0 immediately instead of waiting for the next timer tick.
    _requestImmediatePush();
    _notify();
  }

  void _readPush(Map<String, dynamic> data) {
    native = {
      ...native,
      'mockActive': data['ok'] == true,
      'lastReadback': data['readback'],
      'lastReadbackSpeed': data['speed'],
      'lastReadbackHasSpeed': data['hasSpeed'],
      'lastDelivered': data['delivered'],
      'lastReadbackAltitude': data['altitude'],
    };
  }

  Future<void> stopSimulation() async {
    if (_stopping) return;
    _stopping = true;
    _generation++;
    _pendingImmediatePush = false;
    _timer?.cancel();
    _timer = null;
    try {
      final wasRunning = engine.running;
      if (wasRunning && !engine.fixedMode && !engine.userPaused) {
        // 悬浮窗后台停止前先同步原生后台服务推进的距离与步数，避免丢失后台步数。
        final prog = await NativeBridge.tryCall(
          'mockRouteProgress',
          null,
          const Duration(seconds: 3),
        );
        if (!_disposed && prog is Map) {
          final advanced = (prog['advanced'] as num?)?.toDouble() ?? 0.0;
          if (advanced > 0.5) {
            engine.syncFromBackground(
              traveledMeters:
                  (prog['traveled'] as num?)?.toDouble() ?? engine.traveled,
              reversingState: prog['reversing'] == true,
              completedLaps: (prog['laps'] as num?)?.toInt() ?? engine.laps,
              addedDistance: advanced,
              now: _now(),
            );
          }
        }
      }
      if (engine.running) engine.stop();
      if (wasRunning || !_lastRunNotified) {
        await _finishRun();
      } else if (native['mockActive'] == true) {
        await NativeBridge.tryCall(
          'mockStop',
          null,
          const Duration(seconds: 3),
        );
        await NativeBridge.tryCall(
          'stopKeepAlive',
          null,
          const Duration(seconds: 3),
        );
        await refreshStatus();
        _notify();
      }
    } finally {
      _stopping = false;
      _notify();
    }
  }

  Future<void> _finishRun() async {
    if (_lastRunNotified) return;
    _lastRunNotified = true;
    _pendingImmediatePush = false;
    _timer?.cancel();
    _timer = null;
    previewSelectedRoute = false;
    await NativeBridge.tryCall('mockStop', null, const Duration(seconds: 3));
    await NativeBridge.tryCall(
      'stopKeepAlive',
      null,
      const Duration(seconds: 3),
    );
    final hadSession = _sessionStarted;
    _sessionStarted = false;
    // 首次定位尚未成功输出就失败的启动不写入 0 米 0 秒的空运行记录。
    if (hadSession && engine.startDate > 0) {
      _records.add(
        RunRecord(
          id: engine.startDate,
          endedAt: DateTime.now().millisecondsSinceEpoch,
          routeName: currentRouteName,
          distance: engine.totalDistance,
          steps: engine.totalStepsIntValue(),
          laps: engine.laps,
          duration: engine.elapsedMillis ~/ 1000,
          reason: engine.lastStopReason ?? '停止',
          activityMode: engine.activityMode,
        ),
      );
    }
    await refreshStatus();
    // 结束前把尚未落盘的尾段步数刷新进 Health Connect，再重置会话计数。
    await _health.finishRun();
    _lastStepBridge = '';
    unawaited(
      NativeBridge.tryCall('stepBridgeUpdate', {
        'steps': engine.totalStepsIntValue(),
        'cadence': 0.0,
        'distance': engine.totalDistance,
        'running': false,
      }),
    );
    await NativeBridge.tryCall('overlayState', {
      'paused': false,
      'waitingRoute': false,
    }, const Duration(seconds: 3));
    if (autoLocate && !_disposed) unawaited(locateReal());
    _notify();
  }

  void deleteRecord(int id) {
    _records.remove(id);
    _notify();
  }

  void clearRecords() {
    _records.clear();
    _notify();
  }

  RunSummary get runSummary => _records.summary;

  /// 导出安全转义的 CSV 文本（遵循 RFC-4180 并中和电子表格公式注入）。
  String exportRecordsCsv() => _records.exportCsv();

  // ===================== summaries =====================

  // ===================== NFC 卡片 =====================

  NfcCard? get nfcHceCard => _nfc.byId(nfcHceCardId);

  void _saveNfcCards() => _nfc.save();

  void _handleNfcTag(dynamic args) {
    try {
      final a = Map<String, dynamic>.from(args as Map);
      final bytes = (a['bytes'] as List)
          .map((e) => (e as num).toInt())
          .toList();
      nfcLastRead = NfcReadResult(
        bytes: bytes,
        records: NdefCodec.decode(Uint8List.fromList(bytes)),
        uid: '${a['uid'] ?? ''}',
        tech: '${a['tech'] ?? ''}',
      );
      nfcError = '';
    } catch (_) {
      nfcLastRead = null;
      nfcError = 'NFC 内容无法解码，请更换标签或重试';
    }
    nfcReadSeq++;
    _notify();
  }

  Future<bool> nfcStartReader({bool compat = false}) async {
    try {
      final r = await NativeBridge.call('nfcStartReader', {
        'compat': compat,
      }, const Duration(seconds: 4));
      if (_disposed) return false;
      if (r == true) {
        // 进入读卡模式时原生会注销 HCE 首选服务；同时开启新的读卡会话，
        // 只接受本次会话内的标签/错误回调。
        _nfcReaderActive = true;
        nfcLastRead = null;
        nfcError = '';
        native = {...native, 'hcePreferred': false};
        _notify();
        return true;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<void> nfcStopReader() async {
    // 先结束读卡会话，确保与 nfcStopReader 调用并发的迟到标签回调被丢弃。
    _nfcReaderActive = false;
    await NativeBridge.tryCall(
      'nfcStopReader',
      null,
      const Duration(seconds: 3),
    );
    if (hceActive || nfcHceCardId != null) await refreshStatus();
  }

  Future<Map<String, dynamic>> nfcWriteTag({
    required String content,
    required bool uriMode,
  }) async {
    if (!hasNfc) {
      return {'ok': false, 'error': '此设备没有 NFC 硬件'};
    }
    if (!nfcOn) {
      return {'ok': false, 'error': '请先在系统设置中开启 NFC'};
    }
    try {
      final text = content.trim();
      if (text.isEmpty) return {'ok': false, 'error': '写入内容不能为空'};
      final bytes = uriMode ? NdefCodec.uri(text) : NdefCodec.text(text);
      if (bytes.isEmpty || bytes.length > 4096) {
        return {'ok': false, 'error': '标签内容需在 1～4096 字节之间'};
      }
      final r = await NativeBridge.call(
        'nfcPrepareWrite',
        bytes,
        const Duration(seconds: 4),
      );
      if (r is Map && r['ok'] == true) {
        nfcWriting = true;
        nfcWriteStatus = '等待标签贴近手机背面…';
        _notify();
        return {'ok': true};
      }
      final err = r is Map ? '${r['error'] ?? '无法进入写入模式'}' : '无法进入写入模式';
      nfcWriteStatus = err;
      _notify();
      return {'ok': false, 'error': err};
    } catch (e) {
      final err = e.toString().replaceFirst('Invalid argument(s): ', '');
      nfcWriteStatus = err;
      _notify();
      return {'ok': false, 'error': err};
    }
  }

  Future<void> nfcCancelWrite() async {
    nfcWriting = false;
    nfcWriteStatus = '已取消写入';
    await NativeBridge.tryCall(
      'nfcCancelWrite',
      null,
      const Duration(seconds: 3),
    );
    _notify();
  }

  NfcCard addNfcCard({
    required String name,
    required List<int> bytes,
    required List<NdefRecordView> records,
    String uid = '',
    String tech = '',
  }) {
    final card = _nfc.add(
      name: name,
      bytes: bytes,
      records: records,
      uid: uid,
      tech: tech,
    );
    _notify();
    return card;
  }

  void renameNfcCard(String id, String name) {
    _nfc.rename(id, name);
    _notify();
  }

  /// 删除已保存卡片。若该卡片正在手机模拟，先确认真实停止成功再删除；
  /// 停止失败时保留卡片与模拟状态并返回 false，避免出现“卡片已删但原生仍在模拟”的孤儿状态。
  Future<bool> deleteNfcCard(String id) async {
    // 切换进行中删除卡片可能让原生随后启用一张已被删除的卡片，形成孤儿状态。
    if (_hceBusy) return false;
    final nativeActive = hceActive;
    final nativeCardId = hceNativeCardId;
    // Dart 关联缺失（如刷新失败/旧版原生无 cardId）时，只要原生可能正在模拟该卡片，就先停止并确认真实结果。
    final needStop =
        nfcHceCardId == id ||
        (nativeActive && (nativeCardId == id || nativeCardId.isEmpty));
    if (needStop) {
      final res = await setNfcHceCard(null);
      if (res['ok'] != true || nfcHceCardId != null || hceActive) return false;
    }
    _nfc.remove(id);
    _notify();
    return true;
  }

  Map<String, dynamic> _hceStateError(String error) => {
    'ok': false,
    'error': error,
    'active': hceActive,
    'cardId': hceNativeCardId,
    'preferred': hcePreferred,
  };

  /// 用原生返回的真实快照（active / cardId / preferred）同步 Dart 状态与持久化，
  /// 失败回滚、停止失败或状态不明时都不会保留错误的“模拟中”卡片。
  Map<String, dynamic> _applyHceResult(
    Map<String, dynamic> m, {
    NfcCard? requestedCard,
  }) {
    final ok = m['ok'] == true;
    final hasState = m.containsKey('active');
    final requestedId = requestedCard?.id ?? '';
    final bool nativeActive;
    final String nativeCardId;
    if (hasState) {
      nativeActive = m['active'] == true;
      nativeCardId = '${m['cardId'] ?? ''}';
    } else {
      // 兼容旧版原生或测试桩：仅返回 ok 时按请求推断（启用成功=激活，停止成功=未激活）。
      nativeActive = ok && requestedCard != null;
      nativeCardId = nativeActive ? requestedId : '';
    }
    final resolved = nativeActive
        ? (nativeCardId.isNotEmpty ? nativeCardId : requestedId)
        : '';
    final matched = resolved.isNotEmpty && _nfc.byId(resolved) != null;
    nfcHceCardId = matched ? resolved : null;
    // native 侧的真实启用状态不因“卡片是否还在 Dart 列表中”而改写：
    // 原生仍在模拟未知卡片时 hceActive 必须保持 true，交由对账/重试关闭。
    native = {
      ...native,
      'hceActive': nativeActive,
      'hceCardId': nativeActive ? resolved : '',
      'hcePreferred': nativeActive && (m['preferred'] != false),
    };
    // 原生声称成功但快照与请求不一致（例如要求启用却得到未启用，或返回了别的卡片）时，不允许假成功。
    final idMismatch =
        requestedCard != null &&
        nativeCardId.isNotEmpty &&
        nativeCardId != requestedCard.id;
    if (ok &&
        hasState &&
        (nativeActive != (requestedCard != null) || idMismatch)) {
      m['ok'] = false;
      m['error'] ??= '手机模拟状态未确认，请重试';
    }
    _saveNfcCards();
    _notify();
    return m;
  }

  /// 启动/回到前台时对账：Dart 保存的模拟卡片与原生快照互相校正。
  /// 清理孤立的原生模拟状态时必须等待原生返回真实快照，失败/超时不能把界面改成“已关闭”。
  Future<void> _reconcileHce() async {
    if (_disposed || _hceBusy) return;
    final snap = native;
    // 状态查询失败/超时或旧版原生未返回 HCE 字段时快照未知：不得据此清空 Dart 侧关联。
    if (!snap.containsKey('hceActive')) return;
    final nativeActive = snap['hceActive'] == true;
    final nativeCardId = '${snap['hceCardId'] ?? ''}';
    final savedId = nfcHceCardId;
    final savedCard = savedId == null ? null : _nfc.byId(savedId);
    if (nativeActive &&
        nativeCardId.isNotEmpty &&
        _nfc.byId(nativeCardId) != null) {
      // 原生快照有效：以原生为准。
      if (nfcHceCardId != nativeCardId) {
        nfcHceCardId = nativeCardId;
        _saveNfcCards();
        _notify();
      }
      return;
    }
    if (nativeActive && nativeCardId.isEmpty && savedCard != null) {
      // 旧版本原生只保存了内容没有 cardId：用 Dart 侧卡片补齐关联并核对内容。
      await setNfcHceCard(savedCard);
      return;
    }
    // 原生未启用、内容损坏或找不到对应卡片：清理 Dart 侧的“模拟中”并等待原生关闭结果。
    if (nativeActive) {
      _hceBusy = true;
      Map<String, dynamic>? result;
      String? failure;
      try {
        final r = await NativeBridge.call(
          'nfcSetHce',
          null,
          const Duration(seconds: 6),
        );
        if (_disposed) return;
        if (r is Map) {
          result = Map<String, dynamic>.from(r);
        } else {
          failure = '手机模拟关闭未确认，请重试';
        }
      } on TimeoutException {
        failure = '关闭残留手机模拟超时，请重试';
      } on PlatformException catch (e) {
        final m = e.message?.trim() ?? '';
        failure = m.isNotEmpty ? m : '关闭残留手机模拟失败，请重试';
      } catch (e) {
        failure = _friendlyErrorText(e.toString());
      } finally {
        _hceBusy = false;
      }
      if (_disposed) return;
      if (result != null) {
        // 以原生返回的真实快照同步：关闭成功才会把 Dart 状态清为未启用；
        // 关闭失败（原生仍在模拟）时保留真实的 active/cardId，绝不假关闭。
        final res = _applyHceResult(result, requestedCard: null);
        if (res['ok'] != true && res['active'] == true) {
          message = '无法关闭残留的手机模拟：${res['error'] ?? '请重试'}';
          _notify();
        }
        return;
      }
      // 没有拿到原生快照：重新查询原生状态，不单方面把界面标成已关闭。
      await refreshStatus();
      if (_disposed) return;
      message = failure ?? '手机模拟状态未确认，请重试';
      _notify();
      return;
    }
    // 原生未启用：清除 Dart 侧残留的 HCE 关联。
    if (nfcHceCardId != null) {
      nfcHceCardId = null;
      _saveNfcCards();
      _notify();
    }
  }

  /// 运行已保存 NFC 卡片的自动动作（系统 NFC 直达 → 原始链接 / 深链 → 应用首页兜底），
  /// 同时把原始 NDEF 字节交给原生端，供 ACTION_NDEF_DISCOVERED 携带 EXTRA_NDEF_MESSAGES。
  Future<Map<String, dynamic>> runNfcCard(NfcCard card) async {
    final actions = card.autoActions;
    if (actions.isEmpty) return {'ok': 0, 'notes': <String>[]};
    try {
      final r = await NativeBridge.call('nfcRunActions', {
        'actions': actions,
        'bytes': card.bytes,
      }, const Duration(seconds: 12));
      return r is Map
          ? Map<String, dynamic>.from(r)
          : {'ok': 0, 'notes': <String>[]};
    } catch (e) {
      final message = e is TimeoutException
          ? '打开卡片对应的应用超时，请重试'
          : e is PlatformException
          ? (e.message?.trim().isNotEmpty == true
                ? e.message!.trim()
                : '无法打开卡片对应的应用')
          : _friendlyErrorText(e.toString());
      return {
        'ok': 0,
        'notes': <String>[message],
      };
    }
  }

  Future<Map<String, dynamic>> setNfcHceCard(NfcCard? card) async {
    if (_hceBusy) return _hceStateError('正在切换手机模拟，请稍候');
    if (card != null) {
      if (card.bytes.isEmpty) return _hceStateError('卡片内容为空，无法用于手机模拟');
      if (card.bytes.length > 8190) {
        return _hceStateError('卡片内容超过手机模拟容量（8190 字节）');
      }
    }
    _hceBusy = true;
    try {
      final r = await NativeBridge.call(
        'nfcSetHce',
        card == null ? null : {'bytes': card.bytes, 'cardId': card.id},
        const Duration(seconds: 6),
      );
      if (card != null && r is Map) {
        // 原生启用 HCE 会关闭读卡模式：结束本端读卡会话，丢弃在途的迟到标签回调。
        _nfcReaderActive = false;
      }
      if (r is! Map) {
        // 没有拿到原生快照时不猜测结果：刷新真实状态并据此同步 Dart 关联。
        return await _hceErrorAfterRefresh('手机模拟未响应，请重试');
      }
      return _applyHceResult(Map<String, dynamic>.from(r), requestedCard: card);
    } on TimeoutException {
      return await _hceErrorAfterRefresh('切换手机模拟超时，请重试');
    } catch (e) {
      final message = e is PlatformException
          ? (e.message?.trim().isNotEmpty == true
                ? e.message!.trim()
                : '操作失败，请重试')
          : _friendlyErrorText(e.toString());
      return await _hceErrorAfterRefresh(message);
    } finally {
      _hceBusy = false;
    }
  }

  /// 原生调用超时/异常后刷新真实状态，并据最新快照同步 Dart 关联（不猜测成功或失败）。
  Future<Map<String, dynamic>> _hceErrorAfterRefresh(String error) async {
    final fresh = await refreshStatus();
    if (_disposed) return _hceStateError(error);
    if (fresh && native.containsKey('hceActive')) {
      final active = native['hceActive'] == true;
      final id = hceNativeCardId;
      final matched = active && id.isNotEmpty && _nfc.byId(id) != null;
      final next = matched ? id : null;
      if (nfcHceCardId != next) {
        nfcHceCardId = next;
        _saveNfcCards();
        _notify();
      }
    }
    return _hceStateError(error);
  }

  /// 打开系统 NFC 设置页（用于确认 NFC 开关与系统级卡模拟选项）。
  Future<bool> openNfcSettings() async {
    final ok = await NativeBridge.tryCall(
      'openNfcSettings',
      null,
      const Duration(seconds: 4),
    );
    return ok != null;
  }

  void setHealthWrite(bool value) => _health.setWrite(value);

  Future<Map<String, dynamic>> requestHealthPermission() async {
    _health.markPermissionRequested();
    final raw = await NativeBridge.tryCall(
      'healthRequestPermission',
      null,
      const Duration(seconds: 20),
    );
    await refreshStatus();
    await refreshHealthState();
    if (raw is Map) return Map<String, dynamic>.from(raw);
    return {'ok': raw == true};
  }

  /// 写入一条 10 步测试记录（含步频），用于验证 Health Connect 通道已真正打通。
  Future<Map<String, dynamic>> testHealthWrite() => _health.testWrite();

  /// 对外共享的步频快照：暂停或静止（含定点/起点等待）时不输出步频，
  /// 避免目标应用在暂停后仍收到模拟步态；摇杆移动或路线运行时按实际步频输出。
  ({int steps, double cadence, double distance, bool running})
  get stepBridgeSnapshot {
    final active = engine.running && !engine.userPaused;
    final moving = active && engine.currentEffectiveSpeed() > 0.05;
    return (
      steps: engine.totalStepsIntValue(),
      cadence: moving ? engine.effectiveCadence() : 0.0,
      distance: engine.totalDistance,
      running: active,
    );
  }

  String _lastStepBridge = '';

  void _publishStepBridge() {
    final snap = stepBridgeSnapshot;
    final key =
        '${snap.steps}|${snap.cadence.toStringAsFixed(2)}|${snap.distance.toStringAsFixed(2)}|${snap.running}';
    if (key != _lastStepBridge) {
      _lastStepBridge = key;
      unawaited(
        NativeBridge.tryCall('stepBridgeUpdate', {
          'steps': snap.steps,
          'cadence': snap.cadence,
          'distance': snap.distance,
          'running': snap.running,
        }),
      );
    }
    unawaited(_health.flush(force: false));
  }

  String get statusLabel {
    if (backgroundMockRunning) return '后台模拟运行中 · 可直接停止';
    final hint = displayMessage;
    if (hint != null && !engine.running) {
      return hint;
    }
    if (starting) return '正在启动模拟定位…';
    if (engine.running && engine.userPaused) return '已暂停 · 位置保持不动';
    if (waitingRouteStart) return '已在起点模拟定位 · 再次点击开始路线';
    if (engine.running && engine.fixedMode) return '定点模拟运行中 · 位置保持不动';
    if (engine.running) {
      if (engine.closedRoute) {
        return '${engine.activityTitle}定位运行中 · ${engine.laps} 圈';
      }
      if (engine.roundTrip) {
        return '往返模拟运行中 · ${engine.reversing ? '返程' : '去程'} · ${engine.laps} 趟';
      }
      return '${engine.activityTitle}单程模拟运行中';
    }
    if (!fineLocation || !mockAllowed) return '完成权限设置，即可开始';
    if (engine.routeSize < 1) return '准备就绪 · 请先创建路线';
    final stop = engine.lastStopReason;
    if (stop != null && stop.isNotEmpty) return '已停止 · $stop';
    return '准备就绪 · 可以开始模拟';
  }

  double get routeLength => engine.routeLength;
  String get formattedCoordinate {
    if (!showingTarget && realLocation != null) {
      final p = realLocation!;
      return '真实位置 · WGS-84 ${p.lat.toStringAsFixed(6)}, ${p.lng.toStringAsFixed(6)}';
    }
    if (engine.routeSize == 0) return '尚未选择模拟位置';
    final w = Geo.mapToSystem(engine.currentCoordinate());
    return 'WGS-84 ${w.lat.toStringAsFixed(6)}, ${w.lng.toStringAsFixed(6)}';
  }

  String durationText(int seconds) => Formats.duration(seconds);

  static String fmtDistance(double d) => Formats.distance(d);
  static String fmtSpeedKmh(double speed) => Formats.speedKmh(speed);
  static String fmtEta(int? seconds) => Formats.eta(seconds);
  static String fmtPace(double speed) => Formats.pace(speed);
  static double clampNum(double v, double lo, double hi) =>
      Formats.clamp(v, lo, hi);

  @override
  void dispose() {
    _disposed = true;
    _realEpoch++;
    _generation++;
    _timer?.cancel();
    NativeBridge.onEvent = null;
    _health.dispose();
    maps.dispose();
    super.dispose();
  }
}
