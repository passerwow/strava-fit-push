import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import 'app_prefs.dart';
import 'backup_manager.dart';
import 'scan_dedup_manager.dart';
import 'scan_folders_page.dart';
import 'strava_service.dart';
import 'strava_webview.dart';

class SettingsPage extends StatelessWidget {
  final ReviewFilesCallback? onReviewFiles;

  const SettingsPage({super.key, this.onReviewFiles});

  static const Color _accent = Color(0xFFFC4C02);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDark ? const Color(0xFF14161B) : Colors.white;
    final borderColor =
        isDark ? const Color(0xFF222630) : const Color(0xFFE5E7EB);
    final mutedColor =
        isDark ? const Color(0xFF8E94A0) : const Color(0xFF6B7280);
    final prefs = AppPrefs();
    final strava = StravaService();

    return Scaffold(
      appBar: AppBar(title: const Text('设置'), centerTitle: false),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              children: [
                AnimatedBuilder(
                  animation: strava,
                  builder: (context, _) {
                    final isWebView =
                        strava.uploadMode == StravaUploadMode.webView;
                    return Column(
                      children: [
                        _SettingsRow(
                          icon: isWebView
                              ? Icons.language_rounded
                              : Icons.api_rounded,
                          title: 'Strava 同步方式',
                          subtitle: isWebView
                              ? 'WebView 免开发者 Key'
                              : 'Strava Developer API',
                          trailingText: isWebView ? 'WebView' : 'API',
                          trailingHighlight: true,
                          mutedColor: mutedColor,
                          onTap: () => _showUploadModeDialog(context),
                        ),
                        if (!isWebView) ...[
                          Divider(height: 1, color: borderColor),
                          _SettingsRow(
                            icon: Icons.vpn_key_outlined,
                            title: 'Strava API 凭证',
                            subtitle: '填写个人 Client ID 与 Secret',
                            trailingText: strava.hasCredentials ? '已配置' : '未配置',
                            mutedColor: mutedColor,
                            onTap: () => _showApiCredentialsDialog(context),
                          ),
                        ],
                      ],
                    );
                  },
                ),
                Divider(height: 1, color: borderColor),

                AnimatedBuilder(
                  animation: prefs,
                  builder: (context, _) {
                    final mode = prefs.coordMode;
                    final layer = prefs.defaultMapLayer;
                    final theme = prefs.themeMode;
                    final themeLabel = theme == ThemeMode.dark
                        ? '深色'
                        : (theme == ThemeMode.light ? '浅色' : '跟随系统');
                    return Column(
                      children: [
                        _SettingsRow(
                          icon: Icons.gps_fixed_rounded,
                          title: '默认坐标系纠偏',
                          subtitle: '支持原样 / GCJ→WGS / WGS→GCJ',
                          trailingText: mode.shortLabel,
                          trailingHighlight: mode != CoordMode.none,
                          mutedColor: mutedColor,
                          onTap: () => _showCoordModeDialog(context),
                        ),
                        Divider(height: 1, color: borderColor),
                        _SettingsRow(
                          icon: Icons.layers_outlined,
                          title: '默认地图图层',
                          subtitle: '预览轨迹时默认加载的底图',
                          trailingText: layer.label,
                          trailingHighlight: true,
                          mutedColor: mutedColor,
                          onTap: () => _showMapLayerDialog(context),
                        ),
                        Divider(height: 1, color: borderColor),
                        _SettingsRow(
                          icon: Icons.dark_mode_outlined,
                          title: '外观主题',
                          subtitle: '竞技暗黑 / 浅色 / 跟随系统',
                          trailingText: themeLabel,
                          mutedColor: mutedColor,
                          onTap: () => _showThemeDialog(context),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          _AutoScanSettingsCard(
            onReviewFiles: onReviewFiles,
            cardColor: cardColor,
            borderColor: borderColor,
            mutedColor: mutedColor,
          ),

          const SizedBox(height: 14),

          _BackupSettingsCard(
            cardColor: cardColor,
            borderColor: borderColor,
            mutedColor: mutedColor,
          ),

          const SizedBox(height: 16),

          AnimatedBuilder(
            animation: Listenable.merge([strava, StravaWebViewBridge()]),
            builder: (context, _) {
              if (!strava.isReadyForUpload) return const SizedBox.shrink();
              return OutlinedButton.icon(
                onPressed: () async {
                  final confirmed = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('退出确认'),
                      content: const Text('确定要断开当前 Strava 连接吗？'),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('取消'),
                        ),
                        TextButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text(
                            '确认',
                            style: TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      ],
                    ),
                  );
                  if (confirmed == true) {
                    await strava.disconnect();
                    if (context.mounted) Navigator.pop(context);
                  }
                },
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('断开 Strava 连接'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.redAccent,
                  side: BorderSide(
                    color: Colors.redAccent.withValues(alpha: 0.4),
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
              );
            },
          ),

          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              'Strava FIT Push · 仅保留 FIT / GPX / TCX 手动与分享上传、地图预览与双向轨迹纠偏。',
              style: TextStyle(fontSize: 12, color: mutedColor, height: 1.5),
            ),
          ),
        ],
      ),
    );
  }

