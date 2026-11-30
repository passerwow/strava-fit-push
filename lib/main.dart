import 'dart:async';
import 'dart:ui' as ui;

import 'package:app_links/app_links.dart';
import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_prefs.dart';
import 'coord_fixer.dart';
import 'scan_dedup_manager.dart';
import 'scan_folders_page.dart';
import 'settings_page.dart';
import 'strava_service.dart';
import 'strava_webview.dart';
import 'upload_review_sheet.dart';

const Color _kDarkSurface = Color(0xFF14161B);

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppPrefs().init();
  await ScanDedupManager().init();
  await StravaService().init();
  runApp(const UpstraApp());
}

class UpstraApp extends StatelessWidget {
  const UpstraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: AppPrefs(),
      builder: (context, _) {
        return MaterialApp(
          title: 'Strava 传轨',
          debugShowCheckedModeBanner: false,
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: kStravaOrange,
              brightness: Brightness.light,
            ),
            scaffoldBackgroundColor: const Color(0xFFF5F6F8),
            appBarTheme: const AppBarTheme(
              systemOverlayStyle: SystemUiOverlayStyle.dark,
              backgroundColor: Colors.transparent,
              elevation: 0,
              titleTextStyle: TextStyle(
                color: Color(0xFF111827),
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
              iconTheme: IconThemeData(color: Color(0xFF111827)),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: kStravaOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 15,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(
              seedColor: kStravaOrange,
              brightness: Brightness.dark,
              surface: _kDarkSurface,
            ),
            scaffoldBackgroundColor: kDarkBg,
            dialogTheme: DialogThemeData(
              backgroundColor: _kDarkSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: const BorderSide(color: kDarkBorder),
              ),
            ),
            appBarTheme: const AppBarTheme(
              systemOverlayStyle: SystemUiOverlayStyle.light,
              backgroundColor: Colors.transparent,
              elevation: 0,
              titleTextStyle: TextStyle(
                color: Color(0xFFF5F6F8),
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
              iconTheme: IconThemeData(color: Color(0xFFF5F6F8)),
            ),
            elevatedButtonTheme: ElevatedButtonThemeData(
              style: ElevatedButton.styleFrom(
                backgroundColor: kStravaOrange,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 15,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          themeMode: AppPrefs().themeMode,
          home: const DashboardPage(),
          builder: (context, child) {
            return StravaWebViewShell(child: child ?? const SizedBox.shrink());
          },
          onGenerateRoute: (settings) {
            final routeName = settings.name?.toLowerCase() ?? '';
            if (routeName.contains('code=') ||
                routeName.startsWith('stravaauto://')) {
              return MaterialPageRoute(
                builder: (_) => const _AuthCallbackPage(),
              );
            }
            return MaterialPageRoute(builder: (_) => const DashboardPage());
          },
        );
      },
    );
  }
}

class _AuthCallbackPage extends StatelessWidget {
  const _AuthCallbackPage();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(child: CircularProgressIndicator(color: kStravaOrange)),
    );
  }
}

class _UploadRecord {
  final String fileName;
  final String subtitle;
  final bool success;
  final String? detail;

  const _UploadRecord({
    required this.fileName,
    required this.subtitle,
    required this.success,
    this.detail,
  });
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  static const List<String> _extensions = ['fit', 'tcx', 'gpx'];

  final StravaService _stravaService = StravaService();
  final StravaWebViewBridge _webViewBridge = StravaWebViewBridge();
  final AppLinks _appLinks = AppLinks();

  StreamSubscription<Uri>? _linkSub;
  StreamSubscription<List<SharedMediaFile>>? _intentSub;

  bool _isUploading = false;
  bool _hasRunStartupScan = false;
  final List<_UploadRecord> _recentUploads = [];

  @override
  void initState() {
    super.initState();
    _initDeepLinks();
    if (!kIsWeb) _initSharingIntent();
    WidgetsBinding.instance.addPostFrameCallback((_) => _runStartupAutoScan());
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    _intentSub?.cancel();
    super.dispose();
  }

  String _extOf(String fileName) => fileName.split('.').last.toLowerCase();

  void _initDeepLinks() {
    _linkSub = _appLinks.uriLinkStream.listen((uri) {
      if (uri.scheme == 'stravaauto') {
        _handleAuthCallback(uri);
      } else if (uri.scheme == 'file') {
        try {
          final filePath = uri.toFilePath();
          if (_extensions.contains(_extOf(filePath))) {
            Future.delayed(const Duration(milliseconds: 350), () {
              if (mounted) _showUploadSheet([XFile(filePath)]);
            });
          }
        } catch (_) {}
      }
    });
  }

