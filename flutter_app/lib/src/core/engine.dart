import 'dart:math' as math;

import 'geo.dart';
import 'models.dart';
import 'route_geometry.dart';

class _Hist {
  final int t;
  final double steps;
  final double dist;
  final double cadence;
  _Hist(this.t, this.steps, this.dist, this.cadence);
}

/// WaySpace 核心 Dart 定位引擎（支持跑步自然变速、二段启动、往返/单程/闭合与定点摇杆）。
class CampusRunEngine {
  static const double minCadence = 100.0;
  static const double maxCadence = 260.0;

  CampusRunEngine({int Function()? nowProvider, math.Random? random})
    : _nowProvider =
          nowProvider ?? (() => DateTime.now().millisecondsSinceEpoch),
      _random = random ?? math.Random() {
    for (var i = 0; i < _jitterPh.length; i++) {
      _jitterPh[i] = _random.nextDouble() * 6.283185;
    }
  }

  final int Function() _nowProvider;
  final math.Random _random;

  // ---- config ----
  double _speed = 2.49;
  double get speed => _speed;
  set speed(double v) => _speed = v.isFinite ? v.clamp(0.5, 20.0) : 2.49;

  double _cadence = 170.0;
  double get cadence => _cadence;
  set cadence(double v) {
    _cadence = v.isFinite ? v.clamp(minCadence, maxCadence) : 170.0;
    cadenceEff = _cadence;
    cadenceTarget = _cadence;
  }

  String _activityMode = 'run';
  String get activityMode => _activityMode;
  set activityMode(String value) {
    final normalized = value == 'walk' || value == 'cycle' ? value : 'run';
    if (_activityMode == normalized) return;
    _activityMode = normalized;
    if (_running && !fixedMode) {
      _createPaceProfile();
    }
  }

  String get activityTitle => switch (_activityMode) {
    'walk' => '步行',
    'cycle' => '骑行',
    _ => '跑步',
  };

  void applyActivityPreset(String value) {
    activityMode = value;
    switch (_activityMode) {
      case 'walk':
        speed = 1.39;
        cadence = 115;
      case 'cycle':
        speed = 5.56;
        cadence = 100;
      default:
        speed = 2.49;
        cadence = 170;
    }
  }

  int _loopCount = 1;
  int get loopCount => _loopCount;
  set loopCount(int v) => _loopCount = v.clamp(0, 9999);

  bool fusionEnabled = true;
  bool fixedMode = false;
  bool terrainAltitude = true;

  bool _closedRoute = true;
  bool get closedRoute => _closedRoute;
  set closedRoute(bool v) {
    if (running) throw StateError('请先停止模拟再改变路线方式');
    _closedRoute = v;
    if (v) _roundTrip = false;
    rebuildCache();
  }

  bool _roundTrip = false;
  bool get roundTrip => _roundTrip;
  set roundTrip(bool v) {
    if (running) throw StateError('请先停止模拟再改变路线方式');
    _roundTrip = v;
    if (v) _closedRoute = false;
    rebuildCache();
  }

  RouteMode get routeMode => _closedRoute
      ? RouteMode.closedLoop
      : (_roundTrip ? RouteMode.pingPong : RouteMode.oneWay);

  set routeMode(RouteMode mode) {
    if (running) throw StateError('请先停止模拟再改变路线方式');
    switch (mode) {
      case RouteMode.closedLoop:
        _closedRoute = true;
        _roundTrip = false;
      case RouteMode.oneWay:
        _closedRoute = false;
        _roundTrip = false;
      case RouteMode.pingPong:
        _closedRoute = false;
        _roundTrip = true;
    }
    rebuildCache();
  }

  double _altitudeMeters = 8.0;
  double get altitudeMeters => _altitudeMeters;
  set altitudeMeters(double v) =>
      _altitudeMeters = v.isFinite ? v.clamp(-500.0, 10000.0) : 8.0;

  double _accuracyMeters = 5.0;
  double get accuracyMeters => _accuracyMeters;
  set accuracyMeters(double v) =>
      _accuracyMeters = v.isFinite ? v.clamp(1.0, 100.0) : 5.0;

  // ---- route ----
  final List<Coord> _routePoints = [];
  RouteGeometry? geometry;
  bool _routeIsCustom = false;
  List<Coord> snapshotRoute() => List.of(_routePoints);
  int get routeSize => _routePoints.length;
  double get routeLength => geometry?.length ?? 0.0;
  bool get routeIsCustom => _routeIsCustom;

