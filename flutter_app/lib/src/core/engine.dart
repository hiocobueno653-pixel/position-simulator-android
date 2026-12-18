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

/// 「位置模拟」5.0 的 Dart 引擎——由 Kotlin 4.2 CampusRunEngine 逐方法移植。
class CampusRunEngine {
  CampusRunEngine({int Function()? nowProvider})
    : _nowProvider =
          nowProvider ?? (() => DateTime.now().millisecondsSinceEpoch) {
    for (var i = 0; i < 3; i++) {
      _jitterPh[i] = _random.nextDouble() * 6.283185;
    }
    for (var i = 0; i < 2; i++) {
      _gpsJitPh[i] = _random.nextDouble() * 6.283185;
    }
  }

  final int Function() _nowProvider;
  final math.Random _random = math.Random(20241217);

  // ---- config ----
  double _speed = 2.49;
  double get speed => _speed;
  set speed(double v) => _speed = v.isFinite ? v.clamp(0.5, 20.0) : 2.49;

  double _cadence = 170.0;
  double get cadence => _cadence;
  set cadence(double v) {
    _cadence = v.isFinite ? v.clamp(40.0, 300.0) : 170.0;
    cadenceEff = _cadence;
    cadenceTarget = _cadence;
  }

  int _loopCount = 1;
  int get loopCount => _loopCount;
  set loopCount(int v) => _loopCount = v.clamp(0, 9999);

  bool hideNfc = false;
  bool fusionEnabled = true;
  bool checkpointEnabled = true;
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

  double _jitterMeters = 0.0;
  double get jitterMeters => _jitterMeters;
  set jitterMeters(double v) =>
      _jitterMeters = v.isFinite ? v.clamp(0.0, 10.0) : 0.0;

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
  bool paused = false;
  bool userPaused = false;
  double pauseElapsed = 0.0;
  double pauseDuration = 0.0;
  int pauseCount = 0;
  int checkpointCount = 0;
  final Set<int> _visitedCheckpoints = {};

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
  final List<double> _jitterPh = List.generate(3, (_) => 0.0);
  final List<double> _gpsJitPh = List.generate(2, (_) => 0.0);
  int _lastTick = 0;
  double _curvSmooth = 0.0;

