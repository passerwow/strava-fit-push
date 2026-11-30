import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:strava_auto/app_prefs.dart';
import 'package:strava_auto/backup_manager.dart';
import 'package:strava_auto/scan_dedup_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BackupManager & AppPrefs', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await AppPrefs().init();
      await ScanDedupManager().init();
    });

    test('exports non-sensitive JSON with defaultMapLayer and restores merge/overwrite', () async {
      final prefs = AppPrefs();
      final mgr = ScanDedupManager();
      await mgr.addFolder('/storage/emulated/0/Download/1');
      await mgr.setAutoScanOnLaunch(false);
      await mgr.markUploaded(
        hash: 'hash_up_1',
        fileName: 'ride_1.fit',
        fileSize: 100,
      );
      await mgr.markIgnored(
        hash: 'hash_blk_1',
        fileName: 'skip_1.fit',
        fileSize: 50,
      );
      await prefs.setCoordMode(CoordMode.gcjToWgs);
      await prefs.setDefaultMapLayer(MapLayerStyle.satellite);
      await prefs.setThemeMode(ThemeMode.light);

      final exported = BackupManager.exportJson();
      expect(exported.contains('client_id'), isFalse);
      expect(exported.contains('client_secret'), isFalse);
      expect(exported.contains('access_token'), isFalse);
      expect(exported.contains('refresh_token'), isFalse);

      final preview = BackupManager.parseBackupJson(exported);
      expect(preview.folders, ['/storage/emulated/0/Download/1']);
      expect(preview.autoScanOnLaunch, isFalse);
      expect(preview.uploadedRecords.single.hash, 'hash_up_1');
      expect(preview.ignoredRecords.single.hash, 'hash_blk_1');
      expect(preview.coordMode, CoordMode.gcjToWgs);
      expect(preview.defaultMapLayer, MapLayerStyle.satellite);
      expect(preview.themeMode, ThemeMode.light);

      // Reset local state to different values, then test merge restore
      SharedPreferences.setMockInitialValues({});
      await prefs.init();
      await mgr.init();
      await mgr.addFolder('/storage/emulated/0/Documents');
      await mgr.markUploaded(
        hash: 'hash_local_only',
        fileName: 'local.fit',
        fileSize: 20,
      );

      final mergeSummary = await BackupManager.applyRestore(
        preview,
        merge: true,
      );
      expect(mergeSummary.foldersCount, 2);
      expect(mergeSummary.uploadedCount, 2);
      expect(mergeSummary.ignoredCount, 1);
      expect(prefs.coordMode, CoordMode.gcjToWgs);
      expect(prefs.defaultMapLayer, MapLayerStyle.satellite);
      expect(prefs.themeMode, ThemeMode.light);

      // Test overwrite restore replaces local-only entries
      final overwriteSummary = await BackupManager.applyRestore(
        preview,
        merge: false,
      );
      expect(overwriteSummary.foldersCount, 1);
      expect(overwriteSummary.uploadedCount, 1);
      expect(overwriteSummary.ignoredCount, 1);
      expect(mgr.folders, ['/storage/emulated/0/Download/1']);
      expect(mgr.isUploadedHash('hash_local_only'), isFalse);
      expect(mgr.isUploadedHash('hash_up_1'), isTrue);
    });

    test('rejects invalid JSON and unsupported schemaVersion', () {
      expect(
        () => BackupManager.parseBackupJson('not json'),
        throwsFormatException,
      );
      expect(
        () => BackupManager.parseBackupJson(
          '{"schemaVersion": 999, "scanDedup": {}}',
        ),
        throwsFormatException,
      );
    });
  });
}
