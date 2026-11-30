import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'app_prefs.dart';
import 'coord_fixer.dart';

const ColorFilter _kDarkMapFilter = ColorFilter.matrix(<double>[
  -0.82, 0, 0, 0, 225,
  0, -0.82, 0, 0, 228,
  0, 0, -0.78, 0, 232,
  0, 0, 0, 1, 0,
]);

class TrackMapPreview extends StatefulWidget {
  final List<({double lat, double lng})> rawPoints;
  final CoordMode coordMode;
  final MapLayerStyle? initialLayer;
  final double height;

  const TrackMapPreview({
    super.key,
    required this.rawPoints,
    required this.coordMode,
    this.initialLayer,
    this.height = 220,
  });

  static double lngToWorldX(double lng, int z) =>
      (lng + 180.0) / 360.0 * 256.0 * (1 << z);

  static double latToWorldY(double lat, int z) {
    final clamped = lat.clamp(-85.05112878, 85.05112878);
    final rad = clamped * math.pi / 180.0;
    final mercN = math.log(math.tan(rad) + 1.0 / math.cos(rad));
    return (1.0 - mercN / math.pi) / 2.0 * 256.0 * (1 << z);
  }

  @override
  State<TrackMapPreview> createState() => _TrackMapPreviewState();
}

class _TrackMapPreviewState extends State<TrackMapPreview> {
  late MapLayerStyle _layer = widget.initialLayer ?? AppPrefs().defaultMapLayer;
  int _zoomDelta = 0;

