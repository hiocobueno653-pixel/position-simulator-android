import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/engine.dart';
import '../core/geo.dart';
import '../core/models.dart';
import '../core/motion_sim.dart';
import '../core/nfc_card.dart';
import '../core/route_geometry.dart';
import '../platform/amap.dart';
import '../platform/elevation.dart';
import '../platform/native_bridge.dart';

/// 全局应用状态：Dart 引擎 + 路线库 + 记录 + 与 Android 平台桥的状态。
class AppState extends ChangeNotifier {
  AppState({this.autoLocate = true});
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
  final AmapSettings maps = AmapSettings();
  final ElevationService elevation = ElevationService();
  bool elevationConsent = false;
  String appVersion = '6.1.3';
  final MotionSimulator motion = MotionSimulator();
  final List<double> sensorWaveSamples = <double>[];
  int sensorWaveRevision = 0;
  SharedPreferences? _prefs;
  String? _lastSavedConfig;
  String? _lastSavedRoute;

  List<SavedRoute> routes = [];
  String selectedId = '';
  List<RunRecord> records = [];
  Map<String, dynamic> native = {};

  bool initialized = false;
  String? message;
  Timer? _timer;
  int _tickCount = 0;
  bool _lastRunNotified = true;
  bool _tickBusy = false;
  bool _pendingImmediatePush = false;
  Future<bool>? _startTask;
  int _generation = 0;
  bool _savedMotionEnabled = false;
  int _savedMotionProfile = 0;

  /// 最近一次切换路线/定位时的空间跳跃距离（米），供冷却提示参考。
  double? lastJumpDistanceMeters;

  /// 辅助功能、触感与 Prism 外观主题偏好。
  bool reduceTransparency = false;
  bool hapticFeedback = true;
  int themeModeIndex = 0; // 0: system, 1: light, 2: dark
  int colorStyleIndex = 0; // 0: vivid, 1: tinted, 2: soft, 3: monochrome
  int seedColorValue = 0xFF007AFF;
  bool pureBlackDark = false;
  bool ultraGlass = false;
  bool fixedNavBar = false; // 底栏：false 悬浮 / true 固定
  int tabTransitionIndex = 0; // 选项卡动画：0 淡入 / 1 滑动
  int textScaleMode = 0; // 文本缩放：0 跟随系统 / 1 自定义
  double textScaleValue = 1.0; // 自定义文本缩放 0.8 - 1.4
  int updateChannelIndex = 0; // 更新渠道：0 正式版 / 1 测试版
  int _lastRouteId = 0;
  int _lastNfcCardId = 0;

  /// NFC 卡片：读到的 NDEF 内容保存下来，点击即可自动运行（网址／应用跳转）。
  List<NfcCard> nfcCards = [];
  String? nfcHceCardId; // 正在被用手机模拟（HCE）的卡片 id
  bool _hceBusy = false; // HCE 切换进行中，防止并发/重复点击
  NfcReadResult? nfcLastRead;
  int nfcReadSeq = 0;
  String nfcError = '';
  bool nfcWriting = false;
  String nfcWriteStatus = '';

  /// 是否把模拟步数与步频写入 Health Connect（其他应用可读）。
  bool healthWrite = false;
  bool _healthWriteConfigured = false;
  bool _healthAutoEnablePending = false;
  int healthStatus = 1; // Health Connect SDK 状态：1 不可用 2 需更新 3 可用
  bool healthGranted = false;
  int healthWrittenSteps = 0;
  String? healthLastError;
  int _healthLastMs = 0;
  int _healthLastSteps = 0;
  bool _healthWriting = false;
  int _healthSession = 0;
  final List<({int steps, int startMs, int endMs, double cadence})>
  _pendingHealthSegments = [];

  int get healthPendingSteps =>
      _pendingHealthSegments.fold(0, (sum, seg) => sum + seg.steps);

