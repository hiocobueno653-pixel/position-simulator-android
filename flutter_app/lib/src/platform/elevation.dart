import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../core/geo.dart';
import '../core/models.dart';

typedef ElevationFetch = Future<List<double>> Function(List<Coord> gpsPoints);

/// Open-Meteo / Copernicus GLO-90 terrain heights. Inputs are map GCJ-02;
/// requests use WGS-84 and batches of at most 100 points. No fabricated fallback.
class ElevationService {
  static const int maxCacheEntries = 2500;
  final ElevationFetch _fetch;
  final Map<String, double> _cache = {};
  final Map<String, Future<double>> _inFlight = {};

  ElevationService({ElevationFetch? fetch}) : _fetch = fetch ?? _request;

  int get cacheSize => _cache.length;
  void clearCache() => _cache.clear();

  static String key(Coord c) =>
      '${c.lat.toStringAsFixed(5)},${c.lng.toStringAsFixed(5)}';

  void _putCache(String k, double value) {
    _cache.remove(k);
    _cache[k] = value;
    while (_cache.length > maxCacheEntries) {
      _cache.remove(_cache.keys.first);
    }
  }

  double? _getCache(String k) {
    final v = _cache.remove(k);
    if (v != null) _cache[k] = v;
    return v;
  }

  Future<List<double>> lookup(List<Coord> mapPoints) async {
    validateRoute(mapPoints);
    if (mapPoints.isEmpty) return const [];
    final gps = mapPoints.map(Geo.gcjToWgs).toList();

    final toFetch = <String, Coord>{};
    final waitExisting = <String, Future<double>>{};
    for (final p in gps) {
      final k = key(p);
      if (_getCache(k) != null) continue;
      final existing = _inFlight[k];
      if (existing != null) {
        waitExisting[k] = existing;
      } else {
        toFetch.putIfAbsent(k, () => p);
      }
    }

    if (toFetch.isNotEmpty) {
      final entries = toFetch.entries.toList();
      for (var start = 0; start < entries.length; start += 100) {
        final batch = entries.skip(start).take(100).toList();
        final completers = <String, Completer<double>>{
          for (final e in batch) e.key: Completer<double>(),
        };
        for (final e in completers.entries) {
          // 防止无并发等待者时 completeError 触发未捕获的 Zone 异常；
          // 并发等待方直接 await _inFlight[k] 仍会正常收到错误。
          e.value.future.ignore();
          _inFlight[e.key] = e.value.future;
        }
        try {
          final heights = await _fetch(batch.map((e) => e.value).toList());
          if (heights.length != batch.length ||
              heights.any((h) => !h.isFinite || h < -500 || h > 10000)) {
            throw const FormatException('高程服务没有返回有效海拔');
          }
          for (var i = 0; i < batch.length; i++) {
            final k = batch[i].key;
            final h = heights[i];
            _putCache(k, h);
            completers[k]!.complete(h);
          }
        } catch (err, st) {
          for (final c in completers.values) {
            if (!c.isCompleted) c.completeError(err, st);
          }
          rethrow;
        } finally {
          for (final k in completers.keys) {
            _inFlight.remove(k);
          }
        }
      }
    }

    if (waitExisting.isNotEmpty) {
      await Future.wait(waitExisting.values);
    }

    return gps.map((p) {
      final v = _getCache(key(p));
      if (v == null) throw const FormatException('高程服务没有返回有效海拔');
      return v;
    }).toList();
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
    } on TimeoutException {
      throw const HttpException('海拔查询超时，请检查网络后重试');
    } on SocketException {
      throw const HttpException('无法连接海拔服务，请检查网络连接');
    } finally {
      client.close(force: true);
    }
  }
}
