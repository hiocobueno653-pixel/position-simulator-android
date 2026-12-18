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

  Coord copyWith({
    double? lat,
    double? lng,
    double? altitude,
    bool clearAltitude = false,
  }) => Coord(
    lat ?? this.lat,
    lng ?? this.lng,
    altitude: clearAltitude ? null : (altitude ?? this.altitude),
  );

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

/// 路线播放方式：闭合循环 / 单程停止 / 往返折返。
enum RouteMode {
  closedLoop('闭合循环', '沿闭合路线循环，跑满圈数自动停止'),
  oneWay('单程路线', '从起点行进至终点后自动停止'),
  pingPong('往返折返', '到达终点后沿原路折返至起点，完成设定趟数');

  final String title;
  final String subtitle;
  const RouteMode(this.title, this.subtitle);
}

/// 竞品常用速度预设档位（步行 / 慢跑 / 快跑 / 骑行 / 驾车）。
class SpeedPreset {
  final String id;
  final String label;
  final double speedMps;
  final double recommendedCadence;
  final String activityMode;

  const SpeedPreset({
    required this.id,
    required this.label,
    required this.speedMps,
    required this.recommendedCadence,
    required this.activityMode,
  });

  double get speedKmh => speedMps * 3.6;

  static const walk = SpeedPreset(
    id: 'walk',
    label: '步行',
    speedMps: 1.4,
    recommendedCadence: 115.0,
    activityMode: 'walk',
  );
  static const jog = SpeedPreset(
    id: 'jog',
    label: '慢跑',
    speedMps: 2.5,
    recommendedCadence: 170.0,
    activityMode: 'run',
  );
  static const run = SpeedPreset(
    id: 'run',
    label: '快跑',
    speedMps: 4.2,
    recommendedCadence: 188.0,
    activityMode: 'run',
  );
  static const bike = SpeedPreset(
    id: 'bike',
    label: '骑行',
    speedMps: 6.5,
    recommendedCadence: 100.0,
    activityMode: 'cycle',
  );
  static const drive = SpeedPreset(
    id: 'drive',
    label: '驾车',
    speedMps: 15.0,
    recommendedCadence: 100.0,
    activityMode: 'cycle',
  );

  static const List<SpeedPreset> all = [walk, jog, run, bike, drive];
}

/// 本地运行记录汇总统计。
class RunSummary {
  final int totalSessions;
  final double totalDistance;
  final int totalSteps;
  final int totalDurationSeconds;

  const RunSummary({
    required this.totalSessions,
    required this.totalDistance,
    required this.totalSteps,
    required this.totalDurationSeconds,
  });

  double get averageSpeedMps =>
      totalDurationSeconds <= 0 ? 0.0 : totalDistance / totalDurationSeconds;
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
  bool fusionEnabled;
  bool fixedMode;
  bool closedRoute;
  bool roundTrip;
  double altitudeMeters;
  bool terrainAltitude;
  double accuracyMeters;
  String activityMode;

  EngineConfig({
    this.speed = 2.49,
    this.cadence = 170.0,
    this.loopCount = 1,
    this.fusionEnabled = true,
    this.fixedMode = false,
    this.closedRoute = true,
    this.roundTrip = false,
    this.altitudeMeters = 8.0,
    this.terrainAltitude = true,
    this.accuracyMeters = 5.0,
    this.activityMode = 'run',
  });

  factory EngineConfig.fromJson(Map<String, dynamic> j) => EngineConfig(
    speed: (j['speed'] as num?)?.toDouble() ?? 2.49,
    cadence: ((j['cadence'] as num?)?.toDouble() ?? 170.0).clamp(100.0, 260.0),
    loopCount: (j['loop'] as num?)?.toInt() ?? 1,
    fusionEnabled: j['fusion'] as bool? ?? true,
    fixedMode: j['fixedMode'] as bool? ?? false,
    closedRoute: j['closedRoute'] as bool? ?? true,
    roundTrip: j['roundTrip'] as bool? ?? false,
    altitudeMeters: (j['altitudeMeters'] as num?)?.toDouble() ?? 8.0,
    terrainAltitude: j['terrainAltitude'] as bool? ?? true,
    accuracyMeters: (j['accuracyMeters'] as num?)?.toDouble() ?? 5.0,
    activityMode: j['activityMode'] as String? ?? 'run',
  );

  Map<String, dynamic> toJson() => {
    'speed': speed,
    'cadence': cadence,
    'loop': loopCount,
    'fusion': fusionEnabled,
    'fixedMode': fixedMode,
    'closedRoute': closedRoute,
    'roundTrip': roundTrip,
    'altitudeMeters': altitudeMeters,
    'terrainAltitude': terrainAltitude,
    'accuracyMeters': accuracyMeters,
    'activityMode': activityMode,
  };
}

class SavedRoute {
  final String id;
  final String name;
  final List<Coord> points;
  final int updatedAt;
  final bool favorite;
  final String note;

  const SavedRoute({
    required this.id,
    required this.name,
    required this.points,
    this.updatedAt = 0,
    this.favorite = false,
    this.note = '',
  });

  bool get isFixedPoint => points.length == 1;

  SavedRoute copyWith({
    String? id,
    String? name,
    List<Coord>? points,
    int? updatedAt,
    bool? favorite,
    String? note,
  }) => SavedRoute(
    id: id ?? this.id,
    name: name ?? this.name,
    points: points ?? this.points,
    updatedAt: updatedAt ?? this.updatedAt,
    favorite: favorite ?? this.favorite,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'updatedAt': updatedAt,
    if (favorite) 'favorite': favorite,
    if (note.isNotEmpty) 'note': note,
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
    favorite: j['favorite'] as bool? ?? false,
    note: j['note'] as String? ?? '',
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
  final String activityMode;

  const RunRecord({
    required this.id,
    required this.endedAt,
    required this.routeName,
    required this.distance,
    required this.steps,
    required this.laps,
    required this.duration,
    required this.reason,
    this.activityMode = 'run',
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
    'activityMode': activityMode,
  };

  factory RunRecord.fromJson(Map<String, dynamic> j) {
    final rawDist = (j['distance'] as num?)?.toDouble() ?? 0;
    return RunRecord(
      id: (j['id'] as num?)?.toInt() ?? 0,
      endedAt: (j['end'] as num?)?.toInt() ?? 0,
      routeName: j['route'] as String? ?? '',
      distance: rawDist.isFinite && rawDist >= 0 ? rawDist : 0,
      steps: ((j['steps'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
      laps: ((j['laps'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
      duration: ((j['duration'] as num?)?.toInt() ?? 0).clamp(0, 1 << 30),
      reason: j['reason'] as String? ?? '',
      activityMode: j['activityMode'] as String? ?? 'run',
    );
  }
}