  // ---- persistence keys ----
  static const _kRoutes = 'position_simulator.routes.v1';
  static const _kSelected = 'position_simulator.selected.v1';
  static const _kRecords = 'position_simulator.records.v1';
  static const _kConfig = 'position_simulator.config.v1';
  static const _kRoute = 'position_simulator.route.v1';
  static const _kMotionEnabled = 'position_simulator.motion.enabled';
  static const _kMotionProfile = 'position_simulator.motion.profile';
  static const _kReduceTransparency =
      'position_simulator.ui.reduceTransparency';
  static const _kHapticFeedback = 'position_simulator.ui.hapticFeedback';
  static const _kThemeMode = 'position_simulator.ui.themeMode';
  static const _kColorStyle = 'position_simulator.ui.colorStyle';
  static const _kSeedColor = 'position_simulator.ui.seedColor';
  static const _kPureBlackDark = 'position_simulator.ui.pureBlackDark';
  static const _kUltraGlass = 'position_simulator.ui.ultraGlass';
  static const _kFixedNavBar = 'position_simulator.ui.fixedNavBar';
  static const _kTabTransition = 'position_simulator.ui.tabTransition';
  static const _kTextScaleMode = 'position_simulator.ui.textScaleMode';
  static const _kTextScaleValue = 'position_simulator.ui.textScaleValue';
  static const _kUpdateChannel = 'position_simulator.ui.updateChannel';
  static const _kNfcCards = 'position_simulator.nfc.cards.v1';
  static const _kNfcHceCard = 'position_simulator.nfc.hceCard.v1';
  static const _kHealthWrite = 'position_simulator.health.writeSteps';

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
      if (method == 'nfcTag') _handleNfcTag(args);
      if (method == 'nfcError') {
        // 错误时清空上一次成功读取的缓存，避免界面把旧标签内容当作本次结果再次弹出保存框。
        nfcLastRead = null;
        nfcError = '${args ?? 'NFC 读取失败'}';
        nfcReadSeq++;
        _notify();
      }
      if (method == 'nfcWriteResult' && args is Map) {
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
      unawaited(_retryPendingHealthSegments());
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

  Future<void> locateReal({bool requestPermission = false}) async {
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
    try {
      final rawRoutes = p.getString(_kRoutes);
      if (rawRoutes != null && rawRoutes.isNotEmpty) {
        final decoded = jsonDecode(rawRoutes);
        if (decoded is List) {
          final restored = <SavedRoute>[];
          for (final item in decoded) {
            if (item is! Map) continue;
            try {
              final r = SavedRoute.fromJson(Map<String, dynamic>.from(item));
              if (r.id.isNotEmpty && r.points.isNotEmpty) {
                validateRoute(r.points);
                restored.add(r);
              }
            } catch (_) {
              // 仅跳过损坏的单条路线
            }
          }
          routes = restored;
        }
      }
    } catch (_) {}

    try {
      final savedSel = p.getString(_kSelected) ?? '';
      selectedId = routes.any((r) => r.id == savedSel) ? savedSel : '';
    } catch (_) {
      selectedId = '';
    }

    try {
      final rawRecords = p.getString(_kRecords);
      if (rawRecords != null && rawRecords.isNotEmpty) {
        final decoded = jsonDecode(rawRecords);
        if (decoded is List) {
          final restored = <RunRecord>[];
          for (final item in decoded) {
            if (item is! Map) continue;
            try {
              restored.add(RunRecord.fromJson(Map<String, dynamic>.from(item)));
            } catch (_) {
              // 仅跳过损坏的单条记录
            }
          }
          records = restored;
        }
      }
    } catch (_) {}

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
      motion.profile = (p.getInt(_kMotionProfile) ?? 0).clamp(0, 3);
      _savedMotionEnabled = motion.enabled;
      _savedMotionProfile = motion.profile;
      reduceTransparency = p.getBool(_kReduceTransparency) ?? false;
      hapticFeedback = p.getBool(_kHapticFeedback) ?? true;
      themeModeIndex = (p.getInt(_kThemeMode) ?? 0).clamp(0, 2);
      colorStyleIndex = (p.getInt(_kColorStyle) ?? 0).clamp(0, 3);
      seedColorValue = p.getInt(_kSeedColor) ?? 0xFF007AFF;
      pureBlackDark = p.getBool(_kPureBlackDark) ?? false;
      ultraGlass = p.getBool(_kUltraGlass) ?? false;
      fixedNavBar = p.getBool(_kFixedNavBar) ?? false;
      tabTransitionIndex = (p.getInt(_kTabTransition) ?? 0).clamp(0, 1);
      textScaleMode = (p.getInt(_kTextScaleMode) ?? 0).clamp(0, 1);
      textScaleValue = (p.getDouble(_kTextScaleValue) ?? 1.0).clamp(0.8, 1.4);
      updateChannelIndex = (p.getInt(_kUpdateChannel) ?? 0).clamp(0, 1);
    } catch (_) {}

    try {
      final rawNfc = p.getString(_kNfcCards);
      if (rawNfc != null && rawNfc.isNotEmpty) {
        final decoded = jsonDecode(rawNfc);
        if (decoded is List) {
          final restored = <NfcCard>[];
          for (final item in decoded) {
            if (item is! Map) continue;
            final c = NfcCard.fromJson(Map<String, dynamic>.from(item));
            if (c != null && c.id.isNotEmpty) restored.add(c);
          }
          nfcCards = restored;
        }
      }
    } catch (_) {}

    try {
      final hid = p.getString(_kNfcHceCard);
      nfcHceCardId = nfcCards.any((c) => c.id == hid) ? hid : null;
    } catch (_) {}

    try {
      _healthWriteConfigured = p.containsKey(_kHealthWrite);
      healthWrite = p.getBool(_kHealthWrite) ?? false;
    } catch (_) {}
  }