  // ---- state ----
  bool _running = false;
  bool get running => _running;
  bool _hasStarted = false;
  bool _reversing = false;
  bool get reversing => _reversing;
  double traveled = 0.0;
  int laps = 0;
  int startDate = 0;
  int _userPausedMillis = 0;
  double? _joystickCourse;
  double _joystickSpeed = 0.0;
  bool userPaused = false;

  int get elapsedMillis =>
      !_hasStarted ? 0 : math.max(0, _lastTick - startDate - _userPausedMillis);

  /// 当前会话进度（0.0～1.0）；定点模式返回 0。
  double get progress {
    if (fixedMode || routeLength <= 0) return 0.0;
    if (!_closedRoute && !_roundTrip) {
      return (traveled / routeLength).clamp(0.0, 1.0);
    }
    if (_closedRoute) {
      if (_loopCount > 0) {
        return (totalDistance / (_loopCount * routeLength)).clamp(0.0, 1.0);
      }
      return (traveled / routeLength).clamp(0.0, 1.0);
    }
    final legLength = 2.0 * routeLength;
    if (_loopCount > 0) {
      return (totalDistance / (_loopCount * legLength)).clamp(0.0, 1.0);
    }
    final cycleDist = _reversing ? (legLength - traveled) : traveled;
    return (cycleDist / legLength).clamp(0.0, 1.0);
  }

  /// 有限路线模式下的剩余距离（米）；无限循环或定点模式返回 null。
  double? get remainingDistance {
    if (fixedMode || routeLength <= 0) return null;
    if (!_closedRoute && !_roundTrip) {
      return math.max(0.0, routeLength - totalDistance);
    }
    if (_loopCount <= 0) return null;
    final totalTarget = _closedRoute
        ? _loopCount * routeLength
        : _loopCount * 2.0 * routeLength;
    return math.max(0.0, totalTarget - totalDistance);
  }

  /// 预计剩余时间（秒）；无限循环、定点模式或速度为 0 时返回 null。
  int? get estimatedRemainingSeconds {
    final rem = remainingDistance;
    if (rem == null || _speed <= 0) return null;
    return (rem / _speed).ceil();
  }

  double cadenceEff = 170.0;
  double cadenceTarget = 170.0;
  bool cadenceAdjusted = false;
  double _stepAcc = 0.0;
  double _totalSteps = 0.0;
  int _totalStepsInt = 0;
  double totalDistance = 0.0;
  double _phaseBase = 0.0;
  double _resumeRamp = 0.0;
  final List<double> _jitterPh = List.generate(4, (_) => 0.0);
  List<double> _paceProfile = const [1.0, 1.0];
  int _lastTick = 0;
  double _curvSmooth = 0.0;

  final List<_Hist> _hist = [];
  final int _histCap = 14400;
  String? lastStopReason;
  void Function()? stepHandler;
  void Function()? onChange;

  /// 当前是否启用跑步自然变速曲线。
  bool get paceVariationActive =>
      _activityMode == 'run' && _closedRoute && !fixedMode && routeLength > 0;

  /// 当前圈的节奏倍率（约 0.88～1.12，单圈平均速度校正为接近设定速度）。
  double get currentPaceMultiplier => _paceMultiplierAt(traveled);

  /// 暴露当前圈的节奏曲线采样点（只读），便于测试校验每圈重新生成。
  List<double> get currentPaceProfile => List.unmodifiable(_paceProfile);

  // ===================== route =====================

  void addPoint(Coord c) {
    if (running) throw StateError('请先停止模拟再编辑路线');
    if (_routePoints.length >= 2000) throw ArgumentError('路线最多支持 2000 个点');
    validateCoordinate(c);
    _routePoints.add(c);
    _routeIsCustom = true;
    rebuildCache();
  }

  void replaceRoute(List<Coord> points) {
    if (running) throw StateError('请先停止模拟再编辑路线');
    validateRoute(points);
    _routePoints
      ..clear()
      ..addAll(points);
    _routeIsCustom = true;
    resetProgress();
    rebuildCache();
  }

  void removeLastPoint() {
    if (running) throw StateError('请先停止模拟再编辑路线');
    if (_routePoints.isNotEmpty) _routePoints.removeLast();
    _routeIsCustom = true;
    rebuildCache();
  }

