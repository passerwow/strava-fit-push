import 'dart:convert';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

class UploadedFingerprint {
  final String hash;
  final String fileName;
  final int fileSize;
  final int uploadedAtMs;

  const UploadedFingerprint({
    required this.hash,
    required this.fileName,
    required this.fileSize,
    required this.uploadedAtMs,
  });

  Map<String, dynamic> toJson() => {
        'hash': hash,
        'fileName': fileName,
        'fileSize': fileSize,
        'uploadedAtMs': uploadedAtMs,
      };

  factory UploadedFingerprint.fromJson(Map<String, dynamic> json) {
    return UploadedFingerprint(
      hash: json['hash']?.toString() ?? '',
      fileName: json['fileName']?.toString() ?? '',
      fileSize: (json['fileSize'] as num?)?.toInt() ?? 0,
      uploadedAtMs: (json['uploadedAtMs'] as num?)?.toInt() ?? 0,
    );
  }
}

class ScanResult {
  final List<XFile> newFiles;
  final Map<String, String> newHashes;
  final int duplicateCount;
  final int ignoredCount;
  final int totalScanned;
  final Map<String, int> folderNewCounts;

  const ScanResult({
    required this.newFiles,
    required this.newHashes,
    required this.duplicateCount,
    this.ignoredCount = 0,
    required this.totalScanned,
    required this.folderNewCounts,
  });
}

class ScanDedupManager extends ChangeNotifier {
  static final ScanDedupManager _instance = ScanDedupManager._internal();
  factory ScanDedupManager() => _instance;
  ScanDedupManager._internal();

  static const String _foldersKey = 'scan_folders_v1';
  static const String _autoScanKey = 'auto_scan_on_launch_v1';
  static const String _uploadedKey = 'uploaded_fingerprints_v1';
  static const String _ignoredKey = 'ignored_fingerprints_v1';
  static const int _maxHistory = 2000;
  static const Set<String> _supportedExts = {'fit', 'gpx', 'tcx'};

  List<String> _folders = [];
  bool _autoScanOnLaunch = true;
  List<UploadedFingerprint> _uploadedRecords = [];
  final Set<String> _uploadedHashes = {};
  List<UploadedFingerprint> _ignoredRecords = [];
  final Set<String> _ignoredHashes = {};
  ScanResult? _lastScanResult;
  DateTime? _lastScanTime;

  List<String> get folders => List.unmodifiable(_folders);
  bool get autoScanOnLaunch => _autoScanOnLaunch;
  List<UploadedFingerprint> get uploadedRecords =>
      List.unmodifiable(_uploadedRecords);
  List<UploadedFingerprint> get ignoredRecords =>
      List.unmodifiable(_ignoredRecords);
  ScanResult? get lastScanResult => _lastScanResult;
  DateTime? get lastScanTime => _lastScanTime;

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final storedFolders = prefs.getStringList(_foldersKey) ?? [];
    _folders = storedFolders.map(normalizePath).where((e) => e.isNotEmpty).toSet().toList();
    _autoScanOnLaunch = prefs.getBool(_autoScanKey) ?? true;

