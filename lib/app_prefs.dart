import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum CoordMode {
  none,
  gcjToWgs,
  wgsToGcj;

  String get shortLabel {
    switch (this) {
      case CoordMode.none:
        return '原样不偏';
      case CoordMode.gcjToWgs:
        return 'GCJ→WGS';
      case CoordMode.wgsToGcj:
        return 'WGS→GCJ';
    }
  }

  String get description {
    switch (this) {
      case CoordMode.none:
        return '保持原始坐标（适合码表/手表标准 WGS-84 文件）';
      case CoordMode.gcjToWgs:
        return '火星坐标转国际标准（适合国内 App 导出的偏移轨迹）';
      case CoordMode.wgsToGcj:
        return '国际标准转火星坐标（反向纠偏，轨迹偏西北时选用）';
    }
  }
}

enum MapLayerStyle {
  dark('暗黑', '高德 2× 暗色底图（WGS 自动校准）', isGcj02: true, use2xTileZoom: false),
  street('街道', '高德 2× 浅色街道图（WGS 自动校准）', isGcj02: true, use2xTileZoom: false),
  satellite('卫星', 'Esri 2× 高清卫星实景（纯 WGS-84）', isGcj02: false, use2xTileZoom: true);

  final String label;
  final String description;
  final bool isGcj02;
  final bool use2xTileZoom;

  const MapLayerStyle(
    this.label,
    this.description, {
    required this.isGcj02,
    required this.use2xTileZoom,
  });

  String tileUrl(int z, int x, int y) {
    if (isGcj02) {
      final host = ((x + y) & 3) + 1;
      return 'https://webrd0$host.is.autonavi.com/appmaptile?lang=zh_cn&size=1&scale=2&style=8&x=$x&y=$y&z=$z';
    }
    return 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/$z/$y/$x';
  }
}

class AppPrefs extends ChangeNotifier {
  static final AppPrefs _instance = AppPrefs._internal();
  factory AppPrefs() => _instance;
  AppPrefs._internal();

  static const String _coordKey = 'coord_mode_v2';
  static const String _mapLayerKey = 'default_map_layer_v1';
  static const String _themeKey = 'theme_mode';

  CoordMode _coordMode = CoordMode.none;
  MapLayerStyle _defaultMapLayer = MapLayerStyle.dark;
  ThemeMode _themeMode = ThemeMode.dark;

  CoordMode get coordMode => _coordMode;
  MapLayerStyle get defaultMapLayer => _defaultMapLayer;
  ThemeMode get themeMode => _themeMode;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();

    final savedCoord = prefs.getString(_coordKey);
    _coordMode = savedCoord == null
        ? CoordMode.none
        : CoordMode.values.firstWhere(
            (m) => m.name == savedCoord,
            orElse: () => CoordMode.none,
          );

    final savedLayer = prefs.getString(_mapLayerKey);
    _defaultMapLayer = savedLayer == null
        ? MapLayerStyle.dark
        : MapLayerStyle.values.firstWhere(
            (l) => l.name == savedLayer,
            orElse: () => MapLayerStyle.dark,
          );

    final themeIdx = prefs.getInt(_themeKey);
    if (themeIdx != null && themeIdx >= 0 && themeIdx < ThemeMode.values.length) {
      _themeMode = ThemeMode.values[themeIdx];
    } else {
      _themeMode = ThemeMode.dark;
    }

    notifyListeners();
  }

  Future<void> setCoordMode(CoordMode mode) async {
    if (_coordMode == mode) return;
    _coordMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_coordKey, mode.name);
  }

  Future<void> setDefaultMapLayer(MapLayerStyle layer) async {
    if (_defaultMapLayer == layer) return;
    _defaultMapLayer = layer;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_mapLayerKey, layer.name);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_themeKey, mode.index);
  }
}

extension ToastContextExtension on BuildContext {
  void showToast(
    String message, {
    Color? backgroundColor,
    Duration duration = const Duration(milliseconds: 1500),
    SnackBarBehavior behavior = SnackBarBehavior.fixed,
  }) {
    ScaffoldMessenger.of(this).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: backgroundColor,
        duration: duration,
        behavior: behavior,
      ),
    );
  }
}