  void clearRoute() {
    if (running) throw StateError('请先停止模拟再编辑路线');
    _routePoints.clear();
    geometry = null;
    _routeIsCustom = true;
    resetProgress();
    postChange();
  }

  void movePointAtIndex(int index, Coord c) {
    if (running) throw StateError('请先停止模拟再编辑路线');
    if (index < 0 || index >= _routePoints.length) return;
    validateCoordinate(c);
    _routePoints[index] = c;
    _routeIsCustom = true;
    rebuildCache();
  }

  Coord routeCenter() {
    if (_routePoints.isEmpty) return const Coord(31.230416, 121.473701);
    var lat = 0.0;
    var lng = 0.0;
    for (final p in _routePoints) {
      lat += p.lat;
      lng += p.lng;
    }
    return Coord(lat / _routePoints.length, lng / _routePoints.length);
  }

  void buildDefaultRouteAround(Coord center, [double radius = 40.0]) {
    if (running) throw StateError('请先停止模拟再编辑路线');
    validateCoordinate(center);
    if (!radius.isFinite || radius <= 0 || radius > 50000) {
      throw ArgumentError('环形半径须在 0～50000 米之间');
    }
    _routePoints.clear();
    final r = math.max(radius, 30.0 / (2 * math.pi));
    for (var i = 0; i < 36; i++) {
      final angle = 2 * math.pi * i / 36;
      _routePoints.add(
        Geo.offset(center, r * math.cos(angle), r * math.sin(angle)),
      );
    }
    _routeIsCustom = false;
    resetProgress();
    rebuildCache();
  }

  void rebuildCache() {
    geometry = _routePoints.length >= 2
        ? RouteGeometry.build(_routePoints, closed: _closedRoute)
        : null;
    postChange();
  }

  // ===================== start / stop =====================

  bool start([int? now]) {
    if (_running) return true;
    if (fixedMode && _routePoints.isEmpty) {
      lastStopReason = '请先选择一个位置';
      return false;
    }
    if (!fixedMode && (_routePoints.length < 2 || routeLength < 30.0)) {
      lastStopReason = '移动路线至少需要两个点且长度不小于 30 米';
      return false;
    }
    resetProgress();
    _running = true;
    _hasStarted = true;
    userPaused = false;
    startDate = now ?? _nowProvider();
    _lastTick = startDate;
    _createPaceProfile();
    lastStopReason = null;
    stepHandler?.call();
    postChange();
    return true;
  }

  /// 二段启动：从「起点定点模拟」平滑切换到沿路线移动。
  bool beginRouteFromFixed([int? now]) {
    if (!_running || !fixedMode) return false;
    if (_routePoints.length < 2 || routeLength < 30.0) {
      lastStopReason = '移动路线至少需要两个点且长度不小于 30 米';
      postChange();
      return false;
    }
    fixedMode = false;
    _reversing = false;
    traveled = 0;
    laps = 0;
    totalDistance = 0;
    _userPausedMillis = 0;
    _joystickCourse = null;
    _joystickSpeed = 0.0;
    _stepAcc = 0;
    _totalSteps = 0;
    _totalStepsInt = 0;
    _resumeRamp = 0;
    _curvSmooth = 0;
    _hist.clear();
    userPaused = false;
    startDate = now ?? _nowProvider();
    _lastTick = startDate;
    _createPaceProfile();
    lastStopReason = null;
    stepHandler?.call();
    postChange();
    return true;
  }

  /// 从后台前台定位服务同步推进进度，避免切回前台时位置回跳。
  void syncFromBackground({
    required double traveledMeters,
    required bool reversingState,
    required int completedLaps,
    required double addedDistance,
    int? now,
  }) {
    if (!_running || fixedMode || userPaused || routeLength <= 0) return;
    if (!traveledMeters.isFinite ||
        !addedDistance.isFinite ||
        addedDistance <= 0) {
      return;
    }
    final oldLaps = laps;
    traveled = traveledMeters.clamp(0.0, routeLength);
    _reversing = !_closedRoute && _roundTrip && reversingState;
    if (completedLaps > laps) {
      laps = completedLaps;
    }
    totalDistance += addedDistance;
    final dtApprox = _speed > 0 ? addedDistance / _speed : 0.0;
    updateCadenceForTick(dtApprox, elapsedMillis / 1000.0);
    advanceGaitBy(dtApprox);
    _lastTick = now ?? _nowProvider();
    if (_closedRoute && laps > oldLaps) {
      _createPaceProfile();
    }
    if (!_closedRoute && !_roundTrip && traveled >= routeLength - 0.000001) {
      traveled = routeLength;
      laps = 1;
      stopWithReason('已到达路线终点');
      return;
    }
    if (_loopCount > 0 && laps >= _loopCount) {
      stopWithReason(_roundTrip ? '已完成往返设定趟数' : '已跑满设定圈数');
      return;
    }
    postChange();
  }

