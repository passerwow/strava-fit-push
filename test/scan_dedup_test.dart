import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:strava_auto/app_prefs.dart';
import 'package:strava_auto/scan_dedup_manager.dart';
import 'package:strava_auto/upload_review_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ScanDedupManager', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await ScanDedupManager().init();
    });

    test('resolves Android SAF tree URIs and normalizes /sdcard aliases', () {
      expect(
        ScanDedupManager.resolveAndroidTreeUri(
          Uri.parse(
            'content://com.android.externalstorage.documents/tree/primary%3ADownload%2F1',
          ),
        ),
        '/storage/emulated/0/Download/1',
      );

      expect(
        ScanDedupManager.resolveAndroidTreeUri(
          Uri.parse(
            'content://com.android.externalstorage.documents/tree/1A2B-3C4D%3AGarmin%2FActivities',
          ),
        ),
        '/storage/1A2B-3C4D/Garmin/Activities',
      );

      expect(
        ScanDedupManager.normalizePath('/sdcard/Download/1/'),
        '/storage/emulated/0/Download/1',
      );
    });

    test('supports adding and removing multiple folders without duplicates', () async {
      final mgr = ScanDedupManager();
      expect(await mgr.addFolder('/sdcard/Download/1/'), isTrue);
      expect(await mgr.addFolder('/storage/emulated/0/Download/1'), isFalse);
      expect(await mgr.addFolder('/storage/emulated/0/Documents'), isTrue);
      expect(mgr.folders, [
        '/storage/emulated/0/Download/1',
        '/storage/emulated/0/Documents',
      ]);

      await mgr.removeFolder('/sdcard/Download/1');
      expect(mgr.folders, ['/storage/emulated/0/Documents']);
    });

    test('deduplicates renamed copies and already-uploaded SHA-256 hashes', () async {
      final tmpDir = await Directory.systemTemp.createTemp('strava_scan_test_');
      addTearDown(() async {
        if (tmpDir.existsSync()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final f1 = File(p.join(tmpDir.path, 'ride_a.fit'))
        ..writeAsBytesSync([1, 2, 3, 4, 5]);
      // Exact same bytes under a different name
      File(p.join(tmpDir.path, 'ride_a_copy.fit'))
        ..writeAsBytesSync([1, 2, 3, 4, 5]);
      final f2 = File(p.join(tmpDir.path, 'ride_b.gpx'))
        ..writeAsStringSync('<gpx></gpx>');
      File(p.join(tmpDir.path, 'ignore.txt')).writeAsStringSync('not a track');

      final mgr = ScanDedupManager();
      final firstScan = await mgr.scanDirectories([tmpDir.path]);
      expect(firstScan.totalScanned, 3);
      expect(firstScan.duplicateCount, 1);
      expect(firstScan.newFiles.length, 2);

      final hash1 = firstScan.newHashes[f1.path] ??
          firstScan.newHashes.entries
              .firstWhere((e) => e.value.isNotEmpty && e.key != f2.path)
              .value;
      await mgr.markUploaded(hash: hash1, fileName: 'ride_a.fit', fileSize: 5);

      final secondScan = await mgr.scanDirectories([tmpDir.path]);
      expect(secondScan.totalScanned, 3);
      expect(secondScan.duplicateCount, 2);
      expect(secondScan.newFiles.length, 1);
      expect(p.basename(secondScan.newFiles.single.path), 'ride_b.gpx');
    });

    test('permanently ignores blocked files even after rename until unignored', () async {
      final tmpDir = await Directory.systemTemp.createTemp('strava_block_test_');
      addTearDown(() async {
        if (tmpDir.existsSync()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final blockedFile = File(p.join(tmpDir.path, 'commute.fit'))
        ..writeAsBytesSync([9, 8, 7, 6, 5, 4]);
      File(p.join(tmpDir.path, 'weekend.fit'))
        ..writeAsBytesSync([1, 3, 5, 7, 9]);

      final mgr = ScanDedupManager();
      final initial = await mgr.scanDirectories([tmpDir.path]);
      expect(initial.newFiles.length, 2);

      final blockedHash = initial.newHashes[blockedFile.path]!;
      await mgr.markIgnored(
        hash: blockedHash,
        fileName: 'commute.fit',
        fileSize: 6,
      );

      // Rename the blocked file to make sure content fingerprint still blocks it
      blockedFile.renameSync(p.join(tmpDir.path, 'commute_renamed.fit'));

      final afterBlock = await mgr.scanDirectories([tmpDir.path]);
      expect(afterBlock.totalScanned, 2);
      expect(afterBlock.ignoredCount, 1);
      expect(afterBlock.newFiles.length, 1);
      expect(p.basename(afterBlock.newFiles.single.path), 'weekend.fit');

      await mgr.unignoreHash(blockedHash);
      final afterUnblock = await mgr.scanDirectories([tmpDir.path]);
      expect(afterUnblock.ignoredCount, 0);
      expect(afterUnblock.newFiles.length, 2);
    });
  });

  group('UploadReviewItem', () {
    test('stores independent coordMode and sportType per file', () {
      final items = [
        UploadReviewItem(
          file: XFile('/tmp/a.fit'),
          coordMode: CoordMode.none,
          sportType: 'Ride',
        ),
        UploadReviewItem(
          file: XFile('/tmp/b.fit'),
          coordMode: CoordMode.gcjToWgs,
          sportType: 'Run',
        ),
      ];

      items[0].coordMode = CoordMode.wgsToGcj;
      expect(items[0].coordMode, CoordMode.wgsToGcj);
      expect(items[1].coordMode, CoordMode.gcjToWgs);
      expect(items[0].sportType, 'Ride');
      expect(items[1].sportType, 'Run');
    });
  });
}
