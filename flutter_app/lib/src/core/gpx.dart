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
    final doc = XmlDocument.parse(value);
    if (doc.rootElement.name.local != 'gpx') {
      throw const FormatException('请选择有效 GPX 文件');
    }
    final elements = doc.descendants.whereType<XmlElement>();
    final points = <Coord>[];
    for (final element in elements.where(
      (e) => ['trkpt', 'rtept', 'wpt'].contains(e.name.local),
    )) {
      final lat = double.tryParse(element.getAttribute('lat') ?? ''),
          lng = double.tryParse(element.getAttribute('lon') ?? '');
      if (lat == null || lng == null) {
        throw const FormatException('GPX 中存在无效坐标');
      }
      final heights = element.childElements.where((e) => e.name.local == 'ele');
      final altitude = heights.isEmpty
          ? null
          : double.tryParse(heights.first.innerText);
      if (altitude != null &&
          (!altitude.isFinite || altitude < -500 || altitude > 10000)) {
        throw const FormatException('GPX 海拔超出有效范围');
      }
      final gps = Coord(lat, lng, altitude: altitude);
      validateCoordinate(gps);
      points.add(Geo.wgsToGcj(gps));
      if (points.length > 2000) throw const FormatException('GPX 最多支持 2000 个点');
    }
    if (points.isEmpty) throw const FormatException('GPX 中没有路线点');
    final names = elements.where((e) => e.name.local == 'name');
    return GpxRoute(
      names.isEmpty ? '导入的路线' : names.first.innerText,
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
        'creator': '位置模拟',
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