  void stop() => stopWithReason('手动停止');

  void stopWithReason(String reason) {
    if (!_running) return;
    _running = false;
    userPaused = false;
    _joystickSpeed = 0.0;
    lastStopReason = reason;
    postChange();
  }

  void resetProgress() {
    _hasStarted = false;
    _reversing = false;
    startDate = 0;
    _lastTick = 0;
    _userPausedMillis = 0;
    _joystickCourse = null;
    _joystickSpeed = 0.0;
    traveled = 0;
    laps = 0;
    userPaused = false;
    _totalSteps = 0;
    _totalStepsInt = 0;
    totalDistance = 0;
    _stepAcc = 0;
    _phaseBase = 0;
    _resumeRamp = 0;
    _curvSmooth = 0;
    cadenceEff = _cadence;
    cadenceTarget = _cadence;
    cadenceAdjusted = false;
    _paceProfile = const [1.0, 1.0];
    _hist.clear();
    lastStopReason = null;
  }

  void postChange() => onChange?.call();

  void togglePause([int? now]) {
    if (!_running) return;
    final t = now ?? _nowProvider();
    if (!userPaused) {
      if (t > _lastTick) _lastTick = t;
      userPaused = true;
      _joystickSpeed = 0.0;
    } else {
      if (t > _lastTick) {
        _userPausedMillis += t - _lastTick;
        _lastTick = t;
      }
      userPaused = false;
      _resumeRamp = 0.0;
    }
    postChange();
  }

  // ===================== joystick / fixed nudge =====================

  /// 在定点模式下按北/东米数平移位置（支持 360° 虚拟摇杆与微调）。
  void nudgeFixedBy(double northMeters, double eastMeters) {
    if (!fixedMode || _routePoints.isEmpty) return;
    if (!northMeters.isFinite || !eastMeters.isFinite) return;
    final current = _routePoints[0];
    final moved = Geo.offset(current, northMeters, eastMeters);
    final updated = Coord(moved.lat, moved.lng, altitude: current.altitude);
    validateCoordinate(updated);
    final dist = Geo.distance(current, updated);
    if (dist > 1e-4) {
      _joystickCourse = Geo.bearing(
        Geo.mapToSystem(current),
        Geo.mapToSystem(updated),
      );
      if (_running && !userPaused) {
        totalDistance += dist;
      }
    }
    _routePoints[0] = updated;
    postChange();
  }

  /// 虚拟摇杆单步推进：bearingDegrees 为正北顺时针角度，intensity 为 0..1 推杆力度。
  void stepJoystick({
    required double bearingDegrees,
    required double intensity,
    double dtSeconds = 0.25,
  }) {
    if (!fixedMode || _routePoints.isEmpty || userPaused) return;
    if (!bearingDegrees.isFinite ||
        !intensity.isFinite ||
        !dtSeconds.isFinite) {
      return;
    }
    final clampedIntensity = intensity.clamp(0.0, 1.0);
    if (clampedIntensity <= 0.01) {
      releaseJoystick();
      return;
    }
    final dt = dtSeconds.clamp(0.0, 1.0);
    final effSpeed = _speed * clampedIntensity;
    final step = effSpeed * dt;
    final rad = bearingDegrees * math.pi / 180.0;
    final north = step * math.cos(rad);
    final east = step * math.sin(rad);
    _joystickSpeed = effSpeed;
    _joystickCourse = ((bearingDegrees % 360.0) + 360.0) % 360.0;
    nudgeFixedBy(north, east);
    if (_running && dt > 0) {
      updateCadenceForTick(dt, elapsedMillis / 1000.0);
      advanceGaitBy(dt);
    }
  }

  void releaseJoystick() {
    if (_joystickSpeed == 0.0) return;
    _joystickSpeed = 0.0;
    postChange();
  }

  // ===================== tick =====================

