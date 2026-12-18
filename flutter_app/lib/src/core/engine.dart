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
  }

  final int Function() _nowProvider;
  final math.Random _random = math.Random();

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

  String _activityMode = 'run';
  String get activityMode => _activityMode;
  set activityMode(String value) =>
      _activityMode = value == 'walk' || value == 'cycle' ? value : 'run';

  void applyActivityPreset(String value) {
    activityMode = value;
    switch (_activityMode) {
      case 'walk':
        speed = 1.39;
        cadence = 112;
        break;
      case 'cycle':
        speed = 5.56;
        cadence = 90;
        break;
      default:
        speed = 2.49;
        cadence = 170;
        break;
    }
  }

  int _loopCount = 1;
  int get loopCount => _loopCount;
  set loopCount(int v) => _loopCount = v.clamp(0, 9999);

  double _routeVariationMeters = 4.0;
  double get routeVariationMeters => _routeVariationMeters;
  set routeVariationMeters(double value) {
    final old = _routeVariationMeters;
    _routeVariationMeters = value.isFinite ? value.clamp(0.0, 20.0) : 4.0;
    if (running && old == 0 && _routeVariationMeters > 0) {
      _createVariationProfile();
    }
  }

  bool fusionEnabled = true;
  bool fixedMode = false;
  bool terrainAltitude = true;

  bool _closedRoute = true;
  bool get closedRoute => _closedRoute;
  set closedRoute(bool v) {
    if (running) throw StateError('请先停止模拟再改变路线方式');
    _closedRoute = v;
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
  double traveled = 0.0;
  int laps = 0;
  int startDate = 0;
  bool userPaused = false;

  int get elapsedMillis => math.max(0, _lastTick - startDate);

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
  List<double> _variationProfile = const [0, 0, 0, 0, 0, 0, 0];
  double _variationApplied = 4.0;
  int _variationLapOrdinal = 0;
  List<double> _paceProfile = const [1, 1];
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
    if (!c.lat.isFinite ||
        !c.lng.isFinite ||
        c.lat < -85 ||
        c.lat > 85 ||
        c.lng < -180 ||
        c.lng > 180) {
      throw ArgumentError('坐标超出有效范围');
    }
    _routePoints.add(c);
    _routeIsCustom = true;
    rebuildCache();
  }

  void replaceRoute(List<Coord> points) {
    if (running) throw StateError('请先停止模拟再编辑路线');
    validateRoute(points);
    if (points.any(
      (p) =>
          !p.lat.isFinite ||
          !p.lng.isFinite ||
          p.lat < -85 ||
          p.lat > 85 ||
          p.lng < -180 ||
          p.lng > 180,
    )) {
      throw ArgumentError('坐标超出有效范围');
    }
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
    _routePoints.clear();
    final r = math.max(radius, 30.0 / (2 * math.pi));
    for (var i = 0; i < 36; i++) {
      final angle = 2 * math.pi * i / 36;
      _routePoints.add(
        Geo.offset(center, r * math.cos(angle), r * math.sin(angle)),
      );
    }
    _routeIsCustom = false;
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
    userPaused = false;
    startDate = now ?? _nowProvider();
    _lastTick = startDate;
    _variationApplied = _variationRequested ? _routeVariationMeters : 0;
    _variationLapOrdinal = 0;
    if (_variationRequested) {
      _createVariationProfile();
    } else {
      _variationProfile = const [0, 0, 0, 0, 0, 0, 0];
    }
    _createPaceProfile();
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
    lastStopReason = reason;
    postChange();
  }

  void resetProgress() {
    startDate = 0;
    _lastTick = 0;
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
    _hist.clear();
    lastStopReason = null;
  }

  bool beginRouteFromFixed([int? now]) {
    if (!_running || !fixedMode) return false;
    if (_routePoints.length < 2 || routeLength < 30.0) {
      lastStopReason = '移动路线至少需要两个点且长度不小于 30 米';
      postChange();
      return false;
    }
    fixedMode = false;
    traveled = 0;
    laps = 0;
    totalDistance = 0;
    _stepAcc = 0;
    _totalSteps = 0;
    _totalStepsInt = 0;
    _hist.clear();
    startDate = now ?? _nowProvider();
    _lastTick = startDate;
    _variationApplied = _variationRequested ? _routeVariationMeters : 0;
    _variationLapOrdinal = 0;
    if (_variationRequested) {
      _createVariationProfile();
    } else {
      _variationProfile = const [0, 0, 0, 0, 0, 0, 0];
    }
    _createPaceProfile();
    lastStopReason = null;
    stepHandler?.call();
    postChange();
    return true;
  }

  void postChange() => onChange?.call();

  void togglePause([int? now]) {
    if (!_running) return;
    userPaused = !userPaused;
    _lastTick = now ?? _nowProvider();
    postChange();
  }

  // ===================== tick =====================

  void tick([int? nowArg]) {
    if (!_running) return;
    final now = nowArg ?? _nowProvider();
    var dt = (now - _lastTick) / 1000.0;
    if (dt <= 0.0) return;
    // A delayed callback holds the last point; never teleport to catch up after
    // Android suspends the process or a platform call stalls.
    if (dt > 1.0) dt = 1.0;
    _lastTick = now;
    if (userPaused || fixedMode) return;

    if (_variationRequested && _variationApplied <= 0.001) {
      _createVariationProfile();
    }
    final variationTarget = _variationRequested ? _routeVariationMeters : 0.0;
    final variationStep = 3.0 * dt;
    final variationDelta = variationTarget - _variationApplied;
    if (variationDelta.abs() > 0.001) {
      _variationApplied += variationDelta
          .clamp(-variationStep, variationStep)
          .toDouble();
    }

    updateCadenceForTick(dt, elapsedMillis / 1000.0);
    final v = currentEffectiveSpeed();
    var distance = v * dt;
    if (!_closedRoute) {
      distance = math.min(distance, math.max(0.0, routeLength - totalDistance));
    } else if (_loopCount > 0) {
      distance = math.min(
        distance,
        math.max(0.0, _loopCount * routeLength - totalDistance),
      );
    }
    advanceGaitBy(v > 0 ? distance / v : 0.0);
    totalDistance += distance;
    traveled += distance;
    while (_closedRoute &&
        routeLength > 0 &&
        traveled >= routeLength - 0.000001) {
      traveled = math.max(0.0, traveled - routeLength);
      laps++;
      if (_variationRequested || _variationApplied > 0.001) {
        _createVariationProfile();
      }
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
  bool get _variationRequested =>
      _closedRoute &&
      !fixedMode &&
      (_loopCount == 0 || _loopCount > 1) &&
      _routeVariationMeters > 0;

  bool get _variationEnabled =>
      _closedRoute && !fixedMode && _variationApplied > 0.001;

  void _createVariationProfile() {
    final side = _variationLapOrdinal.isEven ? 1.0 : -1.0;
    _variationLapOrdinal++;
    _variationProfile = List<double>.generate(7, (index) {
      if (index == 0 || index == 6) return 0;
      return side * (0.18 + _random.nextDouble() * 0.82);
    });
  }

  double _variationAt(double distance) {
    if (!_variationEnabled || _variationApplied <= 0 || routeLength <= 0) {
      return 0;
    }
    var progress = (distance % routeLength) / routeLength;
    if (progress < 0) progress += 1;
    final position = progress * (_variationProfile.length - 1);
    final index = position.floor().clamp(0, _variationProfile.length - 2);
    final rawT = position - index;
    final t = (1 - math.cos(math.pi * rawT)) / 2;
    final normalized =
        _variationProfile[index] * (1 - t) + _variationProfile[index + 1] * t;
    return normalized * _variationApplied;
  }

  Coord coordinateAtDistance(double d) {
    final base = geometry?.coordinateAt(d) ?? Coord.zero;
    final offset = _variationAt(d);
    if (offset.abs() < 0.001 || geometry == null) return base;
    final tangentBefore = geometry!.coordinateAt(d - 8);
    final tangentAfter = geometry!.coordinateAt(d + 8);
    final heading = Geo.bearing(tangentBefore, tangentAfter) * math.pi / 180;
    final shifted = Geo.offset(
      base,
      -math.sin(heading) * offset,
      math.cos(heading) * offset,
    );
    return Coord(shifted.lat, shifted.lng, altitude: base.altitude);
  }

  Coord currentCoordinate() => fixedMode
      ? (_routePoints.isEmpty ? Coord.zero : _routePoints.first)
      : coordinateAtDistance(traveled);
  double currentCourse() => headingAtDistance(traveled);
  double systemCourse() {
    if (fixedMode || geometry == null) return 0;
    final end = !_closedRoute && traveled >= routeLength;
    final a = Geo.mapToSystem(
      coordinateAtDistance(end ? traveled - .05 : traveled),
    );
    final b = Geo.mapToSystem(
      coordinateAtDistance(end ? traveled : traveled + .05),
    );
    return Geo.distance(a, b) > .0001 ? Geo.bearing(a, b) : 0;
  }

  double currentAltitude() => terrainAltitude
      ? (currentCoordinate().altitude ?? _altitudeMeters)
      : _altitudeMeters;
  double headingAtDistance(double d) {
    if (geometry == null) return 0;
    return Geo.bearing(
      coordinateAtDistance(d - .5),
      coordinateAtDistance(d + .5),
    );
  }

  void _createPaceProfile() {
    if (_activityMode != 'run' || !_closedRoute || routeLength <= 0) {
      _paceProfile = const [1, 1];
      return;
    }
    const controlCount = 9;
    final shape = List<double>.generate(controlCount, (index) {
      if (index == 0 || index == controlCount - 1) return 0;
      return _random.nextDouble() * 2 - 1;
    });

    double shapeAt(double progress) {
      final position = progress.clamp(0.0, 1.0) * (controlCount - 1);
      final index = position.floor().clamp(0, controlCount - 2);
      final rawT = position - index;
      final t = (1 - math.cos(math.pi * rawT)) / 2;
      return shape[index] * (1 - t) + shape[index + 1] * t;
    }

    // Solve a tiny per-lap correction so integral(ds / speed) remains the
    // configured lap time even though the runner gradually speeds up/slows down.
    double averageInverseSpeed(double correction) {
      var total = 0.0;
      const samples = 256;
      for (var i = 0; i <= samples; i++) {
        final progress = i / samples;
        final raw =
            1 +
            .12 * shapeAt(progress) +
            correction * math.pow(math.sin(math.pi * progress), 2);
        total += 1 / raw;
      }
      return total / (samples + 1);
    }

    var low = -0.8;
    var high = 0.8;
    for (var i = 0; i < 40; i++) {
      final middle = (low + high) / 2;
      if (averageInverseSpeed(middle) > 1) {
        low = middle;
      } else {
        high = middle;
      }
    }
    final correction = (low + high) / 2;
    const outputCount = 65;
    _paceProfile = List<double>.generate(outputCount, (index) {
      final progress = index / (outputCount - 1);
      return 1 +
          .12 * shapeAt(progress) +
          correction * math.pow(math.sin(math.pi * progress), 2);
    });
  }

  double _paceMultiplierAt(double distance) {
    if (_paceProfile.length < 2 || routeLength <= 0) return 1;
    var progress = (distance % routeLength) / routeLength;
    if (progress < 0) progress += 1;
    final position = progress * (_paceProfile.length - 1);
    final index = position.floor().clamp(0, _paceProfile.length - 2);
    final rawT = position - index;
    final t = (1 - math.cos(math.pi * rawT)) / 2;
    return _paceProfile[index] * (1 - t) + _paceProfile[index + 1] * t;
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
    // Mock samples use the same canonical cursor as the visible map route.
    currentCoordinate(),
    currentEffectiveSpeed(),
    _nowProvider(),
  );

  void markStopReason(String reason) => lastStopReason = reason;

  // ===================== cadence / gait =====================

  double cadenceJitterAt(double t) {
    final base =
        math.sin(t * 1.9 + _jitterPh[0]) * 0.016 +
        math.sin(t * 0.47 + _jitterPh[1]) * 0.011;
    return 1.0 + base;
  }

  double updateCadenceForTick(double dt, double t) {
    final target = _cadence;
    cadenceAdjusted = false;
    if (_activityMode == 'cycle') {
      _resumeRamp = (t / 2.5).clamp(0.0, 1.0);
      cadenceEff = (target * (_resumeRamp * 0.45 + 0.55) * cadenceJitterAt(t))
          .clamp(30.0, 150.0);
      return cadenceEff;
    }
    final movingSpeed = sampleSpeed();
    final stride = _cadence <= 0.0 ? 0.0 : movingSpeed * 60.0 / _cadence;
    double maxStride;
    double minStride;
    if (stride < 0.05) {
      maxStride = double.maxFinite;
      minStride = 0.0;
    } else if (stride < 0.8) {
      maxStride = 0.8;
      minStride = 0.3;
    } else if (stride < 1.8) {
      maxStride = 1.05;
      minStride = 0.4;
    } else if (stride < 6.5) {
      maxStride = 2.7;
      minStride = 0.5;
    } else {
      maxStride = 1.95;
      minStride = 0.5;
    }
    var v = target;
    if (stride > maxStride && maxStride > 0) {
      v = movingSpeed * 60.0 / maxStride;
      cadenceAdjusted = true;
    }
    if (stride < minStride && minStride > 0) {
      v = movingSpeed * 60.0 / minStride;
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

  double currentEffectiveSpeed() =>
      (userPaused || fixedMode || !_running) ? 0.0 : sampleSpeed();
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
      if (!_running || userPaused || fixedMode) {
        return '设定踏频 ${_cadence.toStringAsFixed(0)} 转/分';
      }
      return '当前踏频 ${cadenceEff.toStringAsFixed(0)} 转/分';
    }
    if (!_running || userPaused || fixedMode) {
      return '设定步频 ${_cadence.toStringAsFixed(0)} 步/分 · 仅在本应用统计';
    }
    final stride = strideLength();
    if (cadenceEff <= 0.0 || _speed <= 0.0) return '速度是 0，没有步';
    if (stride > 1.05) {
      return '步长 ${stride.toStringAsFixed(2)} 米超人体上限 → 自动抬到 ${(_speed * 60 / 1.05).toStringAsFixed(0)} 步/分';
    }
    if (stride < 0.4) {
      return '步长 ${stride.toStringAsFixed(2)} 米太小 → 自动降到 ${(_speed * 60 / 0.4).toStringAsFixed(0)} 步/分';
    }
    return '步长 ${stride.toStringAsFixed(2)} 米 · 正常 · 已跑 $_totalStepsInt 步';
  }

  String get activityTitle => switch (_activityMode) {
    'walk' => '步行',
    'cycle' => '骑行',
    _ => '跑步',
  };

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
    altitudeMeters = c.altitudeMeters;
    terrainAltitude = c.terrainAltitude;
    accuracyMeters = c.accuracyMeters;
    routeVariationMeters = c.routeVariationMeters;
    rebuildCache();
  }

  EngineConfig toConfig() => EngineConfig(
    speed: _speed,
    cadence: _cadence,
    loopCount: _loopCount,
    fusionEnabled: fusionEnabled,
    fixedMode: fixedMode,
    closedRoute: _closedRoute,
    altitudeMeters: _altitudeMeters,
    terrainAltitude: terrainAltitude,
    accuracyMeters: _accuracyMeters,
    routeVariationMeters: _routeVariationMeters,
    activityMode: _activityMode,
  );
}