  void _initSharingIntent() {
    _intentSub = ReceiveSharingIntent.instance.getMediaStream().listen((files) {
      if (files.isNotEmpty) _handleSharedFiles(files);
    });
    ReceiveSharingIntent.instance.getInitialMedia().then((files) {
      if (files.isNotEmpty) _handleSharedFiles(files);
    });
  }

  void _handleSharedFiles(List<SharedMediaFile> files) {
    final valid = files
        .where((f) => _extensions.contains(_extOf(f.path)))
        .map((f) => XFile(f.path))
        .toList();
    if (valid.isNotEmpty) {
      _showUploadSheet(valid);
    } else if (mounted) {
      context.showToast(
        '没有找到有效的运动轨迹文件（FIT/GPX/TCX）',
        backgroundColor: Colors.redAccent,
      );
    }
  }

  Future<void> _handleAuthCallback(Uri uri) async {
    try {
      final ok = await _stravaService.handleAuthCallback(uri);
      if (!mounted) return;
      context.showToast(
        ok ? 'Strava 连接成功' : '授权失败',
        backgroundColor: ok ? const Color(0xFF16A34A) : Colors.redAccent,
      );
    } catch (e) {
      if (mounted) {
        context.showToast('连接出错：$e', backgroundColor: Colors.redAccent);
      }
    }
  }