  void tick([int? nowArg]) {
    if (!_running) return;
    final now = nowArg ?? _nowProvider();
    if (userPaused) {
      if (now > _lastTick) {
        _userPausedMillis += now - _lastTick;
        _lastTick = now;
      }
      return;
    }
    var dt = (now - _lastTick) / 1000.0;
    if (dt <= 0.0) return;
    // A delayed callback holds the last point; never teleport to catch up after
    // Android suspends the process or a platform call stalls.
    if (dt > 1.0) dt = 1.0;
    _lastTick = now;
    if (fixedMode) return;

    updateCadenceForTick(dt, elapsedMillis / 1000.0);
    final v = currentEffectiveSpeed();
    var distance = v * dt;
    if (!_closedRoute && !_roundTrip) {
      distance = math.min(distance, math.max(0.0, routeLength - totalDistance));
    } else if (_closedRoute && _loopCount > 0) {
      distance = math.min(
        distance,
        math.max(0.0, _loopCount * routeLength - totalDistance),
      );
    } else if (_roundTrip && _loopCount > 0) {
      distance = math.min(
        distance,
        math.max(0.0, _loopCount * 2.0 * routeLength - totalDistance),
      );
    }

    advanceGaitBy(v > 0 ? distance / v : 0.0);
    totalDistance += distance;

    if (_roundTrip && !_closedRoute) {
      var rem = distance;
      while (rem > 0 && routeLength > 0) {
        if (!_reversing) {
          final toEnd = routeLength - traveled;
          if (rem >= toEnd - 0.000001) {
            rem = math.max(0.0, rem - toEnd);
            traveled = routeLength;
            _reversing = true;
          } else {
            traveled += rem;
            rem = 0;
          }
        } else {
          final toStart = traveled;
          if (rem >= toStart - 0.000001) {
            rem = math.max(0.0, rem - toStart);
            traveled = 0.0;
            _reversing = false;
            laps++;
            if (_loopCount > 0 && laps >= _loopCount) {
              break;
            }
          } else {
            traveled -= rem;
            rem = 0;
          }
        }
      }
      _updateCurvature();
      recordSampleAt(now, _totalSteps, totalDistance);
      if (_loopCount > 0 && laps >= _loopCount) {
        stopWithReason('已完成往返设定趟数');
        return;
      }
      stepHandler?.call();
      postChange();
      return;
    }

    traveled += distance;
    while (_closedRoute &&
        routeLength > 0 &&
        traveled >= routeLength - 0.000001) {
      traveled = math.max(0.0, traveled - routeLength);
      laps++;
      _createPaceProfile();
    }
    _updateCurvature();
    recordSampleAt(now, _totalSteps, totalDistance);
    if (!_closedRoute && traveled >= routeLength - 0.000001) {
      traveled = routeLength;
      laps = 1;
      stopWithReason('已到达路线终点');
      return;
    }
    if (_loopCount > 0 && laps >= _loopCount) {
      stopWithReason('已跑满设定圈数');
      return;
    }
    stepHandler?.call();
    postChange();
  }

  void _updateCurvature() {
    _curvSmooth = _curvSmooth * 0.9 + rawCurvature() * 0.1;
  }

  double rawCurvature() => geometry?.curvatureAt(traveled) ?? 0.0;
  double currentCurvature() => _curvSmooth;
  double currentYawRateDegrees() =>
      currentCurvature() * currentEffectiveSpeed() * 180 / math.pi;
  double currentLateralAccel() =>
      currentEffectiveSpeed() * currentEffectiveSpeed() * currentCurvature();

  Coord coordinateAtDistance(double d) =>
      geometry?.coordinateAt(d) ?? Coord.zero;
  Coord currentCoordinate() => fixedMode
      ? (_routePoints.isEmpty ? Coord.zero : _routePoints.first)
      : coordinateAtDistance(traveled);

  double currentCourse() {
    if (fixedMode) return _joystickCourse ?? 0.0;
    final h = headingAtDistance(traveled);
    return _reversing ? (h + 180.0) % 360.0 : h;
  }