    _loadFingerprintList(
      prefs.getString(_uploadedKey),
      _uploadedRecords,
      _uploadedHashes,
    );
    _loadFingerprintList(
      prefs.getString(_ignoredKey),
      _ignoredRecords,
      _ignoredHashes,
    );
    notifyListeners();
  }

  void _loadFingerprintList(
    String? rawJson,
    List<UploadedFingerprint> targetRecords,
    Set<String> targetHashes,
  ) {
    targetRecords.clear();
    targetHashes.clear();
    if (rawJson == null || rawJson.isEmpty) return;
    try {
      final list = jsonDecode(rawJson) as List<dynamic>;
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final record = UploadedFingerprint.fromJson(item);
          if (record.hash.isNotEmpty && targetHashes.add(record.hash)) {
            targetRecords.add(record);
          }
        }
      }
    } catch (_) {
      // Ignore corrupted history cache
    }
  }

  static String normalizePath(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    while (trimmed.length > 1 &&
        (trimmed.endsWith('/') || trimmed.endsWith('\\'))) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    if (trimmed == '/sdcard') {
      return '/storage/emulated/0';
    }
    if (trimmed.startsWith('/sdcard/')) {
      return '/storage/emulated/0/${trimmed.substring('/sdcard/'.length)}';
    }
    return trimmed;
  }

  /// Resolves an Android SAF tree URI (`content://.../tree/primary%3ADownload%2F1`)
  /// or `file://` URI into a standard filesystem path when possible.
  static String? resolveAndroidTreeUri(Uri uri) {
    if (uri.scheme == 'file') {
      return normalizePath(uri.toFilePath());
    }
    if (uri.scheme != 'content') return null;

    final segments = uri.pathSegments;
    final treeIdx = segments.indexOf('tree');
    if (treeIdx == -1 || treeIdx + 1 >= segments.length) {
      return null;
    }

    final decodedTreeId = Uri.decodeComponent(segments[treeIdx + 1]);
    final colonIdx = decodedTreeId.indexOf(':');
    if (colonIdx == -1) {
      if (decodedTreeId == 'primary') {
        return '/storage/emulated/0';
      }
      if (RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(decodedTreeId)) {
        return '/storage/$decodedTreeId';
      }
      return null;
    }

    final volume = decodedTreeId.substring(0, colonIdx);
    final rel = decodedTreeId
        .substring(colonIdx + 1)
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'^/+|/+$'), '');

    if (volume == 'primary') {
      return rel.isEmpty
          ? '/storage/emulated/0'
          : '/storage/emulated/0/$rel';
    }
    if (RegExp(r'^[A-Za-z0-9_-]+$').hasMatch(volume)) {
      return rel.isEmpty ? '/storage/$volume' : '/storage/$volume/$rel';
    }
    return null;
  }

  Future<bool> addFolder(String rawPath) async {
    final path = normalizePath(rawPath);
    if (path.isEmpty || _folders.contains(path)) return false;
    _folders = [..._folders, path];
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_foldersKey, _folders);
    return true;
  }

  Future<void> removeFolder(String path) async {
    final norm = normalizePath(path);
    if (!_folders.contains(norm)) return;
    _folders = _folders.where((f) => f != norm).toList();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_foldersKey, _folders);
  }

  Future<void> setAutoScanOnLaunch(bool value) async {
    if (_autoScanOnLaunch == value) return;
    _autoScanOnLaunch = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoScanKey, value);
  }

  Future<String?> computeFileHash(XFile file) async {
    try {
      final bytes = await file.readAsBytes();
      return sha256.convert(bytes).toString();
    } catch (_) {
      return null;
    }
  }

  bool isUploadedHash(String hash) => _uploadedHashes.contains(hash);

  bool isIgnoredHash(String hash) => _ignoredHashes.contains(hash);

  Future<void> markUploaded({
    required String hash,
    required String fileName,
    required int fileSize,
  }) async {
    if (hash.isEmpty || !_uploadedHashes.add(hash)) return;

    _uploadedRecords.insert(
      0,
      UploadedFingerprint(
        hash: hash,
        fileName: fileName,
        fileSize: fileSize,
        uploadedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    if (_uploadedRecords.length > _maxHistory) {
      final removed = _uploadedRecords.sublist(_maxHistory);
      _uploadedRecords = _uploadedRecords.sublist(0, _maxHistory);
      for (final r in removed) {
        _uploadedHashes.remove(r.hash);
      }
    }
    notifyListeners();
    await _saveFingerprintList(_uploadedKey, _uploadedRecords);
  }

  Future<void> markIgnored({
    required String hash,
    required String fileName,
    required int fileSize,
  }) async {
    if (hash.isEmpty || !_ignoredHashes.add(hash)) return;

    _ignoredRecords.insert(
      0,
      UploadedFingerprint(
        hash: hash,
        fileName: fileName,
        fileSize: fileSize,
        uploadedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
    if (_ignoredRecords.length > _maxHistory) {
      final removed = _ignoredRecords.sublist(_maxHistory);
      _ignoredRecords = _ignoredRecords.sublist(0, _maxHistory);
      for (final r in removed) {
        _ignoredHashes.remove(r.hash);
      }
    }
    notifyListeners();
    await _saveFingerprintList(_ignoredKey, _ignoredRecords);
  }

  Future<void> unignoreHash(String hash) async {
    if (!_ignoredHashes.remove(hash)) return;
    _ignoredRecords = _ignoredRecords.where((r) => r.hash != hash).toList();
    notifyListeners();
    await _saveFingerprintList(_ignoredKey, _ignoredRecords);
  }

  Future<void> clearUploadedHistory() async {
    _uploadedRecords = [];
    _uploadedHashes.clear();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_uploadedKey);
  }

  Future<void> clearIgnoredHistory() async {
    _ignoredRecords = [];
    _ignoredHashes.clear();
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_ignoredKey);
  }

  Future<void> importBackup({
    required List<String> folders,
    required bool autoScanOnLaunch,
    required List<UploadedFingerprint> uploadedRecords,
    required List<UploadedFingerprint> ignoredRecords,
    required bool merge,
  }) async {
    final incomingFolders =
        folders.map(normalizePath).where((e) => e.isNotEmpty).toSet().toList();
    if (merge) {
      final merged = List<String>.from(_folders);
      for (final f in incomingFolders) {
        if (!merged.contains(f)) merged.add(f);
      }
      _folders = merged;
    } else {
      _folders = incomingFolders;
    }

    _autoScanOnLaunch = autoScanOnLaunch;
    _mergeOrReplaceFingerprints(
      targetRecords: _uploadedRecords,
      targetHashes: _uploadedHashes,
      incoming: uploadedRecords,
      merge: merge,
    );
    _mergeOrReplaceFingerprints(
      targetRecords: _ignoredRecords,
      targetHashes: _ignoredHashes,
      incoming: ignoredRecords,
      merge: merge,
    );

    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_foldersKey, _folders);
    await prefs.setBool(_autoScanKey, _autoScanOnLaunch);
    await _saveFingerprintList(_uploadedKey, _uploadedRecords);
    await _saveFingerprintList(_ignoredKey, _ignoredRecords);
  }

  void _mergeOrReplaceFingerprints({
    required List<UploadedFingerprint> targetRecords,
    required Set<String> targetHashes,
    required List<UploadedFingerprint> incoming,
    required bool merge,
  }) {
    if (!merge) {
      targetRecords.clear();
      targetHashes.clear();
    }
    for (final r in incoming) {
      if (r.hash.isEmpty || !targetHashes.add(r.hash)) continue;
      targetRecords.add(r);
    }
    if (targetRecords.length > _maxHistory) {
      final trimmed = targetRecords.sublist(0, _maxHistory);
      final removed = targetRecords.sublist(_maxHistory);
      targetRecords
        ..clear()
        ..addAll(trimmed);
      for (final r in removed) {
        targetHashes.remove(r.hash);
      }
    }
  }

  Future<void> _saveFingerprintList(
    String key,
    List<UploadedFingerprint> records,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = jsonEncode(records.map((e) => e.toJson()).toList());
    await prefs.setString(key, encoded);
  }

  Future<bool> hasStoragePermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      if (await Permission.manageExternalStorage.isGranted) return true;
      if (await Permission.storage.isGranted) return true;
    } catch (_) {}
    return false;
  }

  Future<bool> requestStoragePermission() async {
    if (kIsWeb || !Platform.isAndroid) return true;
    try {
      final manageStatus = await Permission.manageExternalStorage.request();
      if (manageStatus.isGranted) return true;
      final storageStatus = await Permission.storage.request();
      if (storageStatus.isGranted) return true;
    } catch (_) {}
    return hasStoragePermission();
  }

  Future<ScanResult> scanConfiguredFolders({int maxDepth = 2}) async {
    final result = await scanDirectories(_folders, maxDepth: maxDepth);
    _lastScanResult = result;
    _lastScanTime = DateTime.now();
    notifyListeners();
    return result;
  }

  Future<ScanResult> scanDirectories(
    List<String> dirs, {
    int maxDepth = 2,
  }) async {
    final candidates = <({File file, String folder, DateTime modified})>[];
    final seenFilePaths = <String>{};

    for (final rawDir in dirs) {
      final folder = normalizePath(rawDir);
      if (folder.isEmpty) continue;
      final root = Directory(folder);
      if (!root.existsSync()) continue;
      await _collectTrackFiles(
        dir: root,
        rootFolder: folder,
        depth: 0,
        maxDepth: maxDepth,
        out: candidates,
        seenFilePaths: seenFilePaths,
      );
    }

    candidates.sort((a, b) => b.modified.compareTo(a.modified));

    final newFiles = <XFile>[];
    final newHashes = <String, String>{};
    final folderNewCounts = <String, int>{};
    final seenHashes = <String>{};
    int duplicateCount = 0;
    int ignoredCount = 0;

    for (final item in candidates) {
      try {
        final bytes = await item.file.readAsBytes();
        final hash = sha256.convert(bytes).toString();
        if (isIgnoredHash(hash)) {
          ignoredCount++;
          continue;
        }
        if (isUploadedHash(hash) || !seenHashes.add(hash)) {
          duplicateCount++;
          continue;
        }
        newFiles.add(XFile(item.file.path));
        newHashes[item.file.path] = hash;
        folderNewCounts[item.folder] = (folderNewCounts[item.folder] ?? 0) + 1;
      } catch (_) {
        // Skip unreadable file
      }
    }

    return ScanResult(
      newFiles: newFiles,
      newHashes: newHashes,
      duplicateCount: duplicateCount,
      ignoredCount: ignoredCount,
      totalScanned: candidates.length,
      folderNewCounts: folderNewCounts,
    );
  }

  Future<void> _collectTrackFiles({
    required Directory dir,
    required String rootFolder,
    required int depth,
    required int maxDepth,
    required List<({File file, String folder, DateTime modified})> out,
    required Set<String> seenFilePaths,
  }) async {
    try {
      final entities = await dir.list(followLinks: false).toList();
      for (final entity in entities) {
        final base = p.basename(entity.path);
        if (base.startsWith('.')) continue;

        if (entity is File) {
          final ext = p.extension(entity.path).replaceFirst('.', '').toLowerCase();
          if (!_supportedExts.contains(ext)) continue;
          if (!seenFilePaths.add(entity.path)) continue;
          DateTime modified;
          try {
            modified = entity.lastModifiedSync();
          } catch (_) {
            modified = DateTime.fromMillisecondsSinceEpoch(0);
          }
          out.add((file: entity, folder: rootFolder, modified: modified));
        } else if (entity is Directory && depth < maxDepth) {
          await _collectTrackFiles(
            dir: entity,
            rootFolder: rootFolder,
            depth: depth + 1,
            maxDepth: maxDepth,
            out: out,
            seenFilePaths: seenFilePaths,
          );
        }
      }
    } catch (_) {
      // Ignore permission-restricted subdirectories
    }
  }
}