  @override
  void didUpdateWidget(covariant TrackMapPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialLayer != widget.initialLayer &&
        widget.initialLayer != null) {
      _layer = widget.initialLayer!;
    }
  }

  ({double lat, double lng}) _projectForLayer(double lat, double lng) {
    if (_layer.isGcj02) {
      final g = CoordinateConverter.wgs2GCJ(lat, lng);
      return (lat: g[0], lng: g[1]);
    }
    return (lat: lat, lng: lng);
  }

  int _computeFitZoom(
    double minLat,
    double maxLat,
    double minLng,
    double maxLng,
    double width,
    double height,
  ) {
    // Include small margin so switching GCJ<->WGS (~300m) stays in view.
    final padLat = math.max((maxLat - minLat) * 0.15, 0.0035);
    final padLng = math.max((maxLng - minLng) * 0.15, 0.0035);
    final nLat = maxLat + padLat;
    final sLat = minLat - padLat;
    final eLng = maxLng + padLng;
    final wLng = minLng - padLng;

    for (int z = 17; z >= 7; z--) {
      final pxW =
          (TrackMapPreview.lngToWorldX(eLng, z) -
                  TrackMapPreview.lngToWorldX(wLng, z))
              .abs();
      final pxH =
          (TrackMapPreview.latToWorldY(sLat, z) -
                  TrackMapPreview.latToWorldY(nLat, z))
              .abs();
      if (pxW <= width * 0.82 && pxH <= height * 0.82) {
        return z;
      }
    }
    return 7;
  }

  @override
  Widget build(BuildContext context) {
    final pts = widget.rawPoints;
    if (pts.isEmpty) {
      return Container(
        height: 110,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: const Color(0xFF0E1014),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF222630)),
        ),
        child: const Text(
          '该文件无 GPS 轨迹点，无法预览地图',
          style: TextStyle(fontSize: 12, color: Color(0xFF8E94A0)),
        ),
      );
    }

    double minLat = pts.first.lat;
    double maxLat = pts.first.lat;
    double minLng = pts.first.lng;
    double maxLng = pts.first.lng;
    for (final p in pts) {
      if (p.lat < minLat) minLat = p.lat;
      if (p.lat > maxLat) maxLat = p.lat;
      if (p.lng < minLng) minLng = p.lng;
      if (p.lng > maxLng) maxLng = p.lng;
    }

    final rawCenterLat = (minLat + maxLat) / 2.0;
    final rawCenterLng = (minLng + maxLng) / 2.0;
    // Lock map viewport center to raw track center projected into the basemap's CRS.
    final mapCenter = _projectForLayer(rawCenterLat, rawCenterLng);

    final convertedPts = widget.coordMode == CoordMode.none
        ? pts
        : pts.map((p) {
            final c = CoordinateConverter.convert(
              p.lat,
              p.lng,
              widget.coordMode,
            );
            return (lat: c[0], lng: c[1]);
          }).toList();

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: widget.height,
        decoration: BoxDecoration(
          color: const Color(0xFF0E1014),
          border: Border.all(color: const Color(0xFF222630)),
          borderRadius: BorderRadius.circular(16),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final w = constraints.maxWidth;
            final h = constraints.maxHeight;
            final baseZ = _computeFitZoom(minLat, maxLat, minLng, maxLng, w, h);
            final z = (baseZ + _zoomDelta).clamp(6, 18);

            // AMap scale=2 natively returns 512px retina tiles at z; Satellite fetches z+1 in 128dp slots.
            final int tileZ = _layer.use2xTileZoom ? (z + 1).clamp(6, 17) : z;
            final double tileDp = 256.0 / (1 << (tileZ - z));

            final centerX = TrackMapPreview.lngToWorldX(mapCenter.lng, z);
            final centerY = TrackMapPreview.latToWorldY(mapCenter.lat, z);
            final maxTile = (1 << tileZ) - 1;

            final minTx = ((centerX - w / 2) / tileDp).floor().clamp(0, maxTile);
            final maxTx = ((centerX + w / 2) / tileDp).floor().clamp(0, maxTile);
            final minTy = ((centerY - h / 2) / tileDp).floor().clamp(0, maxTile);
            final maxTy = ((centerY + h / 2) / tileDp).floor().clamp(0, maxTile);

            final tiles = <Widget>[];
            for (int tx = minTx; tx <= maxTx; tx++) {
              for (int ty = minTy; ty <= maxTy; ty++) {
                final left = tx * tileDp - centerX + w / 2;
                final top = ty * tileDp - centerY + h / 2;
                final url = _layer.tileUrl(tileZ, tx, ty);
                tiles.add(
                  Positioned(
                    left: left,
                    top: top,
                    width: tileDp + 0.5,
                    height: tileDp + 0.5,
                    child: Image.network(
                      url,
                      fit: BoxFit.fill,
                      filterQuality: FilterQuality.medium,
                      gaplessPlayback: true,
                      headers: const {'User-Agent': 'StravaFitPush/1.0'},
                      errorBuilder: (_, _, _) => Container(
                        color: const Color(0xFF13161C),
                      ),
                    ),
                  ),
                );
              }
            }

            List<Offset> toOffsets(List<({double lat, double lng})> list) {
              return list.map((p) {
                final proj = _projectForLayer(p.lat, p.lng);
                return Offset(
                  TrackMapPreview.lngToWorldX(proj.lng, z) - centerX + w / 2,
                  TrackMapPreview.latToWorldY(proj.lat, z) - centerY + h / 2,
                );
              }).toList();
            }

            final rawOffsets = toOffsets(pts);
            final activeOffsets = widget.coordMode == CoordMode.none
                ? rawOffsets
                : toOffsets(convertedPts);

            final Widget tileStack = SizedBox(
              width: w,
              height: h,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: tiles,
              ),
            );

            return Stack(
              children: [
                // Interactive pan & pinch-zoom viewport
                InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 5.0,
                  boundaryMargin: const EdgeInsets.all(60),
                  child: SizedBox(
                    width: w,
                    height: h,
                    child: Stack(
                      clipBehavior: Clip.hardEdge,
                      children: [
                        _layer == MapLayerStyle.dark
                            ? ColorFiltered(
                                colorFilter: _kDarkMapFilter,
                                child: tileStack,
                              )
                            : tileStack,
                        CustomPaint(
                          size: Size(w, h),
                          painter: _TrackOverlayPainter(
                            rawPoints: rawOffsets,
                            activePoints: activeOffsets,
                            showGhostRaw: widget.coordMode != CoordMode.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Top-left layer switcher
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: MapLayerStyle.values.map((style) {
                        final selected = style == _layer;
                        return GestureDetector(
                          onTap: () => setState(() => _layer = style),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: selected
                                  ? const Color(0xFFFC4C02)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              style.label,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: selected
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: selected
                                    ? Colors.white
                                    : const Color(0xFFD1D5DB),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),

                // Top-right CRS calibration badge
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Text(
                      _layer.isGcj02 ? '高德校准 · Z$z' : 'WGS-84 · Z$z',
                      style: const TextStyle(
                        fontSize: 10,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF4ADE80),
                      ),
                    ),
                  ),
                ),

                // Bottom-left legend
                Positioned(
                  bottom: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 10,
                          height: 3,
                          decoration: BoxDecoration(
                            color: const Color(0xFFFC4C02),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          widget.coordMode == CoordMode.none
                              ? '原轨迹 (双指可放大)'
                              : '纠偏后 (${widget.coordMode.shortLabel})',
                          style: const TextStyle(
                            fontSize: 10,
                            color: Colors.white,
                          ),
                        ),
                        if (widget.coordMode != CoordMode.none) ...[
                          const SizedBox(width: 8),
                          Container(
                            width: 10,
                            height: 2,
                            color: Colors.white54,
                          ),
                          const SizedBox(width: 4),
                          const Text(
                            '原轨迹',
                            style: TextStyle(
                              fontSize: 10,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                // Bottom-right +/- zoom buttons
                Positioned(
                  bottom: 8,
                  right: 8,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.14),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _ZoomBtn(
                          icon: Icons.remove_rounded,
                          onTap: () => setState(
                            () => _zoomDelta = (_zoomDelta - 1).clamp(-4, 4),
                          ),
                        ),
                        Container(
                          width: 1,
                          height: 16,
                          color: Colors.white.withValues(alpha: 0.15),
                        ),
                        _ZoomBtn(
                          icon: Icons.add_rounded,
                          onTap: () => setState(
                            () => _zoomDelta = (_zoomDelta + 1).clamp(-4, 4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ZoomBtn extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _ZoomBtn({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        child: Icon(icon, size: 15, color: Colors.white),
      ),
    );
  }
}

class _TrackOverlayPainter extends CustomPainter {
  final List<Offset> rawPoints;
  final List<Offset> activePoints;
  final bool showGhostRaw;

  _TrackOverlayPainter({
    required this.rawPoints,
    required this.activePoints,
    required this.showGhostRaw,
  });

  Path _buildPath(List<Offset> pts) {
    final path = Path();
    if (pts.isEmpty) return path;
    path.moveTo(pts.first.dx, pts.first.dy);
    for (int i = 1; i < pts.length; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (showGhostRaw && rawPoints.length >= 2) {
      final ghostPath = _buildPath(rawPoints);
      final ghostPaint = Paint()
        ..color = Colors.white.withValues(alpha: 0.45)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(ghostPath, ghostPaint);
    }

    if (activePoints.length >= 2) {
      final path = _buildPath(activePoints);
      final casingPaint = Paint()
        ..color = Colors.black.withValues(alpha: 0.7)
        ..strokeWidth = 5.2
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(path, casingPaint);

      final trackPaint = Paint()
        ..color = const Color(0xFFFC4C02)
        ..strokeWidth = 3.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(path, trackPaint);
    }

    if (activePoints.isNotEmpty) {
      final start = activePoints.first;
      canvas.drawCircle(start, 5.5, Paint()..color = Colors.black);
      canvas.drawCircle(start, 4.0, Paint()..color = const Color(0xFF4ADE80));

      final end = activePoints.last;
      canvas.drawCircle(end, 4.5, Paint()..color = Colors.black);
      canvas.drawCircle(end, 3.0, Paint()..color = Colors.white);
    }
  }

  @override
  bool shouldRepaint(covariant _TrackOverlayPainter oldDelegate) {
    return oldDelegate.activePoints != activePoints ||
        oldDelegate.rawPoints != rawPoints ||
        oldDelegate.showGhostRaw != showGhostRaw;
  }
}
