import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:cross_file/cross_file.dart';
import 'package:fit_tool/fit_tool.dart';
import 'package:xml/xml.dart';
import 'app_prefs.dart';

extension GpsFormatter on double {
  static final Pattern _trimZeros = RegExp(r'\.?0+$');
  String toGpsString() {
    return toStringAsFixed(10).replaceFirst(_trimZeros, '');
  }
}

class CoordinateConverter {
  static const double earthR = 6378137.0;
  static const double ee = 0.00669342162296594323;

  /// 判断是否在中国境外
  static bool outOfChina(double lat, double lng) {
    if (lng < 72.004 || lng > 137.8347) return true;
    if (lat < 0.8293 || lat > 55.8271) return true;
    return false;
  }

  /// 转换偏移量辅助函数
  static List<double> _transform(double x, double y) {
    final double xy = x * y;
    final double absX = math.sqrt(x.abs());
    final double xPi = x * math.pi;
    final double yPi = y * math.pi;
    final double d = 20.0 * math.sin(6.0 * xPi) + 20.0 * math.sin(2.0 * xPi);

    double lat = d;
    double lng = d;

    lat += 20.0 * math.sin(yPi) + 40.0 * math.sin(yPi / 3.0);
    lng += 20.0 * math.sin(xPi) + 40.0 * math.sin(xPi / 3.0);

    lat += 160.0 * math.sin(yPi / 12.0) + 320.0 * math.sin(yPi / 30.0);
    lng += 150.0 * math.sin(xPi / 12.0) + 300.0 * math.sin(xPi / 30.0);

    lat *= 2.0 / 3.0;
    lng *= 2.0 / 3.0;

    lat += -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * xy + 0.2 * absX;
    lng += 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * xy + 0.1 * absX;

    return [lat, lng];
  }

  /// 计算经纬度差值 (WGS-84 -> GCJ-02 偏移量)
  static List<double> _delta(double lat, double lng) {
    final List<double> t = _transform(lng - 105.0, lat - 35.0);
    double dLat = t[0];
    double dLng = t[1];

    final double radLat = lat / 180.0 * math.pi;
    double magic = math.sin(radLat);
    magic = 1 - ee * magic * magic;
    final double sqrtMagic = math.sqrt(magic);

    dLat =
        (dLat * 180.0) / ((earthR * (1 - ee)) / (magic * sqrtMagic) * math.pi);
    dLng = (dLng * 180.0) / (earthR / sqrtMagic * math.cos(radLat) * math.pi);
    return [dLat, dLng];
  }

  /// WGS-84 转换为 GCJ-02
  static List<double> wgs2GCJ(double wgsLat, double wgsLng) {
    if (outOfChina(wgsLat, wgsLng)) {
      return [wgsLat, wgsLng];
    }
    final List<double> d = _delta(wgsLat, wgsLng);
    return [wgsLat + d[0], wgsLng + d[1]];
  }

  /// GCJ-02 转换为 WGS-84 (精确迭代版)
  static List<double> gcj2WGSExact(double gcjLat, double gcjLng) {
    if (outOfChina(gcjLat, gcjLng)) {
      return [gcjLat, gcjLng];
    }

    double newLat = gcjLat;
    double newLng = gcjLng;
    double oldLat, oldLng;
    const double threshold = 1e-6;

    for (int i = 0; i < 30; i++) {
      oldLat = newLat;
      oldLng = newLng;

      final List<double> d = _delta(newLat, newLng);
      newLat = gcjLat - d[0];
      newLng = gcjLng - d[1];

      if (math.max((oldLat - newLat).abs(), (oldLng - newLng).abs()) <
          threshold) {
        break;
      }
    }
    return [newLat, newLng];
  }

  static List<double> convert(double lat, double lng, CoordMode mode) {
    switch (mode) {
      case CoordMode.none:
        return [lat, lng];
      case CoordMode.gcjToWgs:
        return gcj2WGSExact(lat, lng);
      case CoordMode.wgsToGcj:
        return wgs2GCJ(lat, lng);
    }
  }
}

class ActivityFileSummary {
  final String fileName;
  final int fileSizeBytes;
  final int trackPoints;
  final List<({double lat, double lng})> previewPoints;
  final double? distanceMeters;
  final double? durationSeconds;
  final int? ascentMeters;
  final double? startLat;
  final double? startLng;
  final String suggestedSport;

  const ActivityFileSummary({
    required this.fileName,
    required this.fileSizeBytes,
    this.trackPoints = 0,
    this.previewPoints = const [],
    this.distanceMeters,
    this.durationSeconds,
    this.ascentMeters,
    this.startLat,
    this.startLng,
    this.suggestedSport = 'Default',
  });

