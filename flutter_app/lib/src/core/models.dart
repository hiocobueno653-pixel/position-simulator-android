/// 位置模拟 Flutter 版的纯 Dart 数据模型（不依赖 Flutter/Android）。
library;

void validateCoordinate(Coord point) {
  if (point.altitude != null &&
      (!point.altitude!.isFinite ||
          point.altitude! < -500 ||
          point.altitude! > 10000)) {
    throw ArgumentError('海拔须在 -500～10000 米之间');
  }
  if (!point.lat.isFinite ||
      !point.lng.isFinite ||
      point.lat < -85 ||
      point.lat > 85 ||
      point.lng < -180 ||
      point.lng > 180) {
    throw ArgumentError('纬度须在 -85～85，经度须在 -180～180');
  }
}

void validateRoute(List<Coord> points) {
  if (points.length > 2000) throw ArgumentError('路线最多支持 2000 个点');
  for (final p in points) {
    validateCoordinate(p);
  }
}

class Coord {
  final double lat;
  final double lng;
  final double? altitude;

  const Coord(this.lat, this.lng, {this.altitude});

  static const zero = Coord(0, 0);

  double get x => lng;
  double get y => lat;

  @override
  bool operator ==(Object other) =>
      other is Coord &&
      other.lat == lat &&
      other.lng == lng &&
      other.altitude == altitude;

  @override
  int get hashCode => Object.hash(lat, lng, altitude);

  @override
  String toString() => '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}';
}

class SimLocation {
  final double lat;
  final double lng;
  final double altitude;
  final double horizontalAccuracy;
  final double verticalAccuracy;
  final double course;
  final double speed;
  final int timestampMillis;

  const SimLocation({
    required this.lat,
    required this.lng,
    required this.altitude,
    required this.horizontalAccuracy,
    required this.verticalAccuracy,
    required this.course,
    required this.speed,
    required this.timestampMillis,
  });

  Map<String, Object> toMap() => {
    'lat': lat,
    'lng': lng,
    'altitude': altitude,
    'horizontalAccuracy': horizontalAccuracy,
    'verticalAccuracy': verticalAccuracy,
    'course': course,
    'speed': speed,
    'timestampMillis': timestampMillis,
  };
}

class EngineConfig {
  double speed;
  double cadence;
  int loopCount;
  bool hideNfc;
  bool fusionEnabled;
  bool checkpointEnabled;
  bool fixedMode;
  bool closedRoute;
  double jitterMeters;
  double altitudeMeters;
  bool terrainAltitude;
  double accuracyMeters;

  EngineConfig({
    this.speed = 2.49,
    this.cadence = 170.0,
    this.loopCount = 1,
    this.hideNfc = false,
    this.fusionEnabled = true,
    this.checkpointEnabled = true,
    this.fixedMode = false,
    this.closedRoute = true,
    this.jitterMeters = 0.0,
    this.altitudeMeters = 8.0,
    this.terrainAltitude = true,
    this.accuracyMeters = 5.0,
  });

  factory EngineConfig.fromJson(Map<String, dynamic> j) => EngineConfig(
    speed: (j['speed'] as num?)?.toDouble() ?? 2.49,
    cadence: (j['cadence'] as num?)?.toDouble() ?? 170.0,
    loopCount: (j['loop'] as num?)?.toInt() ?? 1,
    hideNfc: j['nfc'] as bool? ?? false,
    fusionEnabled: j['fusion'] as bool? ?? true,
    checkpointEnabled: j['checkpoint'] as bool? ?? true,
    fixedMode: j['fixedMode'] as bool? ?? false,
    closedRoute: j['closedRoute'] as bool? ?? true,
    jitterMeters: (j['jitterMeters'] as num?)?.toDouble() ?? 0.0,
    altitudeMeters: (j['altitudeMeters'] as num?)?.toDouble() ?? 8.0,
    terrainAltitude: j['terrainAltitude'] as bool? ?? true,
    accuracyMeters: (j['accuracyMeters'] as num?)?.toDouble() ?? 5.0,
  );

  Map<String, dynamic> toJson() => {
    'speed': speed,
    'cadence': cadence,
    'loop': loopCount,
    'nfc': hideNfc,
    'fusion': fusionEnabled,
    'checkpoint': checkpointEnabled,
    'fixedMode': fixedMode,
    'closedRoute': closedRoute,
    'jitterMeters': jitterMeters,
    'altitudeMeters': altitudeMeters,
    'terrainAltitude': terrainAltitude,
    'accuracyMeters': accuracyMeters,
  };
}

class SavedRoute {
  final String id;
  final String name;
  final List<Coord> points;
  final int updatedAt;

  const SavedRoute({
    required this.id,
    required this.name,
    required this.points,
    this.updatedAt = 0,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'updatedAt': updatedAt,
    'points': [
      for (final p in points)
        {
          'lat': p.lat,
          'lng': p.lng,
          if (p.altitude != null) 'altitude': p.altitude,
        },
    ],
  };

  factory SavedRoute.fromJson(Map<String, dynamic> j) => SavedRoute(
    id: j['id'] as String? ?? '',
    name: j['name'] as String? ?? '未命名路线',
    updatedAt: (j['updatedAt'] as num?)?.toInt() ?? 0,
    points: [
      for (final p in (j['points'] as List? ?? const []))
        Coord(
          ((p as Map)['lat'] as num).toDouble(),
          (p['lng'] as num).toDouble(),
          altitude: (p['altitude'] as num?)?.toDouble(),
        ),
    ],
  );
}

class RunRecord {
  final int id;
  final int endedAt;
  final String routeName;
  final double distance;
  final int steps;
  final int laps;
  final int duration;
  final String reason;

  const RunRecord({
    required this.id,
    required this.endedAt,
    required this.routeName,
    required this.distance,
    required this.steps,
    required this.laps,
    required this.duration,
    required this.reason,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'end': endedAt,
    'route': routeName,
    'distance': distance,
    'steps': steps,
    'laps': laps,
    'duration': duration,
    'reason': reason,
  };

  factory RunRecord.fromJson(Map<String, dynamic> j) => RunRecord(
    id: (j['id'] as num?)?.toInt() ?? 0,
    endedAt: (j['end'] as num?)?.toInt() ?? 0,
    routeName: j['route'] as String? ?? '',
    distance: (j['distance'] as num?)?.toDouble() ?? 0,
    steps: (j['steps'] as num?)?.toInt() ?? 0,
    laps: (j['laps'] as num?)?.toInt() ?? 0,
    duration: (j['duration'] as num?)?.toInt() ?? 0,
    reason: j['reason'] as String? ?? '',
  );
}