  double systemCourse() {
    if (fixedMode) return _joystickCourse ?? 0.0;
    if (geometry == null) return 0;
    if (_reversing) {
      final start = traveled <= 0;
      final a = Geo.mapToSystem(
        coordinateAtDistance(start ? math.min(routeLength, .05) : traveled),
      );
      final b = Geo.mapToSystem(
        coordinateAtDistance(start ? 0 : math.max(0.0, traveled - .05)),
      );
      return Geo.distance(a, b) > .0001 ? Geo.bearing(a, b) : 0;
    }
    final end = !_closedRoute && traveled >= routeLength;
    final a = Geo.mapToSystem(
      coordinateAtDistance(end ? math.max(0.0, traveled - .05) : traveled),
    );
    final b = Geo.mapToSystem(
      coordinateAtDistance(end ? traveled : traveled + .05),
    );
    return Geo.distance(a, b) > .0001 ? Geo.bearing(a, b) : 0;
  }

  double currentAltitude() => terrainAltitude
      ? (currentCoordinate().altitude ?? _altitudeMeters)
      : _altitudeMeters;
  double headingAtDistance(double d) => geometry?.headingAt(d) ?? 0.0;

  // ===================== natural pace variation =====================

  void _createPaceProfile() {
    if (_activityMode != 'run' ||
        !_closedRoute ||
        fixedMode ||
        routeLength <= 0) {
      _paceProfile = const [1.0, 1.0];
      return;
    }
    const controlCount = 9;
    final shape = List<double>.generate(controlCount, (index) {
      if (index == 0 || index == controlCount - 1) return 0.0;
      return _random.nextDouble() * 2.0 - 1.0;
    });
    // 保证每圈都有平缓的加速段与减速段，同时起终点衔接平滑连续。
    var maxVal = -2.0;
    var minVal = 2.0;
    var maxIdx = 1;
    var minIdx = 2;
    for (var i = 1; i < controlCount - 1; i++) {
      if (shape[i] > maxVal) {
        maxVal = shape[i];
        maxIdx = i;
      }
      if (shape[i] < minVal) {
        minVal = shape[i];
        minIdx = i;
      }
    }
    if (maxIdx == minIdx) {
      minIdx = maxIdx == 1 ? 2 : 1;
    }
    if (maxVal < 0.55) {
      shape[maxIdx] = 0.55 + _random.nextDouble() * 0.45;
    }
    if (minVal > -0.55) {
      shape[minIdx] = -(0.55 + _random.nextDouble() * 0.45);
    }

    double shapeAt(double progress) {
      final position = progress.clamp(0.0, 1.0) * (controlCount - 1);
      final index = position.floor().clamp(0, controlCount - 2);
      final rawT = position - index;
      final t = (1.0 - math.cos(math.pi * rawT)) / 2.0;
      return shape[index] * (1.0 - t) + shape[index + 1] * t;
    }

    // 通过二分求解校正项，使 integral(ds / speed) 等于按设定速度跑完一圈的时间。
    double averageInverseSpeed(double correction) {
      var total = 0.0;
      const samples = 256;
      for (var i = 0; i <= samples; i++) {
        final progress = i / samples;
        final sinVal = math.sin(math.pi * progress);
        final raw =
            (1.0 + 0.12 * shapeAt(progress) + correction * sinVal * sinVal)
                .clamp(0.4, 2.0);
        total += 1.0 / raw;
      }
      return total / (samples + 1);
    }

    var low = -0.6;
    var high = 0.6;
    for (var i = 0; i < 40; i++) {
      final middle = (low + high) / 2.0;
      if (averageInverseSpeed(middle) > 1.0) {
        low = middle;
      } else {
        high = middle;
      }
    }
    final correction = (low + high) / 2.0;
    const outputCount = 65;
    _paceProfile = List<double>.generate(outputCount, (index) {
      final progress = index / (outputCount - 1);
      final sinVal = math.sin(math.pi * progress);
      return (1.0 + 0.12 * shapeAt(progress) + correction * sinVal * sinVal)
          .clamp(0.4, 2.0);
    });
  }

  double _paceMultiplierAt(double distance) {
    if (_paceProfile.length < 2 || routeLength <= 0) return 1.0;
    var progress = (distance % routeLength) / routeLength;
    if (progress < 0) progress += 1.0;
    final position = progress * (_paceProfile.length - 1);
    final index = position.floor().clamp(0, _paceProfile.length - 2);
    final rawT = position - index;
    final t = (1.0 - math.cos(math.pi * rawT)) / 2.0;
    return _paceProfile[index] * (1.0 - t) + _paceProfile[index + 1] * t;
  }

  double sampleSpeed() => _speed * _paceMultiplierAt(traveled);

