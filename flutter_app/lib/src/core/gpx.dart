import 'dart:convert';

import 'package:xml/xml.dart';

import 'geo.dart';
import 'models.dart';

class GpxRoute {
  final String name;
  final List<Coord> points;
  const GpxRoute(this.name, this.points);
}

class GpxFiles {
  static GpxRoute parse(String value) {
    if (utf8.encode(value).length > 2 * 1024 * 1024) {
      throw const FormatException('GPX 文件不得超过 2 MB');
    }
    if (RegExp(
      r'<!\s*(DOCTYPE|ENTITY)',
      caseSensitive: false,
    ).hasMatch(value)) {
      throw const FormatException('GPX 不支持外部实体或文档类型声明');
    }
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(value);
    } catch (_) {
      throw const FormatException('GPX 文件格式错误，请确认选择了正确的 GPX 文件');
    }
    if (doc.rootElement.name.local != 'gpx') {
      throw const FormatException('请选择有效 GPX 文件');
    }
    final elements = doc.descendants.whereType<XmlElement>().toList();
    final trkpts = elements.where((e) => e.name.local == 'trkpt').toList();
    final rtepts = elements.where((e) => e.name.local == 'rtept').toList();
    final wpts = elements.where((e) => e.name.local == 'wpt').toList();
    // 优先使用轨迹点，其次路线点，最后路标点；避免混合 <wpt> 与 <trkpt> 造成轨迹来回跳变。
    final source = trkpts.isNotEmpty
        ? trkpts
        : (rtepts.isNotEmpty ? rtepts : wpts);
    final points = <Coord>[];
    for (final element in source) {
      final lat = double.tryParse((element.getAttribute('lat') ?? '').trim()),
          lng = double.tryParse((element.getAttribute('lon') ?? '').trim());
      if (lat == null || lng == null) {
        throw const FormatException('GPX 中存在无效坐标');
      }
      final heights = element.childElements.where((e) => e.name.local == 'ele');
      double? altitude;
      if (heights.isNotEmpty) {
        final rawEle = heights.first.innerText.trim();
        if (rawEle.isNotEmpty) {
          altitude = double.tryParse(rawEle);
          if (altitude == null ||
              !altitude.isFinite ||
              altitude < -500 ||
              altitude > 10000) {
            throw const FormatException('GPX 海拔超出有效范围');
          }
        }
      }
      final gps = Coord(lat, lng, altitude: altitude);
      validateCoordinate(gps);
      points.add(Geo.wgsToGcj(gps));
      if (points.length > 2000) throw const FormatException('GPX 最多支持 2000 个点');
    }
    if (points.isEmpty) throw const FormatException('GPX 中没有路线点');
    final names = elements
        .where((e) => e.name.local == 'name')
        .map((e) => e.innerText.trim())
        .where((n) => n.isNotEmpty);
    return GpxRoute(
      names.isEmpty ? '导入的路线' : names.first,
      List.unmodifiable(points),
    );
  }

  static String export(String name, List<Coord> points) {
    validateRoute(points);
    final b = XmlBuilder();
    b.processing('xml', 'version="1.0" encoding="UTF-8"');
    b.element(
      'gpx',
      attributes: {
        'version': '1.1',
        'creator': 'WaySpace',
        'xmlns': 'http://www.topografix.com/GPX/1/1',
      },
      nest: () {
        b.element(
          'trk',
          nest: () {
            b.element('name', nest: name);
            b.element(
              'trkseg',
              nest: () {
                for (final point in points) {
                  final gps = Geo.gcjToWgs(point);
                  b.element(
                    'trkpt',
                    attributes: {
                      'lat': gps.lat.toStringAsFixed(8),
                      'lon': gps.lng.toStringAsFixed(8),
                    },
                    nest: point.altitude == null
                        ? null
                        : () {
                            b.element(
                              'ele',
                              nest: point.altitude!.toStringAsFixed(2),
                            );
                          },
                  );
                }
              },
            );
          },
        );
      },
    );
    return b.buildDocument().toXmlString(pretty: true);
  }
}
