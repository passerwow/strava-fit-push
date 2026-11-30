import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';

import 'app_prefs.dart';
import 'coord_fixer.dart';
import 'scan_dedup_manager.dart';
import 'track_map_preview.dart';

const Color kStravaOrange = Color(0xFFFC4C02);
const Color kDarkBg = Color(0xFF0B0C0E);
const Color kDarkBorder = Color(0xFF222630);
const Color kDarkMuted = Color(0xFF8E94A0);

class UploadReviewItem {
  final XFile file;
  ActivityFileSummary? summary;
  String? fingerprint;
  bool isDuplicate;
  bool isBlocked;
  String? duplicateReason;
  CoordMode coordMode;
  String sportType;
  bool sportEdited;
  bool included;
  bool inspected;

  UploadReviewItem({
    required this.file,
    required this.coordMode,
    this.summary,
    this.fingerprint,
    this.isDuplicate = false,
    this.isBlocked = false,
    this.duplicateReason,
    this.sportType = 'Default',
    this.sportEdited = false,
    this.included = true,
    this.inspected = false,
  });
}

class CoordModeSegmented extends StatelessWidget {
  final CoordMode selected;
  final ValueChanged<CoordMode> onChanged;

  const CoordModeSegmented({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark ? kDarkBg : const Color(0xFFF3F4F6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: CoordMode.values.map((mode) {
          final active = mode == selected;
          return Expanded(
            child: GestureDetector(
              onTap: () => onChanged(mode),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: active ? kStravaOrange : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Text(
                  mode.shortLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    color: active
                        ? Colors.white
                        : (isDark ? kDarkMuted : const Color(0xFF6B7280)),
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

class TelemetryUploadSheet extends StatefulWidget {
  final List<XFile> files;
  final CoordMode initialCoordMode;
  final Map<String, String>? precomputedHashes;
  final int initialIndex;
  final Future<void> Function(List<UploadReviewItem> items) onUpload;

  const TelemetryUploadSheet({
    super.key,
    required this.files,
    required this.initialCoordMode,
    this.precomputedHashes,
    this.initialIndex = 0,
    required this.onUpload,
  });

  @override
  State<TelemetryUploadSheet> createState() => _TelemetryUploadSheetState();
}

class _TelemetryUploadSheetState extends State<TelemetryUploadSheet> {
  late final List<UploadReviewItem> _items;
  late int _currentIndex;
  bool _loadingCurrent = true;

  @override
  void initState() {
    super.initState();
    _items = widget.files
        .map(
          (f) => UploadReviewItem(
            file: f,
            coordMode: widget.initialCoordMode,
            fingerprint: widget.precomputedHashes?[f.path],
          ),
        )
        .toList();
    _currentIndex = widget.initialIndex.clamp(0, _items.length - 1);
    _inspectItem(_currentIndex);
    _checkDuplicatesForAll();
  }

  Future<void> _inspectItem(int idx) async {
    final item = _items[idx];
    if (item.inspected) {
      if (mounted && idx == _currentIndex) {
        setState(() => _loadingCurrent = false);
      }
      return;
    }

    if (mounted && idx == _currentIndex) {
      setState(() => _loadingCurrent = true);
    }

    try {
      final summary = await CoordFixer.inspectFile(item.file);
      if (!mounted) return;
      item.summary = summary;
      if (!item.sportEdited) {
        item.sportType = summary.suggestedSport;
      }
      item.inspected = true;
    } catch (_) {
      item.inspected = true;
    } finally {
      if (mounted && idx == _currentIndex) {
        setState(() => _loadingCurrent = false);
      }
    }
  }

  Future<void> _checkDuplicatesForAll() async {
    final seenHashes = <String>{};
    final mgr = ScanDedupManager();
    for (final item in _items) {
      final hash = item.fingerprint ?? await mgr.computeFileHash(item.file);
      if (!mounted) return;
      if (hash == null) continue;
      item.fingerprint = hash;
      if (mgr.isIgnoredHash(hash)) {
        item.isBlocked = true;
        item.included = false;
      } else if (mgr.isUploadedHash(hash)) {
        item.isDuplicate = true;
        item.duplicateReason = '查重命中：该文件内容已上传过';
        item.included = false;
      } else if (!seenHashes.add(hash)) {
        item.isDuplicate = true;
        item.duplicateReason = '查重命中：批次内存在完全相同的副本';
        item.included = false;
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _toggleBlockItem(UploadReviewItem item) async {
    final mgr = ScanDedupManager();
    final hash = item.fingerprint ?? await mgr.computeFileHash(item.file);
    if (!mounted || hash == null || hash.isEmpty) return;
    item.fingerprint = hash;
    if (!item.isBlocked) {
      var fileSize = item.summary?.fileSizeBytes ?? 0;
      if (fileSize <= 0) {
        try {
          fileSize = await item.file.length();
        } catch (_) {}
      }
      await mgr.markIgnored(
        hash: hash,
        fileName: item.file.name,
        fileSize: fileSize,
      );
      if (!mounted) return;
      setState(() {
        item.isBlocked = true;
        item.included = false;
      });
      context.showToast('已永久屏蔽，下次扫描不再提示');
    } else {
      await mgr.unignoreHash(hash);
      if (!mounted) return;
      setState(() {
        item.isBlocked = false;
        item.included = true;
      });
      context.showToast('已取消屏蔽');
    }
  }

  void _selectIndex(int idx) {
    if (idx < 0 || idx >= _items.length || idx == _currentIndex) return;
    setState(() {
      _currentIndex = idx;
      _loadingCurrent = !_items[idx].inspected;
    });
    _inspectItem(idx);
  }

  void _applyCurrentSettingsToAll() {
    final current = _items[_currentIndex];
    setState(() {
      for (final item in _items) {
        item.coordMode = current.coordMode;
        item.sportType = current.sportType;
        item.sportEdited = true;
      }
    });
    context.showToast('已将当前纠偏与运动类型套用到全部 ${_items.length} 个文件');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF16181D) : Colors.white;
    final boxBg = isDark ? const Color(0xFF0E1014) : const Color(0xFFF5F6F8);
    final borderColor = isDark ? kDarkBorder : const Color(0xFFE5E7EB);
    final mutedColor = isDark ? kDarkMuted : const Color(0xFF6B7280);

    final current = _items[_currentIndex];
    final summary = current.summary;
    final extBadge = current.file.name.split('.').last.toUpperCase();
    final includedIndices = <int>[];
    final skippedIndices = <int>[];
    for (var i = 0; i < _items.length; i++) {
      if (_items[i].included) {
        includedIndices.add(i);
      } else {
        skippedIndices.add(i);
      }
    }
    final selectedCount = includedIndices.length;
    final skippedCount = skippedIndices.length;

    Widget buildIndexChip(int idx) {
      final item = _items[idx];
      final active = idx == _currentIndex;
      final isSkipped = !item.included;
      final label = isSkipped
          ? (item.isBlocked
                ? '#${idx + 1} 屏蔽'
                : (item.isDuplicate ? '#${idx + 1} 重复' : '#${idx + 1} 跳过'))
          : '#${idx + 1}';

      final Color bgColor;
      final Color fgColor;
      final Color chipBorder;
      if (isSkipped) {
        bgColor = active
            ? const Color(0xFF7F1D1D)
            : Colors.redAccent.withValues(alpha: 0.10);
        fgColor = active ? Colors.white : Colors.redAccent;
        chipBorder = item.isDuplicate
            ? Colors.orange.withValues(alpha: active ? 0.95 : 0.55)
            : Colors.redAccent.withValues(alpha: active ? 0.95 : 0.42);
      } else {
        bgColor = active ? kStravaOrange : sheetBg;
        fgColor = active
            ? Colors.white
            : (isDark ? Colors.white : const Color(0xFF111827));
        chipBorder = active ? kStravaOrange : borderColor;
      }

      return GestureDetector(
        onTap: () => _selectIndex(idx),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: chipBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isSkipped && !active) ...[
                Container(
                  width: 5,
                  height: 5,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF4ADE80),
                  ),
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontFamily: 'monospace',
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: fgColor,
                  decoration: isSkipped ? TextDecoration.lineThrough : null,
                  decorationColor: fgColor,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final barChildren = <Widget>[
      for (var i = 0; i < includedIndices.length; i++) ...[
        if (i > 0) const SizedBox(width: 6),
        buildIndexChip(includedIndices[i]),
      ],
      if (includedIndices.isNotEmpty && skippedIndices.isNotEmpty) ...[
        const SizedBox(width: 8),
        Container(width: 1, height: 18, color: borderColor),
        const SizedBox(width: 8),
        Text(
          '跳过',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: Colors.redAccent.withValues(alpha: 0.85),
          ),
        ),
        const SizedBox(width: 6),
      ],
      for (var i = 0; i < skippedIndices.length; i++) ...[
        if (i > 0) const SizedBox(width: 6),
        buildIndexChip(skippedIndices[i]),
      ],
    ];

    List<double>? convertedCoord;
    if (summary?.startLat != null && summary?.startLng != null) {
      convertedCoord = CoordinateConverter.convert(
        summary!.startLat!,
        summary.startLng!,
        current.coordMode,
      );
    }

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.90,
      ),
      decoration: BoxDecoration(
        color: sheetBg,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border(top: BorderSide(color: borderColor)),
      ),
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: mutedColor.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 10),

              if (_items.length > 1) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: boxBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Text(
                            '逐个审查 ${_currentIndex + 1}/${_items.length}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.w700,
                              color: kStravaOrange,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '待传 $selectedCount',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF4ADE80),
                            ),
                          ),
                          if (skippedCount > 0) ...[
                            const SizedBox(width: 6),
                            Text(
                              '· 跳过 $skippedCount',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.redAccent,
                              ),
                            ),
                          ],
                          const Spacer(),
                          _MiniNavIconBtn(
                            icon: Icons.chevron_left_rounded,
                            enabled: _currentIndex > 0,
                            onTap: () => _selectIndex(_currentIndex - 1),
                          ),
                          const SizedBox(width: 4),
                          _MiniNavIconBtn(
                            icon: Icons.chevron_right_rounded,
                            enabled: _currentIndex < _items.length - 1,
                            onTap: () => _selectIndex(_currentIndex + 1),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              if (current.isBlocked) {
                                _toggleBlockItem(current);
                              } else {
                                setState(
                                  () => current.included = !current.included,
                                );
                              }
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: current.included
                                    ? const Color(0xFF16241B)
                                    : Colors.redAccent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: current.included
                                      ? const Color(0xFF1E3A28)
                                      : Colors.redAccent.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Text(
                                current.included ? '✓ 本条上传' : '✕ 跳过',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: current.included
                                      ? const Color(0xFF4ADE80)
                                      : Colors.redAccent,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 28,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: barChildren,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
              ],

              // File Header
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          current.file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: current.included ? null : mutedColor,
                            decoration: current.included
                                ? null
                                : TextDecoration.lineThrough,
                            decorationColor: mutedColor,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          _loadingCurrent
                              ? '正在解析轨迹信息...'
                              : '${summary?.formattedSize ?? '--'} · ${summary?.trackPoints ?? 0} 个轨迹点',
                          style: TextStyle(
                            fontSize: 12,
                            fontFamily: 'monospace',
                            color: mutedColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!current.isBlocked) ...[
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () => _toggleBlockItem(current),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.redAccent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: Colors.redAccent.withValues(alpha: 0.35),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.visibility_off_outlined,
                              size: 12,
                              color: Colors.redAccent,
                            ),
                            SizedBox(width: 3),
                            Text(
                              '屏蔽',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.redAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ] else ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF7F1D1D),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.redAccent),
                      ),
                      child: const Text(
                        '已屏蔽',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                  if (!current.included && !current.isBlocked) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: Colors.redAccent.withValues(alpha: 0.4),
                        ),
                      ),
                      child: const Text(
                        '已跳过',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.redAccent,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: kStravaOrange.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      extBadge,
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        fontWeight: FontWeight.w700,
                        color: kStravaOrange,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InkWell(
                    onTap: () => Navigator.pop(context),
                    borderRadius: BorderRadius.circular(999),
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: Icon(
                        Icons.close_rounded,
                        size: 20,
                        color: mutedColor,
                      ),
                    ),
                  ),
                ],
              ),

              if (current.isBlocked) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2B1215),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.redAccent.withValues(alpha: 0.55),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.visibility_off_rounded,
                        size: 15,
                        color: Colors.redAccent,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          '本条已永久屏蔽 · 下次扫描将自动忽略',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.redAccent,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _toggleBlockItem(current),
                        child: const Text(
                          '取消屏蔽',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4ADE80),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (current.isDuplicate) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.orange.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.orange.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.copy_all_rounded,
                        size: 15,
                        color: Colors.orange,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          '${current.duplicateReason ?? '检测到重复文件'}（默认跳过）',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.orange,
                          ),
                        ),
                      ),
                      if (!current.included)
                        GestureDetector(
                          onTap: () => setState(() => current.included = true),
                          child: const Text(
                            '仍要上传',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.orange,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ] else if (!current.included) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.redAccent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: Colors.redAccent.withValues(alpha: 0.4),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.block_rounded,
                        size: 15,
                        color: Colors.redAccent,
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          '本条已跳过 · 上传已选时忽略',
                          style: TextStyle(
                            fontSize: 11,
                            color: Colors.redAccent,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => _toggleBlockItem(current),
                        child: const Text(
                          '永久屏蔽',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.redAccent,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: () => setState(() => current.included = true),
                        child: const Text(
                          '恢复上传',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF4ADE80),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 10),

              AnimatedOpacity(
                opacity: current.included ? 1.0 : 0.42,
                duration: const Duration(milliseconds: 180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_loadingCurrent)
                      Container(
                        height: 210,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: boxBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderColor),
                        ),
                        child: const CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: kStravaOrange,
                        ),
                      )
                    else
                      TrackMapPreview(
                        key: ValueKey('map_${_currentIndex}_${current.file.name}'),
                        rawPoints: summary?.previewPoints ?? const [],
                        coordMode: current.coordMode,
                        initialLayer: AppPrefs().defaultMapLayer,
                        height: 210,
                      ),

                    const SizedBox(height: 10),

                    Row(
                      children: [
                        Expanded(
                          child: _StatCell(
                            label: '距离',
                            value: summary?.formattedDistance ?? '--',
                            bg: boxBg,
                            muted: mutedColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _StatCell(
                            label: '时长',
                            value: summary?.formattedDuration ?? '--',
                            bg: boxBg,
                            muted: mutedColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _StatCell(
                            label: '爬升',
                            value: summary?.formattedAscent ?? '--',
                            bg: boxBg,
                            muted: mutedColor,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),

                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: boxBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderColor),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '起点原始',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                  color: mutedColor,
                                ),
                              ),
                              Text(
                                (summary?.startLat != null &&
                                        summary?.startLng != null)
                                    ? '${summary!.startLat!.toStringAsFixed(5)}, ${summary.startLng!.toStringAsFixed(5)}'
                                    : '未检测到 GPS 点',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 5),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                '上传坐标',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: kStravaOrange,
                                ),
                              ),
                              Text(
                                convertedCoord != null
                                    ? '${convertedCoord[0].toStringAsFixed(5)}, ${convertedCoord[1].toStringAsFixed(5)}'
                                    : '--',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w700,
                                  color: kStravaOrange,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 10),

                    CoordModeSegmented(
                      selected: current.coordMode,
                      onChanged: (m) {
                        setState(() => current.coordMode = m);
                        AppPrefs().setCoordMode(m);
                      },
                    ),

                    const SizedBox(height: 10),

                    Row(
                      children: [
                        _SportChip(
                          label: '默认',
                          selected: current.sportType == 'Default',
                          onTap: () => setState(() {
                            current.sportType = 'Default';
                            current.sportEdited = true;
                          }),
                        ),
                        const SizedBox(width: 8),
                        _SportChip(
                          label: '骑行',
                          selected: current.sportType == 'Ride',
                          onTap: () => setState(() {
                            current.sportType = 'Ride';
                            current.sportEdited = true;
                          }),
                        ),
                        const SizedBox(width: 8),
                        _SportChip(
                          label: '跑步',
                          selected: current.sportType == 'Run',
                          onTap: () => setState(() {
                            current.sportType = 'Run';
                            current.sportEdited = true;
                          }),
                        ),
                        const Spacer(),
                        if (_items.length > 1)
                          TextButton(
                            onPressed: _applyCurrentSettingsToAll,
                            style: TextButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              minimumSize: const Size(0, 32),
                            ),
                            child: const Text(
                              '套用到全部',
                              style: TextStyle(
                                fontSize: 11,
                                color: kStravaOrange,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 12),

              if (_items.length > 1 && _currentIndex < _items.length - 1)
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _selectIndex(_currentIndex + 1),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: borderColor),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          '下一个 (${_currentIndex + 2}/${_items.length})',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: selectedCount == 0
                            ? null
                            : () async {
                                Navigator.pop(context);
                                await widget.onUpload(_items);
                              },
                        child: Text('上传已选 ($selectedCount)'),
                      ),
                    ),
                  ],
                )
              else
                ElevatedButton(
                  onPressed: selectedCount == 0
                      ? null
                      : () async {
                          Navigator.pop(context);
                          await widget.onUpload(_items);
                        },
                  child: Text(
                    _items.length == 1
                        ? '立即上传到 Strava'
                        : '上传已选 ($selectedCount 个)',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniNavIconBtn extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final VoidCallback onTap;

  const _MiniNavIconBtn({
    required this.icon,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: enabled ? onTap : null,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: Colors.white.withValues(alpha: enabled ? 0.08 : 0.02),
        ),
        child: Icon(
          icon,
          size: 18,
          color: enabled ? null : Colors.grey.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  final String label;
  final String value;
  final Color bg;
  final Color muted;

  const _StatCell({
    required this.label,
    required this.value,
    required this.bg,
    required this.muted,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: muted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SportChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SportChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? kStravaOrange
              : (isDark ? kDarkBorder : const Color(0xFFF3F4F6)),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected
                ? Colors.white
                : (isDark ? const Color(0xFF9CA3AF) : const Color(0xFF4B5563)),
          ),
        ),
      ),
    );
  }
}