  SimLocation locationFromMapCoordinate(Coord c, double spd, int at) {
    final w = Geo.mapToSystem(c);
    return SimLocation(
      lat: w.lat,
      lng: w.lng,
      altitude: currentAltitude(),
      horizontalAccuracy: _accuracyMeters,
      verticalAccuracy: 3.0,
      course: systemCourse(),
      speed: spd,
      timestampMillis: at,
    );
  }

  SimLocation makeLocation() => locationFromMapCoordinate(
    // 所有定位样本严格沿地图路线输出，不附加任何横向偏移或打卡绕行。
    currentCoordinate(),
    currentEffectiveSpeed(),
    _nowProvider(),
  );

  void markStopReason(String reason) => lastStopReason = reason;

  // ===================== cadence / gait =====================

  ({double minStride, double maxStride}) _strideBoundsForSpeed(double v) {
    if (v < 0.05) return (minStride: 0.0, maxStride: double.maxFinite);
    if (v < 0.8) return (minStride: 0.3, maxStride: 0.8);
    if (v < 1.8) return (minStride: 0.4, maxStride: 1.05);
    if (v < 6.5) return (minStride: 0.5, maxStride: 2.4);
    return (minStride: 0.5, maxStride: 2.7);
  }

  double cadenceJitterAt(double t) {
    // 多频自然步频节律：步间微扰 + 呼吸周期(~5.5s) + 疲劳/节奏慢波(~48s) + 左右步微差
    final strideWave = math.sin(t * 2.05 + _jitterPh[0]) * 0.011;
    final breathWave = math.sin(t * 0.58 + _jitterPh[1]) * 0.009;
    final rhythmDrift = math.sin(t * 0.13 + _jitterPh[2]) * 0.010;
    final microAsym = math.sin(t * 3.85 + _jitterPh[3]) * 0.004;
    return 1.0 + strideWave + breathWave + rhythmDrift + microAsym;
  }

  double updateCadenceForTick(double dt, double t) {
    final target = _cadence.clamp(minCadence, maxCadence);
    cadenceAdjusted = false;
    final movingSpeed = fixedMode ? _joystickSpeed : sampleSpeed();
    final speedRatio = _speed > 0.1 && movingSpeed > 0.05
        ? (movingSpeed / _speed).clamp(0.70, 1.40)
        : 1.0;

    final maxCap = _activityMode == 'cycle' ? 160.0 : maxCadence;
    double v;
    if (_activityMode == 'cycle') {
      v = (target * math.pow(speedRatio, 0.25).toDouble()).clamp(
        minCadence,
        maxCap,
      );
    } else {
      // 真实步态力学：配速变化约 35% 体现在步频，其余约 65% 体现在步幅。
      v = target * math.pow(speedRatio, 0.35).toDouble();
      final stride = v <= 0.0 ? 0.0 : movingSpeed * 60.0 / v;
      final bounds = _strideBoundsForSpeed(movingSpeed);
      if (stride > bounds.maxStride && bounds.maxStride > 0) {
        v = movingSpeed * 60.0 / bounds.maxStride;
        cadenceAdjusted = true;
      }
      if (stride < bounds.minStride && bounds.minStride > 0) {
        v = movingSpeed * 60.0 / bounds.minStride;
        cadenceAdjusted = true;
      }
      v = v.clamp(minCadence, maxCap);
    }

    cadenceTarget = v;
    // 起步/恢复平稳提频（90% -> 100%），全过程严格保持不低于 100 步/分。
    _resumeRamp = (t / 2.2).clamp(0.0, 1.0);
    final rampFactor = 0.90 + 0.10 * _resumeRamp;
    final desired = (v * rampFactor * cadenceJitterAt(t)).clamp(
      minCadence,
      maxCap,
    );

    if (!cadenceEff.isFinite || cadenceEff < minCadence || dt <= 0.0) {
      cadenceEff = desired;
    } else {
      // 1.2 秒生物力学惯性平滑，避免步频机械跳变。
      final alpha = 1.0 - math.exp(-dt / 1.2);
      cadenceEff = (cadenceEff + (desired - cadenceEff) * alpha).clamp(
        minCadence,
        maxCap,
      );
    }
    return cadenceEff;
  }

  double currentEffectiveSpeed() {
    if (userPaused || !_running) return 0.0;
    if (fixedMode) return _joystickSpeed;
    return sampleSpeed();
  }

  double effectiveCadence() => cadenceEff;
  double strideLength() =>
      cadenceEff <= 0 ? 0.0 : currentEffectiveSpeed() * 60.0 / cadenceEff;
  double totalSteps() => _totalSteps;
  int totalStepsIntValue() => _totalStepsInt;

