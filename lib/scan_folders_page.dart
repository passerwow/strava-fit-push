import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import 'app_prefs.dart';
import 'scan_dedup_manager.dart';

typedef ReviewFilesCallback = void Function(
  List<XFile> files, {
  Map<String, String>? precomputedHashes,
  int initialIndex,
});

class FoundScanSelection {
  final List<XFile> files;
  final int initialIndex;

  const FoundScanSelection({
    required this.files,
    required this.initialIndex,
  });
}

String _formatFolderHint(String filePath) {
  var dir = p.dirname(filePath).replaceAll('\\', '/');
  if (dir == '.' || dir.isEmpty) return '根目录';
  const primaryPrefix = '/storage/emulated/0/';
  if (dir.startsWith(primaryPrefix)) {
    dir = dir.substring(primaryPrefix.length);
  } else if (dir == '/storage/emulated/0') {
    dir = '内部存储';
  }
  return dir;
}

Future<FoundScanSelection?> showFoundScanFilesDialog({
  required BuildContext context,
  required ScanResult result,
  required int folderCount,
}) {
  const accent = Color(0xFFFC4C02);
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final itemBg = isDark ? const Color(0xFF14161B) : const Color(0xFFF5F6F8);
  final borderColor =
      isDark ? const Color(0xFF252932) : const Color(0xFFE5E7EB);
  final mutedColor =
      isDark ? const Color(0xFF8E94A0) : const Color(0xFF6B7280);
  final remaining = List<XFile>.from(result.newFiles);
  var blockedHere = 0;

  return showDialog<FoundScanSelection>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final totalIgnored = result.ignoredCount + blockedHere;
        final ignoreNote = totalIgnored > 0 ? '，已屏蔽 $totalIgnored 个' : '';
        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.radar_rounded, color: accent, size: 22),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '发现 ${remaining.length} 个新轨迹文件',
                  style: const TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '已扫描 $folderCount 个盘位（共 ${result.totalScanned} 个文件，已去重 ${result.duplicateCount} 个$ignoreNote）· 点击审查或直接屏蔽',
                  style: const TextStyle(fontSize: 12.5, height: 1.45),
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: remaining.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (_, idx) {
                      final f = remaining[idx];
                      final ext = f.name.contains('.')
                          ? f.name.split('.').last.toUpperCase()
                          : 'FIT';
                      final folderHint = _formatFolderHint(f.path);
                      return Material(
                        color: itemBg,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: () => Navigator.pop(
                            ctx,
                            FoundScanSelection(
                              files: List.of(remaining),
                              initialIndex: idx,
                            ),
                          ),
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: borderColor),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: accent.withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '#${idx + 1}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontFamily: 'monospace',
                                      fontWeight: FontWeight.w700,
                                      color: accent,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        f.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          Flexible(
                                            child: Text(
                                              folderHint,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontFamily: 'monospace',
                                                color: mutedColor,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: borderColor,
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              ext,
                                              style: TextStyle(
                                                fontSize: 9.5,
                                                fontFamily: 'monospace',
                                                fontWeight: FontWeight.w700,
                                                color: mutedColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () async {
                                    final mgr = ScanDedupManager();
                                    final hash =
                                        result.newHashes[f.path] ??
                                        await mgr.computeFileHash(f);
                                    if (hash == null || hash.isEmpty) return;
                                    var fileSize = 0;
                                    try {
                                      fileSize = await f.length();
                                    } catch (_) {}
                                    await mgr.markIgnored(
                                      hash: hash,
                                      fileName: f.name,
                                      fileSize: fileSize,
                                    );
                                    if (context.mounted) {
                                      context.showToast('已永久屏蔽：${f.name}');
                                    }
                                    if (!ctx.mounted) return;
                                    if (remaining.length <= 1) {
                                      Navigator.pop(ctx, null);
                                    } else {
                                      setDialogState(() {
                                        remaining.removeAt(idx);
                                        blockedHere++;
                                      });
                                    }
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.redAccent.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: Colors.redAccent.withValues(
                                          alpha: 0.35,
                                        ),
                                      ),
                                    ),
                                    child: const Text(
                                      '屏蔽',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.redAccent,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Text(
                                  '审查',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: accent,
                                  ),
                                ),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 16,
                                  color: accent,
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('暂不上传'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(
                ctx,
                FoundScanSelection(
                  files: List.of(remaining),
                  initialIndex: 0,
                ),
              ),
              child: const Text('逐个审查并上传'),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> runManualFolderScan({
  required BuildContext context,
  required ReviewFilesCallback? onReviewFiles,
}) async {
  final mgr = ScanDedupManager();
  if (mgr.folders.isEmpty) {
    if (context.mounted) {
      context.showToast('请先添加至少一个扫描盘位');
    }
    return;
  }

  if (!await mgr.hasStoragePermission()) {
    final granted = await mgr.requestStoragePermission();
    if (!granted) {
      if (context.mounted) {
        context.showToast(
          '需要「所有文件访问权限」才能扫描指定盘位',
          backgroundColor: Colors.orange,
        );
      }
      return;
    }
  }

  final result = await mgr.scanConfiguredFolders();
  if (!context.mounted) return;
  if (result.newFiles.isEmpty) {
    final ignoreText =
        result.ignoredCount > 0 ? '，已屏蔽 ${result.ignoredCount} 个' : '';
    context.showToast(
      result.totalScanned == 0
          ? '扫描完成：指定盘位内未找到 FIT / GPX / TCX 文件'
          : '扫描完成：无新轨迹（已跳过 ${result.duplicateCount} 个重复$ignoreText）',
      duration: const Duration(seconds: 3),
    );
    return;
  }

  final selection = await showFoundScanFilesDialog(
    context: context,
    result: result,
    folderCount: mgr.folders.length,
  );
  if (selection != null && context.mounted) {
    onReviewFiles?.call(
      selection.files,
      precomputedHashes: result.newHashes,
      initialIndex: selection.initialIndex,
    );
  }
}

class ScanFoldersPage extends StatefulWidget {
  final ReviewFilesCallback? onReviewFiles;

  const ScanFoldersPage({super.key, this.onReviewFiles});

  @override
  State<ScanFoldersPage> createState() => _ScanFoldersPageState();
}

class _ScanFoldersPageState extends State<ScanFoldersPage> {
  static const Color _accent = Color(0xFFFC4C02);
  bool _hasPermission = true;
  bool _isScanning = false;

  @override
  void initState() {
    super.initState();
    _refreshPermission();
  }

  Future<void> _refreshPermission() async {
    final ok = await ScanDedupManager().hasStoragePermission();
    if (mounted) {
      setState(() => _hasPermission = ok);
    }
  }

  Future<void> _requestPermission() async {
    final granted = await ScanDedupManager().requestStoragePermission();
    if (!mounted) return;
    setState(() => _hasPermission = granted);
    context.showToast(
      granted ? '已获取文件访问权限' : '请在系统设置中授予“所有文件访问权限”',
      backgroundColor: granted ? const Color(0xFF16A34A) : Colors.orange,
    );
  }

  Future<void> _pickFolderWithSystem() async {
    try {
      final uri = await FilePicker.pickDirectory(
        dialogTitle: '选择要自动扫描的轨迹文件夹',
      );
      if (uri == null || !mounted) return;
      final resolved = ScanDedupManager.resolveAndroidTreeUri(uri);
      if (resolved == null) {
        context.showToast(
          '系统限制读取该目录 URI，请改用「手动 / 快捷添加」输入路径',
          backgroundColor: Colors.orange,
          duration: const Duration(seconds: 3),
        );
        return;
      }
      final added = await ScanDedupManager().addFolder(resolved);
      if (!mounted) return;
      context.showToast(
        added ? '已添加盘位：$resolved' : '该盘位已在列表中',
        backgroundColor: added ? const Color(0xFF16A34A) : null,
      );
    } catch (e) {
      if (mounted) {
        context.showToast(
          '无法读取该目录，请尝试「手动 / 快捷添加」',
          backgroundColor: Colors.orange,
        );
      }
    }
  }

  Future<void> _showManualAddDialog() async {
    final controller = TextEditingController(
      text: '/storage/emulated/0/Download',
    );
    const presets = <({String label, String path})>[
      (label: 'Download/1', path: '/storage/emulated/0/Download/1'),
      (label: 'Download', path: '/storage/emulated/0/Download'),
      (label: 'Documents', path: '/storage/emulated/0/Documents'),
      (label: '码表 / 行者导出', path: '/storage/emulated/0/XingZhe'),
    ];

    final chosenPath = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('添加扫描盘位', style: TextStyle(fontSize: 16)),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: controller,
                style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  labelText: '目录路径',
                  hintText: '/storage/emulated/0/Download/1',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                '常用目录快捷填入：',
                style: TextStyle(fontSize: 12, color: Color(0xFF8E94A0)),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: presets.map((preset) {
                  return ActionChip(
                    label: Text(
                      preset.label,
                      style: const TextStyle(fontSize: 11),
                    ),
                    onPressed: () {
                      controller.text = preset.path;
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogCtx, controller.text.trim()),
            child: const Text('添加'),
          ),
        ],
      ),
    );

    if (chosenPath == null || chosenPath.isEmpty || !mounted) return;
    final normalized = ScanDedupManager.normalizePath(chosenPath);
    if (!kIsWeb && !Directory(normalized).existsSync()) {
      context.showToast(
        '提示：当前路径暂未找到或无权限访问，已为你加入监听列表',
        backgroundColor: Colors.orange,
        duration: const Duration(seconds: 3),
      );
    }
    final added = await ScanDedupManager().addFolder(normalized);
    if (!mounted) return;
    context.showToast(
      added ? '已添加盘位：$normalized' : '该盘位已在列表中',
      backgroundColor: added ? const Color(0xFF16A34A) : null,
    );
  }

  Future<void> _confirmClearIgnoredHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空屏蔽列表'),
        content: const Text('清空后，之前屏蔽的轨迹文件在下次扫描时会重新显示在待上传列表。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              '确认清空',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ScanDedupManager().clearIgnoredHistory();
      if (mounted) {
        context.showToast('屏蔽列表已清空');
      }
    }
  }

  Future<void> _confirmClearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清空查重记录'),
        content: const Text('清空后，以前上传过的文件在下次扫描时会被重新识别为待上传文件。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              '确认清空',
              style: TextStyle(color: Colors.redAccent),
            ),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ScanDedupManager().clearUploadedHistory();
      if (mounted) {
        context.showToast('查重记录已清空');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF14161B) : Colors.white;
    final boxBg = isDark ? const Color(0xFF0E1014) : const Color(0xFFF3F4F6);
    final borderColor =
        isDark ? const Color(0xFF222630) : const Color(0xFFE5E7EB);
    final mutedColor =
        isDark ? const Color(0xFF8E94A0) : const Color(0xFF6B7280);

    return Scaffold(
      appBar: AppBar(
        title: const Text('扫描盘位与查重'),
        centerTitle: false,
        actions: [
          AnimatedBuilder(
            animation: ScanDedupManager(),
            builder: (context, _) {
              if (ScanDedupManager().folders.isEmpty) {
                return const SizedBox.shrink();
              }
              return TextButton.icon(
                onPressed: _isScanning
                    ? null
                    : () async {
                        setState(() => _isScanning = true);
                        try {
                          await runManualFolderScan(
                            context: context,
                            onReviewFiles: widget.onReviewFiles,
                          );
                        } finally {
                          if (mounted) {
                            setState(() => _isScanning = false);
                          }
                        }
                      },
                icon: _isScanning
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: _accent,
                        ),
                      )
                    : const Icon(Icons.radar_rounded, size: 17, color: _accent),
                label: Text(
                  _isScanning ? '扫描中' : '立即扫描',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: _accent,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: AnimatedBuilder(
        animation: ScanDedupManager(),
        builder: (context, _) {
          final mgr = ScanDedupManager();
          final folders = mgr.folders;
          final ignored = mgr.ignoredRecords;
          final records = mgr.uploadedRecords;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              // 1. Storage Permission Banner (Android)
              if (!kIsWeb && Platform.isAndroid)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _hasPermission
                        ? const Color(0xFF16241B)
                        : Colors.orange.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _hasPermission
                          ? const Color(0xFF1E3A28)
                          : Colors.orange.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        _hasPermission
                            ? Icons.verified_user_rounded
                            : Icons.folder_off_outlined,
                        size: 20,
                        color: _hasPermission
                            ? const Color(0xFF4ADE80)
                            : Colors.orange,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _hasPermission ? '文件访问权限已就绪' : '需要「所有文件访问权限」',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: _hasPermission
                                    ? const Color(0xFF4ADE80)
                                    : Colors.orange,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _hasPermission
                                  ? '启动软件可自动遍历指定盘位内的 FIT / GPX / TCX'
                                  : '安卓系统限制下，需授权后才能自动扫描本地文件夹',
                              style: TextStyle(
                                fontSize: 11,
                                color: mutedColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!_hasPermission)
                        TextButton(
                          onPressed: _requestPermission,
                          child: const Text(
                            '去授权',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Colors.orange,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

              // 2. Startup Auto-Scan Toggle
              Container(
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderColor),
                ),
                child: SwitchListTile(
                  activeThumbColor: _accent,
                  secondary: const Icon(
                    Icons.radar_rounded,
                    color: _accent,
                  ),
                  title: const Text(
                    '开启软件时自动扫描',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    '发现未上传的新轨迹后弹窗询问是否审查上传',
                    style: TextStyle(fontSize: 12, color: mutedColor),
                  ),
                  value: mgr.autoScanOnLaunch,
                  onChanged: (v) => mgr.setAutoScanOnLaunch(v),
                ),
              ),

              const SizedBox(height: 14),

              // 3. Multi-Folder List Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardColor,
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
                          '监听盘位（多目录）',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${folders.length} 个',
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            color: mutedColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (folders.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          vertical: 18,
                          horizontal: 12,
                        ),
                        decoration: BoxDecoration(
                          color: boxBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Text(
                          '尚未添加任何盘位，点击下方按钮添加需要自动扫描的目录（如 Download/1、码表导出文件夹）',
                          style: TextStyle(
                            fontSize: 12,
                            color: mutedColor,
                            height: 1.45,
                          ),
                        ),
                      )
                    else
                      ...folders.map((folder) {
                        final exists = kIsWeb || Directory(folder).existsSync();
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: boxBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: borderColor),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.folder_rounded,
                                size: 20,
                                color: exists ? _accent : Colors.orange,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.basename(folder).isEmpty
                                          ? folder
                                          : p.basename(folder),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      folder,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontFamily: 'monospace',
                                        color: exists
                                            ? mutedColor
                                            : Colors.orange,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '删除盘位',
                                onPressed: () => mgr.removeFolder(folder),
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  size: 20,
                                  color: Colors.redAccent,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _pickFolderWithSystem,
                            icon: const Icon(Icons.folder_open_rounded, size: 17),
                            label: const Text(
                              '系统选目录',
                              style: TextStyle(fontSize: 12),
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              side: BorderSide(color: borderColor),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _showManualAddDialog,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text(
                              '手动 / 快捷添加',
                              style: TextStyle(fontSize: 12),
                            ),
                            style: ElevatedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // 4. Permanently Blocked Tracks Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardColor,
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
                          '已屏蔽轨迹（永久忽略）',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${ignored.length} 条',
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                            color: ignored.isEmpty
                                ? mutedColor
                                : Colors.redAccent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '屏蔽后的文件在下次自动扫描或手动扫描时将永久忽略，可随时恢复。',
                      style: TextStyle(
                        fontSize: 12,
                        color: mutedColor,
                        height: 1.45,
                      ),
                    ),
                    if (ignored.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ...ignored.map((rec) {
                        final dt = DateTime.fromMillisecondsSinceEpoch(
                          rec.uploadedAtMs,
                        );
                        final timeLabel =
                            '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                        return Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            border: Border(top: BorderSide(color: borderColor)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      rec.fileName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      timeLabel,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontFamily: 'monospace',
                                        color: mutedColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              TextButton(
                                onPressed: () async {
                                  await mgr.unignoreHash(rec.hash);
                                  if (context.mounted) {
                                    context.showToast('已取消屏蔽：${rec.fileName}');
                                  }
                                },
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  minimumSize: const Size(0, 28),
                                ),
                                child: const Text(
                                  '恢复',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF4ADE80),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _confirmClearIgnoredHistory,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: BorderSide(
                              color: Colors.redAccent.withValues(alpha: 0.4),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            '清空屏蔽列表',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // 5. Dedup Fingerprint Database Card
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cardColor,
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
                          '上传查重库 (SHA-256)',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${records.length} 条指纹',
                          style: const TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4ADE80),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '基于文件内容 SHA-256 指纹自动查重：即使文件重命名、复制到不同目录，或 Strava 返回 409 重复活动，都会自动去重跳过。',
                      style: TextStyle(
                        fontSize: 12,
                        color: mutedColor,
                        height: 1.45,
                      ),
                    ),
                    if (records.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ...records.take(8).map((rec) {
                        final dt = DateTime.fromMillisecondsSinceEpoch(
                          rec.uploadedAtMs,
                        );
                        final timeLabel =
                            '${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
                        return Container(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          decoration: BoxDecoration(
                            border: Border(top: BorderSide(color: borderColor)),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  rec.fileName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                timeLabel,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                  color: mutedColor,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton(
                          onPressed: _confirmClearHistory,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.redAccent,
                            side: BorderSide(
                              color: Colors.redAccent.withValues(alpha: 0.4),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          child: const Text(
                            '清空查重记录',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