  void _showUploadModeDialog(BuildContext context) {
    final strava = StravaService();
    final current = strava.uploadMode;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Strava 同步方式'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ModeOptionTile(
              title: 'WebView 网页模式',
              subtitle: '内置网页直接登录 Strava，无需开发者 Key（推荐）',
              selected: current == StravaUploadMode.webView,
              onTap: () async {
                Navigator.pop(ctx);
                await strava.setUploadMode(StravaUploadMode.webView);
              },
            ),
            const SizedBox(height: 8),
            _ModeOptionTile(
              title: 'Strava API 模式',
              subtitle: '使用个人 Strava API Client ID / Secret 上传',
              selected: current == StravaUploadMode.api,
              onTap: () async {
                Navigator.pop(ctx);
                await strava.setUploadMode(StravaUploadMode.api);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showApiCredentialsDialog(BuildContext context) async {
    final strava = StravaService();
    final idCtrl = TextEditingController(text: strava.clientId ?? '');
    final secretCtrl = TextEditingController(text: strava.clientSecret ?? '');

    final changed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Strava API'),
            TextButton.icon(
              onPressed: () async {
                final url = Uri.parse('https://www.strava.com/settings/api');
                if (await canLaunchUrl(url)) {
                  await launchUrl(url, mode: LaunchMode.externalApplication);
                }
              },
              icon: const Icon(Icons.open_in_new, size: 16),
              label: const Text('申请应用', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: idCtrl,
              decoration: const InputDecoration(labelText: 'Client ID'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: secretCtrl,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Client Secret'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () async {
              final changed = await strava.saveCredentials(
                idCtrl.text.trim(),
                secretCtrl.text.trim(),
              );
              if (ctx.mounted) Navigator.pop(ctx, changed);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    idCtrl.dispose();
    secretCtrl.dispose();

    if (changed == true && context.mounted) {
      context.showToast('API 凭证已更新，请在主页重新授权');
    }
  }

  void _showCoordModeDialog(BuildContext context) {
    final current = AppPrefs().coordMode;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('默认坐标系纠偏'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: CoordMode.values.map((m) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ModeOptionTile(
                title: m.shortLabel,
                subtitle: m.description,
                selected: current == m,
                onTap: () {
                  AppPrefs().setCoordMode(m);
                  Navigator.pop(ctx);
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showMapLayerDialog(BuildContext context) {
    final current = AppPrefs().defaultMapLayer;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('默认地图图层'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: MapLayerStyle.values.map((layer) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _ModeOptionTile(
                title: layer.label,
                subtitle: layer.description,
                selected: current == layer,
                onTap: () {
                  AppPrefs().setDefaultMapLayer(layer);
                  Navigator.pop(ctx);
                },
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  void _showThemeDialog(BuildContext context) {
    final current = AppPrefs().themeMode;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('外观主题'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _ModeOptionTile(
              title: '深色模式',
              subtitle: '竞技暗黑码表风格（默认）',
              selected: current == ThemeMode.dark,
              onTap: () {
                AppPrefs().setThemeMode(ThemeMode.dark);
                Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 8),
            _ModeOptionTile(
              title: '浅色模式',
              subtitle: '浅色高对比风格',
              selected: current == ThemeMode.light,
              onTap: () {
                AppPrefs().setThemeMode(ThemeMode.light);
                Navigator.pop(ctx);
              },
            ),
            const SizedBox(height: 8),
            _ModeOptionTile(
              title: '跟随系统',
              subtitle: '自动跟随系统外观',
              selected: current == ThemeMode.system,
              onTap: () {
                AppPrefs().setThemeMode(ThemeMode.system);
                Navigator.pop(ctx);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _AutoScanSettingsCard extends StatefulWidget {
  final ReviewFilesCallback? onReviewFiles;
  final Color cardColor;
  final Color borderColor;
  final Color mutedColor;

  const _AutoScanSettingsCard({
    required this.onReviewFiles,
    required this.cardColor,
    required this.borderColor,
    required this.mutedColor,
  });

  @override
  State<_AutoScanSettingsCard> createState() => _AutoScanSettingsCardState();
}

class _AutoScanSettingsCardState extends State<_AutoScanSettingsCard> {
  bool _isScanning = false;

  Future<void> _handleScanTap() async {
    final mgr = ScanDedupManager();
    if (mgr.folders.isEmpty) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ScanFoldersPage(onReviewFiles: widget.onReviewFiles),
        ),
      );
      return;
    }
    if (_isScanning) return;
    setState(() => _isScanning = true);
    try {
      await runManualFolderScan(
        context: context,
        onReviewFiles: widget.onReviewFiles,
      );
    } finally {
      if (mounted) setState(() => _isScanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ScanDedupManager(),
      builder: (context, _) {
        final mgr = ScanDedupManager();
        final folders = mgr.folders;
        final folderNames = folders
            .map((f) => p.basename(f).isEmpty ? f : p.basename(f))
            .take(3)
            .join(' · ');
        final blockedNote = mgr.ignoredRecords.isNotEmpty
            ? ' · 已屏蔽 ${mgr.ignoredRecords.length} 条'
            : '';
        final folderSummary = folders.isEmpty
            ? '尚未添加盘位，点击添加监听目录'
            : '$folderNames${folders.length > 3 ? ' 等' : ''} · 已去重 ${mgr.uploadedRecords.length} 条$blockedNote';

        return Container(
          decoration: BoxDecoration(
            color: widget.cardColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: widget.borderColor),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 14, 4),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '盘位自动扫描',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: _isScanning ? null : _handleScanTap,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: SettingsPage._accent.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_isScanning)
                              const SizedBox(
                                width: 11,
                                height: 11,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: SettingsPage._accent,
                                ),
                              )
                            else
                              const Icon(
                                Icons.radar_rounded,
                                size: 13,
                                color: SettingsPage._accent,
                              ),
                            const SizedBox(width: 4),
                            Text(
                              folders.isEmpty
                                  ? '去添加'
                                  : (_isScanning ? '扫描中' : '立即扫描'),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: SettingsPage._accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SwitchListTile(
                activeThumbColor: SettingsPage._accent,
                secondary: const Icon(
                  Icons.radar_rounded,
                  color: SettingsPage._accent,
                ),
                title: const Text(
                  '开启软件时自动扫描',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '发现未上传的新轨迹后弹窗询问是否审查上传',
                  style: TextStyle(fontSize: 12, color: widget.mutedColor),
                ),
                value: mgr.autoScanOnLaunch,
                onChanged: (v) => mgr.setAutoScanOnLaunch(v),
              ),
              Divider(height: 1, color: widget.borderColor),
              _SettingsRow(
                icon: Icons.folder_copy_outlined,
                title: '管理扫描盘位与查重',
                subtitle: folderSummary,
                trailingText: '${folders.length} 个盘位',
                trailingHighlight: folders.isNotEmpty,
                mutedColor: widget.mutedColor,
                onTap: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ScanFoldersPage(
                        onReviewFiles: widget.onReviewFiles,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BackupSettingsCard extends StatefulWidget {
  final Color cardColor;
  final Color borderColor;
  final Color mutedColor;

  const _BackupSettingsCard({
    required this.cardColor,
    required this.borderColor,
    required this.mutedColor,
  });

  @override
  State<_BackupSettingsCard> createState() => _BackupSettingsCardState();
}

class _BackupSettingsCardState extends State<_BackupSettingsCard> {
  bool _busy = false;

  Future<void> _exportBackup() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final jsonStr = BackupManager.exportJson(stravaService: StravaService());
      final bytes = Uint8List.fromList(utf8.encode(jsonStr));
      final savedUri = await FilePicker.saveFile(
        fileName: BackupManager.buildBackupFileName(),
        bytes: bytes,
        mimeType: 'application/json',
        dialogTitle: '导出 Strava 传轨备份',
      );
      if (savedUri != null && mounted) {
        context.showToast(
          '备份导出成功',
          backgroundColor: const Color(0xFF16A34A),
        );
      }
    } catch (e) {
      if (mounted) {
        context.showToast('导出失败：$e', backgroundColor: Colors.redAccent);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreFromBackup() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final pf = await FilePicker.pickFile(
        type: FileType.any,
        dialogTitle: '选择要恢复的备份 JSON 文件',
      );
      if (pf == null) return;
      final Uint8List bytes;
      try {
        bytes = await pf.xFile.readAsBytes();
      } catch (_) {
        if (mounted) {
          context.showToast(
            '无法读取所选文件',
            backgroundColor: Colors.redAccent,
          );
        }
        return;
      }

      final BackupPreview preview;
      try {
        preview = BackupManager.parseBackupJson(utf8.decode(bytes));
      } on FormatException catch (e) {
        if (mounted) {
          context.showToast(e.message, backgroundColor: Colors.redAccent);
        }
        return;
      } catch (_) {
        if (mounted) {
          context.showToast(
            '无法解析备份文件，请确认是本应用导出的 JSON',
            backgroundColor: Colors.redAccent,
          );
        }
        return;
      }

      if (!mounted) return;
      final dt = preview.exportedAt?.toLocal();
      final timeLabel = dt != null
          ? '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')} ${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}'
          : '未知时间';

      final merge = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('从备份恢复', style: TextStyle(fontSize: 16)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '备份时间：$timeLabel',
                style: TextStyle(fontSize: 12, color: widget.mutedColor),
              ),
              const SizedBox(height: 10),
              Text(
                '• 监听盘位：${preview.folders.length} 个\n'
                '• 上传查重指纹：${preview.uploadedRecords.length} 条\n'
                '• 永久屏蔽记录：${preview.ignoredRecords.length} 条\n'
                '• 默认纠偏：${preview.coordMode.shortLabel}\n'
                '• 默认地图图层：${preview.defaultMapLayer.label}\n'
                '• 同步方式：${preview.uploadMode == StravaUploadMode.webView ? 'WebView' : 'API'}',
                style: const TextStyle(fontSize: 13, height: 1.55),
              ),
              const SizedBox(height: 10),
              Text(
                '提示：合并恢复会保留当前本机盘位与指纹记录，推荐换机或补充数据时使用。',
                style: TextStyle(fontSize: 11.5, color: widget.mutedColor),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, null),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text(
                '覆盖恢复',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('合并恢复（推荐）'),
            ),
          ],
        ),
      );

      if (merge == null || !mounted) return;
      final summary = await BackupManager.applyRestore(
        preview,
        merge: merge,
        stravaService: StravaService(),
      );
      if (mounted) {
        context.showToast(
          '恢复完成：${summary.foldersCount} 个盘位 · ${summary.uploadedCount} 条查重 · ${summary.ignoredCount} 条屏蔽',
          backgroundColor: const Color(0xFF16A34A),
          duration: const Duration(seconds: 3),
        );
      }
    } catch (e) {
      if (mounted) {
        context.showToast('恢复失败：$e', backgroundColor: Colors.redAccent);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: widget.cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: widget.borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '备份与恢复',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: widget.mutedColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '本地 JSON',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w600,
                    color: widget.mutedColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '备份盘位目录、查重指纹、屏蔽列表与偏好设置（不含 Strava 登录密钥）',
            style: TextStyle(
              fontSize: 12,
              color: widget.mutedColor,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _exportBackup,
                  icon: const Icon(Icons.upload_file_outlined, size: 17),
                  label: const Text('导出备份', style: TextStyle(fontSize: 13)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: SettingsPage._accent,
                    side: BorderSide(
                      color: SettingsPage._accent.withValues(alpha: 0.5),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _restoreFromBackup,
                  icon: const Icon(Icons.restore_rounded, size: 17),
                  label: const Text('从备份恢复', style: TextStyle(fontSize: 13)),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: widget.borderColor),
                    padding: const EdgeInsets.symmetric(vertical: 11),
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
    );
  }
}

class _SettingsRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String trailingText;
  final bool trailingHighlight;
  final Color mutedColor;
  final VoidCallback onTap;

  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailingText,
    this.trailingHighlight = false,
    required this.mutedColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 20, color: SettingsPage._accent),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: mutedColor),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              trailingText,
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w600,
                color: trailingHighlight ? SettingsPage._accent : mutedColor,
              ),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right_rounded, size: 18, color: mutedColor),
          ],
        ),
      ),
    );
  }
}

class _ModeOptionTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _ModeOptionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? SettingsPage._accent.withValues(alpha: 0.14)
              : (isDark ? const Color(0xFF0E1014) : const Color(0xFFF3F4F6)),
          border: Border.all(
            color: selected ? SettingsPage._accent : Colors.transparent,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: selected ? SettingsPage._accent : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF8E94A0)
                          : const Color(0xFF6B7280),
                    ),
                  ),
                ],
              ),
            ),
            if (selected)
              const Icon(
                Icons.check_circle_rounded,
                size: 18,
                color: SettingsPage._accent,
              ),
          ],
        ),
      ),
    );
  }
}