  String get formattedSize {
    if (fileSizeBytes < 1024) return '$fileSizeBytes B';
    if (fileSizeBytes < 1024 * 1024) {
      return '${(fileSizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String get formattedDistance {
    if (distanceMeters == null || distanceMeters! <= 0) return '--';
    return '${(distanceMeters! / 1000).toStringAsFixed(2)} km';
  }

  String get formattedDuration {
    if (durationSeconds == null || durationSeconds! <= 0) return '--';
    final totalSec = durationSeconds!.round();
    final h = totalSec ~/ 3600;
    final m = (totalSec % 3600) ~/ 60;
    final s = totalSec % 60;
    if (h > 0) {
      return '$h:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
    }
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String get formattedAscent {
    if (ascentMeters == null || ascentMeters! < 0) return '--';
    return '$ascentMeters m';
  }
}

class CoordFixer {
  static void _updateCoords(
    double? latField,
    double? lngField,
    CoordMode mode,
    void Function(double lat, double lng) onUpdate,
  ) {
    if (latField != null && lngField != null && mode != CoordMode.none) {
      final List<double> converted = CoordinateConverter.convert(
        latField,
        lngField,
        mode,
      );
      onUpdate(converted[0], converted[1]);
    }
  }

  static List<({double lat, double lng})> _downsample(
    List<({double lat, double lng})> raw, {
    int maxPoints = 400,
  }) {
    if (raw.length <= maxPoints) return raw;
    final step = (raw.length - 1) / (maxPoints - 1);
    final sampled = <({double lat, double lng})>[];
    for (int i = 0; i < maxPoints - 1; i++) {
      sampled.add(raw[(i * step).round()]);
    }
    sampled.add(raw.last);
    return sampled;
  }

  static Future<ActivityFileSummary> inspectFile(XFile inputFile) async {
    int fileSize = 0;
    try {
      final bytes = await inputFile.readAsBytes();
      fileSize = bytes.length;
      final ext = inputFile.name.split('.').last.toLowerCase();
      if (ext == 'fit') {
        final fitFile = FitFile.fromBytes(bytes);
        final rawCoords = <({double lat, double lng})>[];
        double? distance;
        double? duration;
        int? ascent;
        String sport = 'Default';

        for (final record in fitFile.records) {
          final msg = record.message;
          if (msg is RecordMessage) {
            if (msg.positionLat != null && msg.positionLong != null) {
              rawCoords.add((lat: msg.positionLat!, lng: msg.positionLong!));
            }
          } else if (msg is SessionMessage) {
            distance ??= msg.totalDistance;
            duration ??= msg.totalTimerTime ?? msg.totalElapsedTime;
            ascent ??= msg.totalAscent;
            if (msg.sport == Sport.cycling) {
              sport = 'Ride';
            } else if (msg.sport == Sport.running) {
              sport = 'Run';
            }
          }
        }

        return ActivityFileSummary(
          fileName: inputFile.name,
          fileSizeBytes: bytes.length,
          trackPoints: rawCoords.length,
          previewPoints: _downsample(rawCoords),
          distanceMeters: distance,
          durationSeconds: duration,
          ascentMeters: ascent,
          startLat: rawCoords.firstOrNull?.lat,
          startLng: rawCoords.firstOrNull?.lng,
          suggestedSport: sport,
        );
      } else if (ext == 'gpx') {
        final doc = XmlDocument.parse(utf8.decode(bytes));
        final pts = doc.findAllElements('trkpt').toList();
        final rawCoords = <({double lat, double lng})>[];
        for (final pt in pts) {
          final la = double.tryParse(pt.getAttribute('lat') ?? '');
          final lo = double.tryParse(pt.getAttribute('lon') ?? '');
          if (la != null && lo != null) {
            rawCoords.add((lat: la, lng: lo));
          }
        }
        return ActivityFileSummary(
          fileName: inputFile.name,
          fileSizeBytes: bytes.length,
          trackPoints: rawCoords.length,
          previewPoints: _downsample(rawCoords),
          startLat: rawCoords.firstOrNull?.lat,
          startLng: rawCoords.firstOrNull?.lng,
        );
      } else if (ext == 'tcx') {
        final doc = XmlDocument.parse(utf8.decode(bytes));
        final lats = doc.findAllElements('LatitudeDegrees').toList();
        final rawCoords = <({double lat, double lng})>[];
        for (final latElem in lats) {
          final la = double.tryParse(latElem.innerText.trim());
          final lngElem =
              latElem.parent?.findElements('LongitudeDegrees').firstOrNull;
          final lo = double.tryParse(lngElem?.innerText.trim() ?? '');
          if (la != null && lo != null) {
            rawCoords.add((lat: la, lng: lo));
          }
        }
        return ActivityFileSummary(
          fileName: inputFile.name,
          fileSizeBytes: bytes.length,
          trackPoints: rawCoords.length,
          previewPoints: _downsample(rawCoords),
          startLat: rawCoords.firstOrNull?.lat,
          startLng: rawCoords.firstOrNull?.lng,
        );
      }
    } catch (_) {
      // Fallback to basic file info if parsing fails
    }

    return ActivityFileSummary(
      fileName: inputFile.name,
      fileSizeBytes: fileSize,
    );
  }

  static Future<Uint8List> processFitBytes(
    Uint8List fitBytes, {
    CoordMode mode = CoordMode.gcjToWgs,
  }) async {
    if (mode == CoordMode.none) return fitBytes;
    final fitFile = FitFile.fromBytes(fitBytes);

    for (final record in fitFile.records) {
      final msg = record.message;
      switch (msg) {
        case RecordMessage m:
          _updateCoords(m.positionLat, m.positionLong, mode, (la, lo) {
            m.positionLat = la;
            m.positionLong = lo;
          });
        case CoursePointMessage m:
          _updateCoords(m.positionLat, m.positionLong, mode, (la, lo) {
            m.positionLat = la;
            m.positionLong = lo;
          });
        case SegmentPointMessage m:
          _updateCoords(m.positionLat, m.positionLong, mode, (la, lo) {
            m.positionLat = la;
            m.positionLong = lo;
          });
        case SegmentLapMessage m:
          _updateCoords(m.startPositionLat, m.startPositionLong, mode, (la, lo) {
            m.startPositionLat = la;
            m.startPositionLong = lo;
          });
          _updateCoords(m.endPositionLat, m.endPositionLong, mode, (la, lo) {
            m.endPositionLat = la;
            m.endPositionLong = lo;
          });
        case LapMessage m:
          _updateCoords(m.startPositionLat, m.startPositionLong, mode, (la, lo) {
            m.startPositionLat = la;
            m.startPositionLong = lo;
          });
          _updateCoords(m.endPositionLat, m.endPositionLong, mode, (la, lo) {
            m.endPositionLat = la;
            m.endPositionLong = lo;
          });
        case SessionMessage m:
          _updateCoords(m.startPositionLat, m.startPositionLong, mode, (la, lo) {
            m.startPositionLat = la;
            m.startPositionLong = lo;
          });
          _updateCoords(m.necLat, m.necLong, mode, (la, lo) {
            m.necLat = la;
            m.necLong = lo;
          });
          _updateCoords(m.swcLat, m.swcLong, mode, (la, lo) {
            m.swcLat = la;
            m.swcLong = lo;
          });
      }
    }

    fitFile.crc = null; // 重新计算 CRC
    return fitFile.toBytes();
  }

  static Future<XFile> processFit(XFile inputFile, CoordMode mode) async {
    if (mode == CoordMode.none) return inputFile;
    final bytes = await inputFile.readAsBytes();
    final outBytes = await processFitBytes(bytes, mode: mode);
    // Deliberately omit path so downstream readers always consume corrected bytes.
    return XFile.fromData(outBytes, name: inputFile.name);
  }

  static Future<XFile> processGpx(XFile inputFile, CoordMode mode) async {
    if (mode == CoordMode.none) return inputFile;
    final gpxString = await inputFile.readAsString();
    final document = XmlDocument.parse(gpxString);
    const coordinateTags = ['trkpt', 'wpt', 'rtept'];

    for (final tagName in coordinateTags) {
      final elements = document.findAllElements(tagName);
      for (final element in elements) {
        final latAttr = element.getAttribute('lat');
        final lonAttr = element.getAttribute('lon');
        if (latAttr != null && lonAttr != null) {
          final double? lat = double.tryParse(latAttr);
          final double? lng = double.tryParse(lonAttr);
          if (lat != null && lng != null) {
            final List<double> corrected = CoordinateConverter.convert(
              lat,
              lng,
              mode,
            );
            element.setAttribute('lat', corrected[0].toGpsString());
            element.setAttribute('lon', corrected[1].toGpsString());
          }
        }
      }
    }
    return XFile.fromData(
      Uint8List.fromList(utf8.encode(document.toXmlString(pretty: true))),
      name: inputFile.name,
    );
  }

  static Future<XFile> processTcx(XFile inputFile, CoordMode mode) async {
    if (mode == CoordMode.none) return inputFile;
    final tcxString = await inputFile.readAsString();
    final document = XmlDocument.parse(tcxString);
    final allLatitudes = document.findAllElements('LatitudeDegrees');

    for (final latElem in allLatitudes) {
      final parent = latElem.parent;
      if (parent == null) continue;
      final lngElem = parent.findElements('LongitudeDegrees').firstOrNull;
      if (lngElem != null) {
        final double? lat = double.tryParse(latElem.innerText.trim());
        final double? lng = double.tryParse(lngElem.innerText.trim());
        if (lat != null && lng != null) {
          final List<double> corrected = CoordinateConverter.convert(
            lat,
            lng,
            mode,
          );
          latElem.innerText = corrected[0].toGpsString();
          lngElem.innerText = corrected[1].toGpsString();
        }
      }
    }
    return XFile.fromData(
      Uint8List.fromList(utf8.encode(document.toXmlString(pretty: true))),
      name: inputFile.name,
    );
  }

  static Future<XFile> processFile(
    XFile inputFile,
    String fileType, {
    CoordMode mode = CoordMode.gcjToWgs,
  }) async {
    if (mode == CoordMode.none) return inputFile;
    if (fileType == 'fit') {
      return await processFit(inputFile, mode);
    } else if (fileType == 'tcx') {
      return await processTcx(inputFile, mode);
    } else if (fileType == 'gpx') {
      return await processGpx(inputFile, mode);
    } else {
      throw Exception('Unsupported file type: $fileType');
    }
  }
}