  Future<void> _connectToStrava() async {
    if (_stravaService.uploadMode == StravaUploadMode.webView) {
      final shown = StravaWebViewShell.showWebView(context);
      if (!shown && mounted) {
        context.showToast('请先打开 WebView 登录 Strava');
      }
      return;
    }

    if (!_stravaService.hasCredentials) {
      if (mounted) {
        context.showToast('请先在设置中配置 Strava API 凭证');
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SettingsPage(onReviewFiles: _showUploadSheet),
          ),
        );
      }
      return;
    }

    final url = _stravaService.getAuthorizationUrl();
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _pickAndUploadFiles() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: _extensions,
      );
      if (!mounted || picked.isEmpty) return;

      final valid = picked
          .where((f) => _extensions.contains(_extOf(f.name)))
          .map((f) => f.xFile)
          .toList();
      if (valid.isEmpty) {
        context.showToast(
          '没有找到有效的 FIT / GPX / TCX 文件',
          backgroundColor: Colors.redAccent,
        );
        return;
      }
      _showUploadSheet(valid);
    } catch (e) {
      if (mounted) context.showToast('选择文件失败：$e');
    }
  }

  Future<void> _runStartupAutoScan() async {
    if (_hasRunStartupScan) return;
    _hasRunStartupScan = true;
    final mgr = ScanDedupManager();
    if (!mgr.autoScanOnLaunch || mgr.folders.isEmpty) return;

    await Future.delayed(const Duration(milliseconds: 900));
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    if (!await mgr.hasStoragePermission()) return;

    final result = await mgr.scanConfiguredFolders();
    if (!mounted || result.newFiles.isEmpty) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? false)) return;

    final selection = await showFoundScanFilesDialog(
      context: context,
      result: result,
      folderCount: mgr.folders.length,
    );
    if (selection != null && mounted) {
      _showUploadSheet(
        selection.files,
        precomputedHashes: result.newHashes,
        initialIndex: selection.initialIndex,
      );
    }
  }

  void _showUploadSheet(
    List<XFile> files, {
    Map<String, String>? precomputedHashes,
    int initialIndex = 0,
  }) {
    if (!_stravaService.isReadyForUpload) {
      context.showToast(
        _stravaService.uploadMode == StravaUploadMode.webView
            ? '请先点击右上角登录 Strava WebView'
            : '请先连接 Strava 账号',
      );
      _connectToStrava();
      return;
    }

    Navigator.of(context).popUntil((route) => route.isFirst);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => TelemetryUploadSheet(
        files: files,
        initialCoordMode: AppPrefs().coordMode,
        precomputedHashes: precomputedHashes,
        initialIndex: initialIndex,
        onUpload: _uploadFiles,
      ),
    );
  }

  Future<void> _uploadFiles(List<UploadReviewItem> items) async {
    final targets = items.where((item) => item.included).toList();
    if (targets.isEmpty) return;

    setState(() => _isUploading = true);
    try {
      for (final item in targets) {
        await _uploadSingleFile(item);
      }
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  String _summarizeUploadError(Object e) {
    final raw = e.toString().replaceFirst('Exception: ', '').trim();
    final lower = raw.toLowerCase();
    if (lower.contains('429') ||
        lower.contains('rate limit') ||
        lower.contains('too many')) {
      return 'Strava 429 限流（短时传太多，请稍后/明日08:00再试或切API）';
    }
    if (lower.contains('duplicate') ||
        lower.contains('409') ||
        lower.contains('already exists')) {
      return '重复活动（Strava 已存在相同记录）';
    }
    if (lower.contains('csrf') ||
        lower.contains('401') ||
        lower.contains('403') ||
        lower.contains('log in')) {
      return '登录已过期，请点右上角刷新 WebView';
    }
    final singleLine = raw.replaceAll(RegExp(r'\s+'), ' ');
    return singleLine.length > 60
        ? '${singleLine.substring(0, 60)}...'
        : singleLine;
  }

  Future<void> _uploadSingleFile(UploadReviewItem item) async {
    final uploadFile = item.file;
    final sportType = item.sportType;
    final coordMode = item.coordMode;
    final fileName = uploadFile.name;
    final ext = _extOf(fileName);
    final hash = item.fingerprint ??
        await ScanDedupManager().computeFileHash(uploadFile);
    final fileSize = item.summary?.fileSizeBytes ?? 0;

    try {
      final processed = await CoordFixer.processFile(
        uploadFile,
        ext,
        mode: coordMode,
      );
      final resultMsg = await _stravaService.uploadStravaFile(
        processed,
        sportType,
      );
      if (hash != null) {
        await ScanDedupManager().markUploaded(
          hash: hash,
          fileName: fileName,
          fileSize: fileSize,
        );
      }
      if (mounted) {
        setState(() {
          _recentUploads.insert(
            0,
            _UploadRecord(
              fileName: fileName,
              subtitle: '${coordMode.shortLabel} · $sportType',
              success: true,
              detail: resultMsg,
            ),
          );
        });
        context.showToast(
          '$fileName 上传成功',
          backgroundColor: const Color(0xFF16A34A),
          behavior: SnackBarBehavior.floating,
        );
      }
    } catch (e) {
      final lower = e.toString().toLowerCase();
      if (hash != null &&
          (lower.contains('duplicate') ||
              lower.contains('409') ||
              lower.contains('already exists'))) {
        await ScanDedupManager().markUploaded(
          hash: hash,
          fileName: fileName,
          fileSize: fileSize,
        );
      }
      final errSummary = _summarizeUploadError(e);
      if (mounted) {
        setState(() {
          _recentUploads.insert(
            0,
            _UploadRecord(
              fileName: fileName,
              subtitle: errSummary,
              success: false,
              detail: e.toString(),
            ),
          );
        });
        context.showToast(
          '$fileName：$errSummary',
          backgroundColor: Colors.redAccent,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = isDark ? _kDarkSurface : Colors.white;
    final borderColor = isDark ? kDarkBorder : const Color(0xFFE5E7EB);
    final mutedColor = isDark ? kDarkMuted : const Color(0xFF6B7280);

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
          children: [
            // 1. Telemetry Top Header
            AnimatedBuilder(
              animation: Listenable.merge([_stravaService, _webViewBridge]),
              builder: (context, _) {
                final isConnected = _stravaService.isReadyForUpload;
                final isWebView =
                    _stravaService.uploadMode == StravaUploadMode.webView;
                return Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'FIT PUSH',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1.6,
                              color: kStravaOrange,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Strava 传轨',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.5,
                              color: isDark
                                  ? const Color(0xFFF5F6F8)
                                  : const Color(0xFF111827),
                            ),
                          ),
                        ],
                      ),
                    ),
                    GestureDetector(
                      onTap: _connectToStrava,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: isConnected
                              ? const Color(0xFF16241B)
                              : kStravaOrange.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: isConnected
                                ? const Color(0xFF1E3A28)
                                : kStravaOrange.withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isConnected
                                    ? const Color(0xFF4ADE80)
                                    : kStravaOrange,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isConnected
                                  ? (isWebView ? 'WebView 已连' : 'API 已连')
                                  : '登录 Strava',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isConnected
                                    ? const Color(0xFF4ADE80)
                                    : kStravaOrange,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                SettingsPage(onReviewFiles: _showUploadSheet),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: surfaceColor,
                          border: Border.all(color: borderColor),
                        ),
                        child: Icon(
                          Icons.settings_outlined,
                          size: 19,
                          color: isDark ? Colors.white70 : Colors.black87,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 22),

            // 2. Big Dashed Upload Zone
            GestureDetector(
              onTap: _isUploading ? null : _pickAndUploadFiles,
              child: CustomPaint(
                painter: _DashedBorderPainter(
                  color: kStravaOrange.withValues(alpha: 0.85),
                  strokeWidth: 1.6,
                  gap: 6,
                  radius: 22,
                ),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 34,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(22),
                    gradient: isDark
                        ? const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0xFF16181D), Color(0xFF111317)],
                          )
                        : const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.white, Color(0xFFFAFAFC)],
                          ),
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 60,
                        height: 60,
                        decoration: BoxDecoration(
                          color: kStravaOrange.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: _isUploading
                            ? const Padding(
                                padding: EdgeInsets.all(16),
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: kStravaOrange,
                                ),
                              )
                            : const Icon(
                                Icons.upload_file_rounded,
                                size: 30,
                                color: kStravaOrange,
                              ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _isUploading ? '正在处理并上传...' : '选择 .FIT 文件上传',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '支持多选 · 兼容 FIT / GPX / TCX',
                        style: TextStyle(fontSize: 13, color: mutedColor),
                      ),
                      const SizedBox(height: 18),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF1F2229)
                              : const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '也可直接从微信 / 文件管理器「分享到本 App」',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark
                                ? const Color(0xFFC4C9D4)
                                : const Color(0xFF4B5563),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 16),

            // 3. Inline 3-Way Coordinate Correction Card
            AnimatedBuilder(
              animation: AppPrefs(),
              builder: (context, _) {
                final mode = AppPrefs().coordMode;
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            '坐标系纠偏',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            mode == CoordMode.none ? 'WGS-84 原样' : '防偏移已开',
                            style: const TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              color: kStravaOrange,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      CoordModeSegmented(
                        selected: mode,
                        onChanged: (m) => AppPrefs().setCoordMode(m),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        mode.description,
                        style: TextStyle(fontSize: 12, color: mutedColor),
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(height: 16),

            // 4. Recent Uploads Card
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        '最近上传',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${_recentUploads.length} 条',
                        style: TextStyle(
                          fontSize: 12,
                          fontFamily: 'monospace',
                          color: mutedColor,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_recentUploads.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        '暂无本次会话上传记录',
                        style: TextStyle(fontSize: 12, color: mutedColor),
                      ),
                    )
                  else
                    ..._recentUploads.take(6).map(
                          (item) => InkWell(
                            onTap: item.detail == null
                                ? null
                                : () {
                                    showDialog<void>(
                                      context: context,
                                      builder: (ctx) => AlertDialog(
                                        title: Text(
                                          item.fileName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 15),
                                        ),
                                        content: SingleChildScrollView(
                                          child: SelectableText(
                                            item.detail!,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontFamily: 'monospace',
                                            ),
                                          ),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(ctx),
                                            child: const Text('关闭'),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                border: Border(
                                  top: BorderSide(color: borderColor),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.fileName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          item.subtitle,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontFamily: 'monospace',
                                            color: item.success
                                                ? mutedColor
                                                : Colors.redAccent,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: item.success
                                          ? const Color(0xFF16241B)
                                          : Colors.redAccent.withValues(
                                              alpha: 0.16,
                                            ),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      item.success ? '成功' : '失败',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: item.success
                                            ? const Color(0xFF4ADE80)
                                            : Colors.redAccent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double strokeWidth;
  final double gap;
  final double radius;

  _DashedBorderPainter({
    required this.color,
    this.strokeWidth = 1.5,
    this.gap = 6.0,
    this.radius = 22.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;

    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, size.width, size.height),
          Radius.circular(radius),
        ),
      );

    final dest = Path();
    const dashLen = 10.0;
    for (final ui.PathMetric metric in path.computeMetrics()) {
      var distance = 0.0;
      var draw = true;
      while (distance < metric.length) {
        final step = draw ? dashLen : gap;
        if (draw) {
          dest.addPath(
            metric.extractPath(distance, distance + step),
            Offset.zero,
          );
        }
        distance += step;
        draw = !draw;
      }
    }
    canvas.drawPath(dest, paint);
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.gap != gap ||
        oldDelegate.radius != radius;
  }
}