  int advanceGaitBy(double dt) {
    if (dt <= 0.0) return _totalStepsInt;
    final stepsPerSec = math.max(cadenceEff, 0.0) / 60.0;
    final add = stepsPerSec * dt;
    _stepAcc += add;
    while (_stepAcc >= 1.0) {
      _stepAcc -= 1.0;
      _totalStepsInt++;
    }
    _totalSteps += add;
    _phaseBase = (_phaseBase + add) % 2.0;
    return _totalStepsInt;
  }

  String cadenceAdvice() {
    if (_activityMode == 'cycle') {
      if (!_running || userPaused || (fixedMode && _joystickSpeed <= 0)) {
        return '设定踏频 ${_cadence.toStringAsFixed(0)} 转/分';
      }
      return '当前踏频 ${cadenceEff.toStringAsFixed(0)} 转/分';
    }
    if (!_running || userPaused || (fixedMode && _joystickSpeed <= 0)) {
      return '设定步频 ${_cadence.toStringAsFixed(0)} 步/分';
    }
    final liveSpeed = currentEffectiveSpeed();
    if (liveSpeed >= 6.5) {
      return '高速移动（${(liveSpeed * 3.6).toStringAsFixed(1)} km/h）· 计步仅供参考';
    }
    final stride = strideLength();
    if (cadenceEff <= 0.0 || liveSpeed <= 0.0) return '速度是 0，没有步';
    final bounds = _strideBoundsForSpeed(liveSpeed);
    if (stride > bounds.maxStride) {
      return '步长 ${stride.toStringAsFixed(2)} 米偏大 → 建议 ${(liveSpeed * 60 / bounds.maxStride).toStringAsFixed(0)} 步/分';
    }
    if (stride < bounds.minStride) {
      return '步长 ${stride.toStringAsFixed(2)} 米偏小 → 建议 ${(liveSpeed * 60 / bounds.minStride).toStringAsFixed(0)} 步/分';
    }
    return '步长 ${stride.toStringAsFixed(2)} 米 · 正常 · 已跑 $_totalStepsInt 步';
  }

  double gaitPhaseRadians() => (_phaseBase * math.pi) % (2 * math.pi);

  // ===================== history =====================

  void recordSampleAt(int t, double steps, double dist) {
    if (_hist.isEmpty || t - _hist.last.t >= 1000) {
      _hist.add(_Hist(t, steps, dist, cadenceEff));
      while (_hist.length > _histCap) {
        _hist.removeAt(0);
      }
    }
  }

  double stepsSinceDate(int since) {
    final matches = _hist.where((h) => h.t >= since).toList();
    final first = matches.isEmpty ? null : matches.first;
    return first == null ? 0.0 : _totalSteps - first.steps;
  }

  double distanceSinceDate(int since) {
    final matches = _hist.where((h) => h.t >= since).toList();
    final first = matches.isEmpty ? null : matches.first;
    return first == null ? 0.0 : totalDistance - first.dist;
  }

  double averageCadenceFrom(int from, int to) {
    final slice = _hist.where((h) => h.t >= from && h.t <= to).toList();
    if (slice.isEmpty) return 0.0;
    return slice.fold(0.0, (a, h) => a + h.cadence) / slice.length;
  }

  // ===================== config =====================

  void applyConfig(EngineConfig c) {
    speed = c.speed;
    cadence = c.cadence;
    loopCount = c.loopCount;
    activityMode = c.activityMode;
    fusionEnabled = c.fusionEnabled;
    fixedMode = c.fixedMode;
    _closedRoute = c.closedRoute;
    _roundTrip = !c.closedRoute && c.roundTrip;
    altitudeMeters = c.altitudeMeters;
    terrainAltitude = c.terrainAltitude;
    accuracyMeters = c.accuracyMeters;
    rebuildCache();
  }

  EngineConfig toConfig() => EngineConfig(
    speed: _speed,
    cadence: _cadence,
    loopCount: _loopCount,
    activityMode: _activityMode,
    fusionEnabled: fusionEnabled,
    fixedMode: fixedMode,
    closedRoute: _closedRoute,
    roundTrip: _roundTrip,
    altitudeMeters: _altitudeMeters,
    terrainAltitude: terrainAltitude,
    accuracyMeters: _accuracyMeters,
  );
}
