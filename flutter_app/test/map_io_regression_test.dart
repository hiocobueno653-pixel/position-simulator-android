import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/core/geo.dart';
import 'package:position_simulator/src/core/gpx.dart';
import 'package:position_simulator/src/core/models.dart';
import 'package:position_simulator/src/core/ndef_codec.dart';
import 'package:position_simulator/src/core/engine.dart';

void main() {
  const gps = Coord(31.2304, 121.4737);
  test(
    'repeated coordinate system selection preserves the exact map anchor',
    () {
      final map = Geo.wgsToGcj(gps), draft = CoordinateDraft(Geo.wgsToGcj(gps));
      for (var i = 0; i < 100; i++) {
        for (final s in CoordinateSystem.values) {
          draft.switchTo(s, draft.latitude, draft.longitude);
        }
      }
      expect(draft.read(draft.latitude, draft.longitude), map);
    },
  );
  test(
    'invalid coordinate system edit is rejected without corrupting the anchor',
    () {
      final draft = CoordinateDraft(Geo.wgsToGcj(gps));
      expect(
        () => draft.switchTo(CoordinateSystem.bd09, '999', '121'),
        throwsArgumentError,
      );
      expect(draft.system, CoordinateSystem.wgs84);
    },
  );
  test(
    'all coordinate input systems produce the intended WGS system location',
    () {
      final map = Geo.wgsToGcj(gps);
      for (final s in CoordinateSystem.values) {
        final e = CampusRunEngine();
        e.fixedMode = true;
        e.replaceRoute([s.toMap(s.fromMap(map))]);
        final loc = e.makeLocation();
        expect(Geo.distance(gps, Coord(loc.lat, loc.lng)), lessThan(1));
      }
    },
  );
  test('GPX accepts namespaces, single quotes and either attribute order', () {
    final route = GpxFiles.parse(
      "<g:gpx xmlns:g='http://www.topografix.com/GPX/1/1'><g:trk><g:name>测试</g:name><g:trkseg><g:trkpt lon='121.4737' lat='31.2304'/></g:trkseg></g:trk></g:gpx>",
    );
    expect(route.name, '测试');
    expect(Geo.distance(gps, Geo.gcjToWgs(route.points.first)), lessThan(.1));
  });
  test('GPX export escapes route names and preserves GPS coordinates', () {
    final result = GpxFiles.parse(
      GpxFiles.export('A & <B> "route"', [Geo.wgsToGcj(gps)]),
    );
    expect(result.name, 'A & <B> "route"');
    expect(Geo.distance(gps, Geo.gcjToWgs(result.points.first)), lessThan(.1));
  });
  test('GPX rejects entities and invalid coordinates', () {
    expect(
      () => GpxFiles.parse(
        '<!DOCTYPE gpx [<!ENTITY x SYSTEM "file:///private">]><gpx/>',
      ),
      throwsFormatException,
    );
    expect(
      () => GpxFiles.parse('<gpx><wpt lat="NaN" lon="121"/></gpx>'),
      throwsArgumentError,
    );
    expect(
      () => GpxFiles.parse('<gpx><wpt lat="91" lon="121"/></gpx>'),
      throwsArgumentError,
    );
  });
  test('GPX rejects oversized files and too many points', () {
    expect(
      () => GpxFiles.parse(' ' * (2 * 1024 * 1024 + 1)),
      throwsFormatException,
    );
    expect(
      () => GpxFiles.parse(
        '<gpx>${List.filled(2001, '<wpt lat="31" lon="121"/>').join()}</gpx>',
      ),
      throwsFormatException,
    );
  });
  test('ordinary UTF16 NDEF text tags decode correctly', () {
    final bytes = Uint8List.fromList([
      0xd1,
      1,
      9,
      0x54,
      0x82,
      0x7a,
      0x68,
      0xfe,
      0xff,
      0x4f,
      0x60,
      0x59,
      0x7d,
    ]);
    expect(NdefCodec.decode(bytes).single.value, '你好');
  });
  test(
    'standard URI identifier codes decode without substituting wrong schemes',
    () {
      expect(
        NdefCodec.decode(Uint8List.fromList([0xd1, 1, 2, 0x55, 0x0d, 0x78]))
            .single
            .value,
        'ftp://x',
      );
      expect(
        NdefCodec.decode(Uint8List.fromList([0xd1, 1, 2, 0x55, 0x23, 0x78]))
            .single
            .value,
        'urn:nfc:x',
      );
    },
  );
  test('moving mode does not silently replace a single point with an invented route', () {
    final e = CampusRunEngine();
    e.replaceRoute([Geo.wgsToGcj(gps)]);
    expect(e.start(), isFalse);
    expect(e.routeSize, 1);
  });
}
