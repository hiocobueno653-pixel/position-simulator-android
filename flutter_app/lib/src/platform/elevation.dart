import 'dart:convert';
import 'dart:io';

import '../core/geo.dart';
import '../core/models.dart';

typedef ElevationFetch = Future<List<double>> Function(List<Coord> gpsPoints);

/// Open-Meteo / Copernicus GLO-90 terrain heights. Inputs are map GCJ-02;
/// requests use WGS-84 and batches of at most 100 points. No fabricated fallback.
class ElevationService {
  final ElevationFetch _fetch;
  final Map<String, double> _cache = {};
  ElevationService({ElevationFetch? fetch}) : _fetch = fetch ?? _request;
  static String key(Coord c) =>
      '${c.lat.toStringAsFixed(5)},${c.lng.toStringAsFixed(5)}';
  Future<List<double>> lookup(List<Coord> mapPoints) async {
    validateRoute(mapPoints);
    final gps = mapPoints.map(Geo.gcjToWgs).toList();
    final missing = <String, Coord>{
      for (final p in gps)
        if (!_cache.containsKey(key(p))) key(p): p,
    };
    final entries = missing.entries.toList();
    for (var start = 0; start < entries.length; start += 100) {
      final batch = entries.skip(start).take(100).toList();
      final heights = await _fetch(batch.map((e) => e.value).toList());
      if (heights.length != batch.length ||
          heights.any((h) => !h.isFinite || h < -500 || h > 10000)) {
        throw const FormatException('高程服务没有返回有效海拔');
      }
      for (var i = 0; i < batch.length; i++) {
        _cache[batch[i].key] = heights[i];
      }
    }
    final result = gps.map((p) => _cache[key(p)]!).toList();
    if (_cache.length > 2500) _cache.clear();
    return result;
  }

  static Future<List<double>> _request(List<Coord> gps) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final uri = Uri.https('api.open-meteo.com', '/v1/elevation', {
        'latitude': gps.map((p) => p.lat.toStringAsFixed(6)).join(','),
        'longitude': gps.map((p) => p.lng.toStringAsFixed(6)).join(','),
      });
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 10));
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      if (response.statusCode != 200) {
        throw HttpException('海拔查询服务暂不可用（${response.statusCode}）');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 12))) {
        bytes.addAll(chunk);
        if (bytes.length > 65536) throw const FormatException('高程响应过大');
      }
      final raw = jsonDecode(utf8.decode(bytes));
      if (raw is! Map || raw['elevation'] is! List) {
        throw const FormatException('高程响应格式无效');
      }
      return (raw['elevation'] as List).map((e) {
        if (e is! num) throw const FormatException('此位置没有可用高程');
        return e.toDouble();
      }).toList();
    } finally {
      client.close(force: true);
    }
  }
}