  final List<_Hist> _hist = [];
  final int _histCap = 14400;
  String? lastStopReason;
  void Function()? stepHandler;
  void Function()? onChange;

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
    checkpointCount = 0;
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
    rebuildCheckpoints();
    postChange();
  }

  void rebuildCheckpoints() {
    checkpointCount = (_routePoints.length >= 4 && routeLength >= 60.0) ? 4 : 0;
    _visitedCheckpoints.clear();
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
    paused = false;
    userPaused = false;
    startDate = now ?? _nowProvider();
    _lastTick = startDate;
    lastStopReason = null;
    stepHandler?.call();
    postChange();
    return true;
  }

  void stop() => stopWithReason('手动停止');

  void stopWithReason(String reason) {
    if (!_running) return;
    _running = false;
    userPaused = false;
    paused = false;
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
    paused = false;
    userPaused = false;
    pauseElapsed = 0;
    pauseDuration = 0;
    pauseCount = 0;
    _totalSteps = 0;
    _totalStepsInt = 0;
    totalDistance = 0;
    _stepAcc = 0;
    _phaseBase = 0;
    _resumeRamp = 0;
    _curvSmooth = 0;
    _visitedCheckpoints.clear();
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

    if (paused) {
      pauseElapsed += dt;
      _curvSmooth *= 0.8;
      if (pauseElapsed >= pauseDuration) {
        paused = false;
        pauseElapsed = 0;
        pauseDuration = 0;
      }
      recordSampleAt(now, _totalSteps, totalDistance);
      stepHandler?.call();
      postChange();
      return;
    }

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

    if (checkpointEnabled && checkpointCount > 0) {
      int? next;
      double ahead = 0.0;
      if (!_reversing) {
        for (var i = 0; i < checkpointCount; i++) {
          final pos = routeLength / checkpointCount * (i + 0.5);
          if (!_visitedCheckpoints.contains(i) && pos >= traveled - 0.001) {
            next = i;
            ahead = pos - traveled;
            break;
          }
        }
      } else {
        for (var i = checkpointCount - 1; i >= 0; i--) {
          final pos = routeLength / checkpointCount * (i + 0.5);
          if (!_visitedCheckpoints.contains(i) && pos <= traveled + 0.001) {
            next = i;
            ahead = traveled - pos;
            break;
          }
        }
      }
      if (next != null && ahead <= distance) {
        distance = math.max(0.0, ahead);
        _visitedCheckpoints.add(next);
        paused = true;
        pauseElapsed = 0;
        pauseDuration = 4.2 + _random.nextDouble() * 3.2;
        pauseCount++;
      }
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
            _visitedCheckpoints.clear();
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
            _visitedCheckpoints.clear();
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
      _visitedCheckpoints.clear();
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
  double pauseProgress() =>
      pauseDuration <= 0 ? 0 : (pauseElapsed / pauseDuration).clamp(0.0, 1.0);
  double pauseRemaining() => math.max(0.0, pauseDuration - pauseElapsed);
  void forceResume() {
    if (paused) {
      paused = false;
      pauseElapsed = 0;
      pauseDuration = 0;
    }
  }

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

  Coord jitteredMapCoordinate() {
    if (_jitterMeters == 0.0) return currentCoordinate();
    final t = _nowProvider() / 1000.0;
    final n =
        math.sin(t * 1.37 + _gpsJitPh[0]) * 0.6 +
        math.sin(t * 0.61 + _gpsJitPh[1]) * 0.3;
    final e =
        math.cos(t * 1.11 + _gpsJitPh[1]) * 0.5 +
        math.sin(t * 0.73 + _gpsJitPh[0]) * 0.3;
    final scale = _jitterMeters / math.max(1.0, math.sqrt(n * n + e * e));
    return Geo.offset(currentCoordinate(), n * scale, e * scale);
  }

  double sampleSpeed() => _speed;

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
    // All samples use the same canonical cursor as the map. Old saved jitter
    // settings must not push a sample sideways, then snap it back at a pause.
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
    final base =
        math.sin(t * 1.9 + _jitterPh[0]) * 0.016 +
        math.sin(t * 0.47 + _jitterPh[1]) * 0.011;
    return 1.0 + base;
  }

  double updateCadenceForTick(double dt, double t) {
    final target = _cadence;
    cadenceAdjusted = false;
    final stride = _cadence <= 0.0 ? 0.0 : _speed * 60.0 / _cadence;
    final bounds = _strideBoundsForSpeed(_speed);
    var v = target;
    if (stride > bounds.maxStride && bounds.maxStride > 0) {
      v = _speed * 60.0 / bounds.maxStride;
      cadenceAdjusted = true;
    }
    if (stride < bounds.minStride && bounds.minStride > 0) {
      v = _speed * 60.0 / bounds.minStride;
      cadenceAdjusted = true;
    }
    v = v.clamp(35.0, 265.0);
    _resumeRamp = (t / 2.5).clamp(0.0, 1.0);
    cadenceEff = (v * (_resumeRamp * 0.45 + 0.55) * cadenceJitterAt(t)).clamp(
      35.0,
      265.0,
    );
    return cadenceEff;
  }

  double currentEffectiveSpeed() {
    if (paused || userPaused || !_running) return 0.0;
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
    if (!_running || userPaused || (fixedMode && _joystickSpeed <= 0)) {
      return '设定步频 ${_cadence.toStringAsFixed(0)} 步/分 · 仅在本应用统计';
    }
    if (_speed >= 6.5) {
      return '高速移动（${(_speed * 3.6).toStringAsFixed(1)} km/h）· 计步仅供参考';
    }
    final stride = strideLength();
    if (cadenceEff <= 0.0 || _speed <= 0.0) return '速度是 0，没有步';
    final bounds = _strideBoundsForSpeed(_speed);
    if (stride > bounds.maxStride) {
      return '步长 ${stride.toStringAsFixed(2)} 米偏大 → 建议 ${(_speed * 60 / bounds.maxStride).toStringAsFixed(0)} 步/分';
    }
    if (stride < bounds.minStride) {
      return '步长 ${stride.toStringAsFixed(2)} 米偏小 → 建议 ${(_speed * 60 / bounds.minStride).toStringAsFixed(0)} 步/分';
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
    hideNfc = c.hideNfc;
    fusionEnabled = c.fusionEnabled;
    checkpointEnabled = c.checkpointEnabled;
    fixedMode = c.fixedMode;
    _closedRoute = c.closedRoute;
    _roundTrip = !c.closedRoute && c.roundTrip;
    jitterMeters = c.jitterMeters;
    altitudeMeters = c.altitudeMeters;
    terrainAltitude = c.terrainAltitude;
    accuracyMeters = c.accuracyMeters;
    rebuildCache();
  }

  EngineConfig toConfig() => EngineConfig(
    speed: _speed,
    cadence: _cadence,
    loopCount: _loopCount,
    hideNfc: hideNfc,
    fusionEnabled: fusionEnabled,
    checkpointEnabled: checkpointEnabled,
    fixedMode: fixedMode,
    closedRoute: _closedRoute,
    roundTrip: _roundTrip,
    jitterMeters: _jitterMeters,
    altitudeMeters: _altitudeMeters,
    terrainAltitude: terrainAltitude,
    accuracyMeters: _accuracyMeters,
  );
}
