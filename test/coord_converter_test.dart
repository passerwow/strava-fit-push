import 'package:flutter_test/flutter_test.dart';
import 'package:strava_auto/app_prefs.dart';
import 'package:strava_auto/coord_fixer.dart';
import 'package:strava_auto/track_map_preview.dart';

void main() {
  group('CoordinateConverter', () {
    test('none mode returns identical coordinates', () {
      final res = CoordinateConverter.convert(30.4012, 104.0721, CoordMode.none);
      expect(res[0], 30.4012);
      expect(res[1], 104.0721);
    });

    test('WGS-84 <-> GCJ-02 round-trip at Xinglong Lake is accurate within 1e-5 deg', () {
      const wgsLat = 30.4012;
      const wgsLng = 104.0721;

      final gcj = CoordinateConverter.convert(wgsLat, wgsLng, CoordMode.wgsToGcj);
      // In Chengdu, GCJ-02 is shifted south-east relative to WGS-84
      expect(gcj[0], lessThan(wgsLat));
      expect(gcj[1], greaterThan(wgsLng));

      final backToWgs = CoordinateConverter.convert(
        gcj[0],
        gcj[1],
        CoordMode.gcjToWgs,
      );
      expect((backToWgs[0] - wgsLat).abs(), lessThan(1e-5));
      expect((backToWgs[1] - wgsLng).abs(), lessThan(1e-5));
    });

    test('coordinates outside China are not modified', () {
      final res = CoordinateConverter.convert(37.7749, -122.4194, CoordMode.gcjToWgs);
      expect(res[0], 37.7749);
      expect(res[1], -122.4194);
    });
  });

  group('TrackMapPreview projection', () {
    test('Web Mercator tile indices match Xinglong Lake at zoom 14', () {
      final tx = (TrackMapPreview.lngToWorldX(104.07, 14) / 256.0).floor();
      final ty = (TrackMapPreview.latToWorldY(30.40, 14) / 256.0).floor();
      expect(tx, 12928);
      expect(ty, 6738);

      // Monotonicity check
      expect(
        TrackMapPreview.lngToWorldX(104.08, 14),
        greaterThan(TrackMapPreview.lngToWorldX(104.07, 14)),
      );
      expect(
        TrackMapPreview.latToWorldY(30.41, 14),
        lessThan(TrackMapPreview.latToWorldY(30.40, 14)),
      );
    });
  });
}