  Future<void> refreshStatus() async {
    try {
      final result = await NativeBridge.getStatus();
      if (_disposed) return;
      native = result;
      _notify();
    } catch (_) {}
    unawaited(refreshHealthState());
  }

  Future<void> refreshHealthState() async {
    try {
      final r = await NativeBridge.tryCall(
        'healthState',
        null,
        const Duration(seconds: 6),
      );
      if (_disposed || r is! Map) return;
      healthStatus = (r['status'] as num?)?.toInt() ?? 1;
      healthGranted = r['granted'] == true;
      // 用户完成 Health Connect 授权后自动开启写入开关，避免“已授权但开关仍关闭”导致一步不写。
      if (healthGranted &&
          !healthWrite &&
          (!_healthWriteConfigured || _healthAutoEnablePending)) {
        healthWrite = true;
        _healthWriteConfigured = true;
        _healthAutoEnablePending = false;
        _prefs?.setBool(_kHealthWrite, true);
      }
      if (healthGranted) {
        if (healthLastError != null &&
            healthLastError!.contains('权限')) {
          healthLastError = null;
        }
        if (_pendingHealthSegments.isNotEmpty) {
          unawaited(_retryPendingHealthSegments());
        }
      }
      _notify();
    } catch (_) {}
  }

  Future<void> callNative(String method) async {
    try {
      await NativeBridge.call(method, null, const Duration(seconds: 6));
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

  void setReduceTransparency(bool value) {
    if (reduceTransparency == value) return;
    reduceTransparency = value;
    _prefs?.setBool(_kReduceTransparency, value);
    _notify();
  }

  void setHapticFeedback(bool value) {
    if (hapticFeedback == value) return;
    hapticFeedback = value;
    _prefs?.setBool(_kHapticFeedback, value);
    _notify();
  }

  void setThemeModeIndex(int value) {
    final next = value.clamp(0, 2);
    if (themeModeIndex == next) return;
    themeModeIndex = next;
    _prefs?.setInt(_kThemeMode, next);
    _notify();
  }

  void setColorStyleIndex(int value) {
    final next = value.clamp(0, 3);
    if (colorStyleIndex == next) return;
    colorStyleIndex = next;
    _prefs?.setInt(_kColorStyle, next);
    _notify();
  }

  void setSeedColorValue(int value) {
    if (seedColorValue == value) return;
    seedColorValue = value;
    _prefs?.setInt(_kSeedColor, value);
    _notify();
  }

  void setPureBlackDark(bool value) {
    if (pureBlackDark == value) return;
    pureBlackDark = value;
    _prefs?.setBool(_kPureBlackDark, value);
    _notify();
  }

  /// 液态玻璃档位：0 无（纯色浮层）/ 1 标准 / 2 极致。
  int get glassLevel => reduceTransparency ? 0 : (ultraGlass ? 2 : 1);

  void setGlassLevel(int level) {
    final next = level.clamp(0, 2);
    final nextReduce = next == 0;
    final nextUltra = next == 2;
    if (reduceTransparency == nextReduce && ultraGlass == nextUltra) return;
    reduceTransparency = nextReduce;
    ultraGlass = nextUltra;
    _prefs?.setBool(_kReduceTransparency, nextReduce);
    _prefs?.setBool(_kUltraGlass, nextUltra);
    _notify();
  }

  void setFixedNavBar(bool value) {
    if (fixedNavBar == value) return;
    fixedNavBar = value;
    _prefs?.setBool(_kFixedNavBar, value);
    _notify();
  }

  void setTabTransitionIndex(int value) {
    final next = value.clamp(0, 1);
    if (tabTransitionIndex == next) return;
    tabTransitionIndex = next;
    _prefs?.setInt(_kTabTransition, next);
    _notify();
  }

  void setTextScaleMode(int value) {
    final next = value.clamp(0, 1);
    if (textScaleMode == next) return;
    textScaleMode = next;
    _prefs?.setInt(_kTextScaleMode, next);
    _notify();
  }

  void setTextScaleValue(double value) {
    final next = value.clamp(0.8, 1.4);
    if (textScaleValue == next) return;
    textScaleValue = next;
    _prefs?.setDouble(_kTextScaleValue, next);
    _notify();
  }

  void setUpdateChannelIndex(int value) {
    final next = value.clamp(0, 1);
    if (updateChannelIndex == next) return;
    updateChannelIndex = next;
    _prefs?.setInt(_kUpdateChannel, next);
    _notify();
  }

  Future<void> allowElevation() async {
    elevationConsent = true;
    await _prefs?.setBool('terrain.consent', true);
    _notify();
  }

  Future<void> revokeElevation() async {
    elevationConsent = false;
    await _prefs?.setBool('terrain.consent', false);
    _notify();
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

  List<SavedRoute> get sortedRoutes {
    final copy = List<SavedRoute>.of(routes);
    copy.sort((a, b) {
      if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return copy;
  }

  List<SavedRoute> filterRoutes(
    String query, {
    bool favoritesOnly = false,
    bool? fixedOnly,
  }) {
    final q = query.trim().toLowerCase();
    return sortedRoutes.where((r) {
      if (favoritesOnly && !r.favorite) return false;
      if (fixedOnly != null && r.isFixedPoint != fixedOnly) return false;
      if (q.isEmpty) return true;
      return r.name.toLowerCase().contains(q) ||
          r.note.toLowerCase().contains(q);
    }).toList();
  }

  String _nextRouteId() {
    var next = DateTime.now().microsecondsSinceEpoch;
    if (next <= _lastRouteId) next = _lastRouteId + 1;
    _lastRouteId = next;
    return '$next';
  }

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
    if (points.length > 1 &&
        RouteGeometry.build(points, closed: engine.closedRoute).length < 30.0) {
      throw ArgumentError('路线至少需要 30 米');
    }
    SavedRoute? existing;
    if (id != null) {
      for (final item in routes) {
        if (item.id == id) {
          existing = item;
          break;
        }
      }
    }
    final useId = id ?? _nextRouteId();
    final r = SavedRoute(
      id: useId,
      name: name.trim().isEmpty ? '未命名路线' : name.trim(),
      points: List.unmodifiable(points),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      favorite: favorite ?? existing?.favorite ?? false,
      note: (note ?? existing?.note ?? '').trim(),
    );
    routes.removeWhere((e) => e.id == useId);
    routes.insert(0, r);
    _saveRoutes();
    _notify();
    return r;
  }

  void deleteRoute(String id) {
    if (busy) throw StateError('请先停止模拟再删除路线');
    routes.removeWhere((r) => r.id == id);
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
    final idx = routes.indexWhere((r) => r.id == id);
    if (idx < 0) return false;
    final next = !routes[idx].favorite;
    routes[idx] = routes[idx].copyWith(favorite: next);
    _saveRoutes();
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
    };
  }

  Future<void> _syncOverlayState() => NativeBridge.tryCall('overlayState', {
    'paused': engine.userPaused,
    'waitingRoute': waitingRouteStart,
    'speedKmh': engine.speed * 3.6,
  });

  Future<bool> startSimulation() async {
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
    if (!running) {
      engine.fixedMode = false;
      saveSettings();
      return startSimulation();
    }
    if (!engine.fixedMode) return true;
    if (!engine.beginRouteFromFixed(_now())) {
      message = engine.lastStopReason ?? '请选择有效路线';
      _notify();
      return false;
    }
    previewSelectedRoute = true;
    message = null;
    _tickCount = 0;
    // 从定点起点切入路线移动时重置步数时间窗起点，避免把起点等待时长算进步频记录区间。
    _resetHealthAnchor(resetWritten: false);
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
    if (starting) return false;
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
      await NativeBridge.tryCall(
        'requestLocationPermission',
        null,
        const Duration(seconds: 4),
      );
      _notify();
      return false;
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
    try {
      await NativeBridge.call(
        'startKeepAlive',
        null,
        const Duration(seconds: 5),
      );
    } catch (e) {
      // 前台服务启动失败：必须回滚已经安装的 TestProvider，并给 UI 返回错误。
      await NativeBridge.tryCall('mockStop', null, const Duration(seconds: 3));
      message = e is TimeoutException ? '启动前台服务超时，请重试' : '无法启动前台服务';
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
    _tickCount = 0;
    _pendingImmediatePush = false;
    _resetHealthAnchor(resetWritten: true);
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
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _tick());
    await _syncOverlayState();
    message = null;
    _notify();
    return true;
  }

  void _requestImmediatePush() {
    if (!engine.running || _disposed) return;
    if (_tickBusy) {
      _pendingImmediatePush = true;
    } else {
      unawaited(_tick());
    }
  }

  Future<void> _tick() async {
    if (!engine.running || _tickBusy || _disposed) return;
    _tickBusy = true;
    final generation = _generation;
    try {
      engine.tick(_now());
      final loc = engine.makeLocation();
      final res = await NativeBridge.mockPush(_mockPushPayload(loc));
      if (generation != _generation || _disposed) return;
      _readPush(res);
      if (res['ok'] != true) {
        message = '${res['error'] ?? '模拟定位中断'}';
        engine.stopWithReason(message ?? '模拟定位中断');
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
    if (!running) return;
    engine.togglePause(_now());
    unawaited(_syncOverlayState());
    if (engine.userPaused) {
      // 暂停前立刻把已产生的步数冲刷入库，避免暂停时段被拉长算进下一条步频记录。
      unawaited(_flushHealthSteps(force: true));
    } else {
      _resetHealthAnchor(resetWritten: false);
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
    _generation++;
    _pendingImmediatePush = false;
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
      await NativeBridge.tryCall('mockStop', null, const Duration(seconds: 3));
      await NativeBridge.tryCall(
        'stopKeepAlive',
        null,
        const Duration(seconds: 3),
      );
      await refreshStatus();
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
          activityMode: engine.activityMode,
        ),
      );
      if (records.length > 200) records = records.sublist(0, 200);
      _saveRecords();
    }
    await refreshStatus();
    // 结束前把尚未落盘的尾段步数刷新进 Health Connect，再重置会话计数。
    await _flushHealthSteps(force: true);
    _healthSession++;
    _healthLastMs = 0;
    _healthLastSteps = 0;
    _healthWriting = false;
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
    records.removeWhere((r) => r.id == id);
    _saveRecords();
    _notify();
  }

  void clearRecords() {
    records.clear();
    _saveRecords();
    _notify();
  }

  RunSummary get runSummary {
    var totalDist = 0.0;
    var totalSteps = 0;
    var totalDuration = 0;
    for (final r in records) {
      totalDist += r.distance;
      totalSteps += r.steps;
      totalDuration += r.duration;
    }
    return RunSummary(
      totalSessions: records.length,
      totalDistance: totalDist,
      totalSteps: totalSteps,
      totalDurationSeconds: totalDuration,
    );
  }

  /// 导出安全转义的 CSV 文本（遵循 RFC-4180 并中和电子表格公式注入）。
  String exportRecordsCsv() {
    String csvCell(String text) {
      final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(text) ? "'$text" : text;
      return '"${safe.replaceAll('"', '""')}"';
    }

    final b = StringBuffer(
      'time,route,distance_m,steps,laps,duration_s,reason\n',
    );
    for (final r in records) {
      b.writeln(
        '${r.endedAt},${csvCell(r.routeName)},${r.distance.toStringAsFixed(1)},${r.steps},${r.laps},${r.duration},${csvCell(r.reason)}',
      );
    }
    return b.toString();
  }

  // ===================== summaries =====================

  // ===================== NFC 卡片 =====================

  NfcCard? get nfcHceCard {
    for (final c in nfcCards) {
      if (c.id == nfcHceCardId) return c;
    }
    return null;
  }

  void _saveNfcCards() {
    _prefs?.setString(
      _kNfcCards,
      jsonEncode([for (final c in nfcCards) c.toJson()]),
    );
    if (nfcHceCardId == null) {
      _prefs?.remove(_kNfcHceCard);
    } else {
      _prefs?.setString(_kNfcHceCard, nfcHceCardId!);
    }
  }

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
      final r = await NativeBridge.call(
        'nfcStartReader',
        {'compat': compat},
        const Duration(seconds: 4),
      );
      if (r == true && !_disposed) {
        // 进入读卡模式时原生会注销 HCE 首选服务。
        native = {...native, 'hcePreferred': false};
        _notify();
      }
      return r == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> nfcStopReader() async {
    await NativeBridge.tryCall(
      'nfcStopReader',
      null,
      const Duration(seconds: 3),
    );
    if (hceActive || nfcHceCardId != null) unawaited(refreshStatus());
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
    // 毫秒/微秒时钟在部分平台粒度较粗，连续保存卡片可能落在同一微秒；保证 id 单调唯一。
    var now = DateTime.now().microsecondsSinceEpoch;
    if (now <= _lastNfcCardId) now = _lastNfcCardId + 1;
    _lastNfcCardId = now;
    final card = NfcCard(
      id: 'nfc_$now',
      name: name.trim().isEmpty ? 'NFC 卡片' : name.trim(),
      bytes: List<int>.unmodifiable(bytes),
      records: List<NdefRecordView>.unmodifiable(records),
      uid: uid,
      tech: tech,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    nfcCards.insert(0, card);
    _saveNfcCards();
    _notify();
    return card;
  }

  void renameNfcCard(String id, String name) {
    for (final c in nfcCards) {
      if (c.id == id) c.name = name.trim().isEmpty ? 'NFC 卡片' : name.trim();
    }
    _saveNfcCards();
    _notify();
  }

  /// 删除已保存卡片。若该卡片正在手机模拟，先确认真实停止成功再删除；
  /// 停止失败时保留卡片与模拟状态并返回 false，避免出现“卡片已删但原生仍在模拟”的孤儿状态。
  Future<bool> deleteNfcCard(String id) async {
    final wasActive = nfcHceCardId == id;
    if (wasActive) {
      final res = await setNfcHceCard(null);
      if (res['ok'] != true || nfcHceCardId != null) return false;
    }
    nfcCards.removeWhere((c) => c.id == id);
    if (nfcHceCardId == id) nfcHceCardId = null;
    _saveNfcCards();
    _notify();
    return true;
  }

  NfcCard? _findNfcCard(String id) {
    for (final c in nfcCards) {
      if (c.id == id) return c;
    }
    return null;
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
    final bool active;
    final String nativeCardId;
    if (hasState) {
      active = m['active'] == true;
      nativeCardId = '${m['cardId'] ?? ''}';
    } else {
      // 兼容旧版原生或测试桩：仅返回 ok 时按请求推断。
      active = ok;
      nativeCardId = active ? (requestedCard?.id ?? '') : '';
    }
    final resolved = active
        ? (nativeCardId.isNotEmpty ? nativeCardId : (requestedCard?.id ?? ''))
        : '';
    final matched = resolved.isNotEmpty && _findNfcCard(resolved) != null;
    nfcHceCardId = matched ? resolved : null;
    final actualActive = matched;
    native = {
      ...native,
      'hceActive': actualActive,
      'hceCardId': nfcHceCardId ?? '',
      'hcePreferred': actualActive && (m['preferred'] != false),
    };
    // 原生声称成功但快照与请求不一致（例如要求启用却得到未启用，或返回了别的卡片）时，不允许假成功。
    final idMismatch = requestedCard != null &&
        nativeCardId.isNotEmpty &&
        nativeCardId != requestedCard.id;
    if (ok && hasState && (actualActive != (requestedCard != null) || idMismatch)) {
      m['ok'] = false;
      if (idMismatch) nfcHceCardId = matched ? resolved : null;
      m['error'] ??= '手机模拟状态未确认，请重试';
    }
    _saveNfcCards();
    _notify();
    return m;
  }

  /// 启动/回到前台时对账：Dart 保存的模拟卡片与原生快照互相校正。
  Future<void> _reconcileHce() async {
    if (_disposed) return;
    final snap = native;
    final nativeActive = snap['hceActive'] == true;
    final nativeCardId = '${snap['hceCardId'] ?? ''}';
    final savedId = nfcHceCardId;
    final savedCard = savedId == null ? null : _findNfcCard(savedId);
    if (nativeActive && nativeCardId.isNotEmpty && _findNfcCard(nativeCardId) != null) {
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
    // 原生未启用、内容损坏或找不到对应卡片：清理 Dart 侧的“模拟中”并尽力关闭原生。
    if (nativeActive) {
      unawaited(
        NativeBridge.tryCall('nfcSetHce', null, const Duration(seconds: 4)),
      );
    }
    var changed = nativeActive;
    if (nativeActive) {
      native = {
        ...native,
        'hceActive': false,
        'hceCardId': '',
        'hcePreferred': false,
      };
    }
    if (nfcHceCardId != null) {
      nfcHceCardId = null;
      _saveNfcCards();
      changed = true;
    }
    if (changed) _notify();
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
      if (r is! Map) {
        // 没有拿到原生快照时不猜测结果：保持现有状态并请求一次状态刷新。
        unawaited(refreshStatus());
        return _hceStateError('手机模拟未响应，请重试');
      }
      return _applyHceResult(
        Map<String, dynamic>.from(r),
        requestedCard: card,
      );
    } on TimeoutException {
      unawaited(refreshStatus());
      return _hceStateError('切换手机模拟超时，请重试');
    } catch (e) {
      final message = e is PlatformException
          ? (e.message?.trim().isNotEmpty == true
                ? e.message!.trim()
                : '操作失败，请重试')
          : _friendlyErrorText(e.toString());
      unawaited(refreshStatus());
      return _hceStateError(message);
    } finally {
      _hceBusy = false;
    }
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

  void setHealthWrite(bool value) {
    healthWrite = value;
    _healthWriteConfigured = true;
    _healthAutoEnablePending = value;
    _prefs?.setBool(_kHealthWrite, value);
    _healthSession++;
    _healthLastMs = DateTime.now().millisecondsSinceEpoch;
    _healthLastSteps = engine.totalStepsIntValue();
    _healthWriting = false;
    if (value && healthGranted && _pendingHealthSegments.isNotEmpty) {
      unawaited(_retryPendingHealthSegments());
    }
    _notify();
  }

  void _resetHealthAnchor({required bool resetWritten}) {
    _healthLastMs = DateTime.now().millisecondsSinceEpoch;
    _healthLastSteps = engine.totalStepsIntValue();
    if (resetWritten) {
      healthWrittenSteps = 0;
      healthLastError = null;
    }
  }

  Future<Map<String, dynamic>> requestHealthPermission() async {
    _healthAutoEnablePending = true;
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
  Future<Map<String, dynamic>> testHealthWrite() async {
    if (!healthGranted) {
      return {'ok': false, 'error': '请先授权 Health Connect 步数权限'};
    }
    final endMs = DateTime.now().millisecondsSinceEpoch;
    final startMs = endMs - 4000;
    final cadence = engine.cadence.clamp(100.0, 260.0);
    final outcome = await _invokeHealthWrite(
      steps: 10,
      startMs: startMs,
      endMs: endMs,
      cadence: cadence,
    );
    if (outcome.ok) {
      healthWrittenSteps += 10;
      healthLastError = null;
      if (!healthWrite) {
        healthWrite = true;
        _healthWriteConfigured = true;
        _prefs?.setBool(_kHealthWrite, true);
      }
      _notify();
      return {'ok': true, 'steps': 10, 'cadence': cadence};
    }
    healthLastError = outcome.error ?? '写入失败';
    _notify();
    return {'ok': false, 'error': healthLastError};
  }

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

  void _publishStepBridge() {
    final snap = stepBridgeSnapshot;
    unawaited(
      NativeBridge.tryCall('stepBridgeUpdate', {
        'steps': snap.steps,
        'cadence': snap.cadence,
        'distance': snap.distance,
        'running': snap.running,
      }),
    );
    unawaited(_flushHealthSteps(force: false));
  }

  Future<({bool ok, String? error})> _invokeHealthWrite({
    required int steps,
    required int startMs,
    required int endMs,
    required double cadence,
  }) async {
    final res = await NativeBridge.tryCall('healthWriteSteps', {
      'steps': steps,
      'startMs': startMs,
      'endMs': endMs,
      'cadence': cadence,
    }, const Duration(seconds: 15));
    if (res == true) return (ok: true, error: null);
    if (res is Map) {
      if (res['ok'] == true) return (ok: true, error: null);
      final err = res['error']?.toString();
      return (ok: false, error: (err == null || err.isEmpty) ? '写入失败' : err);
    }
    return (ok: false, error: '健康连接未响应');
  }

  void _enqueuePendingHealthSegment(
    ({int steps, int startMs, int endMs, double cadence}) seg,
  ) {
    if (_pendingHealthSegments.length >= 64) {
      final last = _pendingHealthSegments.removeLast();
      _pendingHealthSegments.add((
        steps: last.steps + seg.steps,
        startMs: last.startMs,
        endMs: seg.endMs,
        cadence: seg.cadence,
      ));
      return;
    }
    _pendingHealthSegments.add(seg);
  }

  /// 切回前台或下次成功写入时补写此前因后台限制失败的 Health Connect 步数分段。
  Future<void> _retryPendingHealthSegments() async {
    if (!healthWrite ||
        !healthGranted ||
        _healthWriting ||
        _disposed ||
        _pendingHealthSegments.isEmpty) {
      return;
    }
    _healthWriting = true;
    var changed = false;
    try {
      while (_pendingHealthSegments.isNotEmpty && !_disposed) {
        final seg = _pendingHealthSegments.first;
        final outcome = await _invokeHealthWrite(
          steps: seg.steps,
          startMs: seg.startMs,
          endMs: seg.endMs,
          cadence: seg.cadence,
        );
        if (_disposed) return;
        if (outcome.ok) {
          _pendingHealthSegments.removeAt(0);
          healthWrittenSteps += seg.steps;
          healthLastError = null;
          changed = true;
        } else {
          healthLastError = outcome.error;
          changed = true;
          break;
        }
      }
    } finally {
      _healthWriting = false;
      if (changed && !_disposed) _notify();
    }
  }

  /// 批量写入 Health Connect（每 10 秒或满 20 步写一条含步频的记录，暂停/结束时强制冲刷）；
  /// 写入失败（如系统限制后台写入）时保留在待补写队列，回到前台后自动补写，不丢步数。
  Future<void> _flushHealthSteps({required bool force}) async {
    if (!healthWrite || !healthGranted || _healthWriting || _disposed) return;
    final steps = engine.totalStepsIntValue();
    final now = DateTime.now().millisecondsSinceEpoch;
    if (_healthLastMs == 0) {
      if (force && steps > 0 && engine.startDate > 0 && now > engine.startDate) {
        _healthLastMs = engine.startDate;
        _healthLastSteps = 0;
      } else {
        _healthLastMs = now;
        _healthLastSteps = steps;
        return;
      }
    }
    final delta = steps - _healthLastSteps;
    final elapsedMs = now - _healthLastMs;
    if (delta <= 0 || (!force && elapsedMs <= 0)) {
      if (force && _pendingHealthSegments.isNotEmpty) {
        await _retryPendingHealthSegments();
      }
      return;
    }
    if (!force && delta < 20 && elapsedMs < 10000) return;
    final session = _healthSession;
    final cadence = engine.effectiveCadence();
    final int startMs = elapsedMs > 0
        ? _healthLastMs
        : now -
              math.max<int>(
                1000,
                (delta * 60000 / math.max(cadence, 60.0)).round(),
              );
    _healthLastMs = now;
    _healthLastSteps = steps;
    _healthWriting = true;
    var ok = false;
    try {
      final outcome = await _invokeHealthWrite(
        steps: delta,
        startMs: startMs,
        endMs: now,
        cadence: cadence,
      );
      if (_disposed || session != _healthSession) return;
      if (outcome.ok) {
        ok = true;
        healthWrittenSteps += delta;
        healthLastError = null;
      } else {
        healthLastError = outcome.error;
        _enqueuePendingHealthSegment((
          steps: delta,
          startMs: startMs,
          endMs: now,
          cadence: cadence,
        ));
      }
      _notify();
    } finally {
      if (session == _healthSession) {
        _healthWriting = false;
      }
    }
    if (ok && _pendingHealthSegments.isNotEmpty) {
      await _retryPendingHealthSegments();
    }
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

  String durationText(int seconds) {
    final safe = math.max(0, seconds);
    final h = safe ~/ 3600;
    final m = (safe % 3600) ~/ 60;
    final s = safe % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  static String fmtDistance(double d) => d.toStringAsFixed(0);
  static String fmtSpeedKmh(double speed) =>
      '${(speed * 3.6).toStringAsFixed(1)} km/h';
  static String fmtEta(int? seconds) {
    if (seconds == null || seconds <= 0) return '--';
    final h = seconds ~/ 3600;
    final m = (seconds % 3600) ~/ 60;
    final s = seconds % 60;
    if (h > 0) return '$h 时 $m 分';
    if (m > 0) return '$m 分 $s 秒';
    return '$s 秒';
  }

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
    _generation++;
    _timer?.cancel();
    NativeBridge.onEvent = null;
    maps.dispose();
    super.dispose();
  }
}
