import 'dart:convert';

import 'package:flutter/material.dart';

import 'app_prefs.dart';
import 'scan_dedup_manager.dart';
import 'strava_service.dart';

class BackupPreview {
  final int schemaVersion;
  final DateTime? exportedAt;
  final List<String> folders;
  final bool autoScanOnLaunch;
  final List<UploadedFingerprint> uploadedRecords;
  final List<UploadedFingerprint> ignoredRecords;
  final CoordMode coordMode;
  final MapLayerStyle defaultMapLayer;
  final ThemeMode themeMode;
  final StravaUploadMode uploadMode;

  const BackupPreview({
    required this.schemaVersion,
    required this.exportedAt,
    required this.folders,
    required this.autoScanOnLaunch,
    required this.uploadedRecords,
    required this.ignoredRecords,
    required this.coordMode,
    required this.defaultMapLayer,
    required this.themeMode,
    required this.uploadMode,
  });
}

class BackupRestoreSummary {
  final int foldersCount;
  final int uploadedCount;
  final int ignoredCount;

  const BackupRestoreSummary({
    required this.foldersCount,
    required this.uploadedCount,
    required this.ignoredCount,
  });
}

class BackupManager {
  static const int currentSchemaVersion = 1;
  static const String appSignature = 'strava_fit_push';

  static String buildBackupFileName([DateTime? now]) {
    final dt = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'strava_push_backup_'
        '${dt.year}${two(dt.month)}${two(dt.day)}_'
        '${two(dt.hour)}${two(dt.minute)}${two(dt.second)}.json';
  }

  static Map<String, dynamic> exportData({StravaService? stravaService}) {
    final prefs = AppPrefs();
    final scanMgr = ScanDedupManager();
    return {
      'app': appSignature,
      'schemaVersion': currentSchemaVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'settings': {
        'coordMode': prefs.coordMode.name,
        'defaultMapLayer': prefs.defaultMapLayer.name,
        'themeMode': prefs.themeMode.name,
        if (stravaService != null) 'uploadMode': stravaService.uploadMode.name,
      },
      'scanDedup': {
        'autoScanOnLaunch': scanMgr.autoScanOnLaunch,
        'folders': scanMgr.folders,
        'uploadedRecords':
            scanMgr.uploadedRecords.map((r) => r.toJson()).toList(),
        'ignoredRecords':
            scanMgr.ignoredRecords.map((r) => r.toJson()).toList(),
      },
    };
  }

  static String exportJson({StravaService? stravaService}) {
    return const JsonEncoder.withIndent('  ')
        .convert(exportData(stravaService: stravaService));
  }

  static BackupPreview parseBackupJson(String rawJson) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      throw const FormatException('备份文件不是有效的 JSON 格式');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('备份文件结构无效');
    }

    final schemaVersion = (decoded['schemaVersion'] as num?)?.toInt();
    if (schemaVersion == null ||
        schemaVersion < 1 ||
        schemaVersion > currentSchemaVersion) {
      throw const FormatException('不支持的备份文件版本');
    }

    final hasScanDedup = decoded['scanDedup'] is Map;
    final hasSettings = decoded['settings'] is Map;
    if (!hasScanDedup &&
        !hasSettings &&
        decoded['app']?.toString() != appSignature) {
      throw const FormatException('不是 Strava 传轨导出的备份文件');
    }

    final prefs = AppPrefs();
    final settingsRaw = decoded['settings'];
    final settings = settingsRaw is Map
        ? Map<String, dynamic>.from(settingsRaw)
        : const <String, dynamic>{};

    final scanRaw = decoded['scanDedup'];
    final scanDedup = scanRaw is Map
        ? Map<String, dynamic>.from(scanRaw)
        : const <String, dynamic>{};

    final coordMode = CoordMode.values.firstWhere(
      (m) => m.name == settings['coordMode']?.toString(),
      orElse: () => prefs.coordMode,
    );

    final defaultMapLayer = MapLayerStyle.values.firstWhere(
      (l) => l.name == settings['defaultMapLayer']?.toString(),
      orElse: () => prefs.defaultMapLayer,
    );

    final themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == settings['themeMode']?.toString(),
      orElse: () => prefs.themeMode,
    );

    final uploadMode = StravaUploadMode.values.firstWhere(
      (m) => m.name == settings['uploadMode']?.toString(),
      orElse: () => StravaUploadMode.webView,
    );

    final folders = <String>[];
    final rawFolders = scanDedup['folders'];
    if (rawFolders is List) {
      for (final f in rawFolders) {
        final s = f?.toString().trim() ?? '';
        if (s.isNotEmpty) folders.add(s);
      }
    }

    List<UploadedFingerprint> parseRecords(dynamic raw) {
      final out = <UploadedFingerprint>[];
      if (raw is! List) return out;
      for (final item in raw) {
        if (item is Map) {
          final rec = UploadedFingerprint.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (rec.hash.isNotEmpty) out.add(rec);
        }
      }
      return out;
    }

    final exportedAtRaw = decoded['exportedAt']?.toString();
    final exportedAt =
        exportedAtRaw != null ? DateTime.tryParse(exportedAtRaw) : null;

    return BackupPreview(
      schemaVersion: schemaVersion,
      exportedAt: exportedAt,
      folders: folders,
      autoScanOnLaunch: (scanDedup['autoScanOnLaunch'] as bool?) ??
          ScanDedupManager().autoScanOnLaunch,
      uploadedRecords: parseRecords(scanDedup['uploadedRecords']),
      ignoredRecords: parseRecords(scanDedup['ignoredRecords']),
      coordMode: coordMode,
      defaultMapLayer: defaultMapLayer,
      themeMode: themeMode,
      uploadMode: uploadMode,
    );
  }

  static Future<BackupRestoreSummary> applyRestore(
    BackupPreview preview, {
    required bool merge,
    StravaService? stravaService,
  }) async {
    final scanMgr = ScanDedupManager();
    await scanMgr.importBackup(
      folders: preview.folders,
      autoScanOnLaunch: preview.autoScanOnLaunch,
      uploadedRecords: preview.uploadedRecords,
      ignoredRecords: preview.ignoredRecords,
      merge: merge,
    );

    final prefs = AppPrefs();
    await prefs.setCoordMode(preview.coordMode);
    await prefs.setDefaultMapLayer(preview.defaultMapLayer);
    await prefs.setThemeMode(preview.themeMode);

    if (stravaService != null) {
      try {
        await stravaService.setUploadMode(preview.uploadMode);
      } catch (_) {}
    }

    return BackupRestoreSummary(
      foldersCount: scanMgr.folders.length,
      uploadedCount: scanMgr.uploadedRecords.length,
      ignoredCount: scanMgr.ignoredRecords.length,
    );
  }
}
