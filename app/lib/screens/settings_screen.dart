import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../design_preview/preview_theme.dart';
import '../models/models.dart';
import '../providers/app_provider.dart';
import '../providers/smb_provider.dart';
import '../providers/transfer_provider.dart';
import '../services/cache_service.dart';
import '../services/smb_service.dart';
import '../services/video_thumbnail_service.dart';
import '../widgets/animations.dart';
import 'smb_screen.dart';

const SystemUiOverlayStyle _settingsOverlayStyle = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarContrastEnforced: false,
  systemStatusBarContrastEnforced: false,
);

/// 设置页（新版浅色 UI）：分组卡片列表，纯白圆角卡片承载各行。
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servers =
        ref.watch(smbServersProvider).valueOrNull ?? const <SmbConfig>[];
    final activeId = ref.watch(effectiveServerIdProvider);
    SmbConfig? active;
    for (final s in servers) {
      if (s.id == activeId) {
        active = s;
        break;
      }
    }
    final topSafe = MediaQuery.of(context).padding.top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _settingsOverlayStyle,
      child: Scaffold(
        backgroundColor: GalleryPreviewColors.background,
        body: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(4, topSafe + 4, 16, 4),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back_ios_new_rounded,
                          size: 21, color: GalleryPreviewColors.textPrimary),
                    ),
                    const SizedBox(width: 2),
                    const Text(
                      '设置',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: GalleryPreviewColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Section(
                    title: '云服务',
                    children: [
                      _SettingsRow(
                        title: 'SMB 服务器',
                        subtitle: _serverSubtitle(servers, active),
                        onTap: () => Navigator.push(
                          context,
                          PageSlideTransition(child: const SmbScreen()),
                        ),
                      ),
                    ],
                  ),
                  const _Section(
                    title: '存储',
                    children: [
                      _SettingsRow(
                        title: '本地相册根目录',
                        subtitle: '/storage/emulated/0/Pictures',
                      ),
                      _SettingsRow(
                        title: '下载位置',
                        subtitle: '图片 Pictures/<相册名> · 视频 Movies/<相册名>',
                      ),
                    ],
                  ),
                  const _TransferSection(),
                  const _CacheSection(),
                  const _Section(
                    title: '关于',
                    children: [
                      _SettingsRow(
                        title: '米影相册',
                        subtitle: '纯本地 SMB 相册管理',
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _serverSubtitle(List<SmbConfig> servers, SmbConfig? active) {
    if (servers.isEmpty) return '未配置，点击添加服务器';
    final base = '已配置 ${servers.length} 台';
    return active == null ? base : '$base · 当前 ${active.name}';
  }
}

/// 通用选项弹层：浅色圆角底部面板，选中项高亮并带勾选。
Future<T?> _showOptionSheet<T>(
  BuildContext context, {
  required String title,
  String? subtitle,
  required List<(T, String)> options,
  required T? current,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: GalleryPreviewColors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: GalleryPreviewColors.textPrimary,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(subtitle, style: GalleryPreviewText.secondary),
            ],
            const SizedBox(height: 10),
            for (final (value, label) in options)
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => Navigator.pop(ctx, value),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: value == current
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: value == current
                                ? GalleryPreviewColors.accent
                                : GalleryPreviewColors.textPrimary,
                          ),
                        ),
                      ),
                      if (value == current)
                        const Icon(Icons.check_rounded,
                            size: 20, color: GalleryPreviewColors.accent),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// 一个分组：小号分组标题 + 白色圆角卡片。
class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i != children.length - 1) {
        rows.add(const Divider(
          height: 1,
          thickness: 1,
          indent: 16,
          color: GalleryPreviewColors.divider,
        ));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
          child: Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: GalleryPreviewColors.textSecondary,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Material(
            color: GalleryPreviewColors.surface,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: rows,
            ),
          ),
        ),
      ],
    );
  }
}

/// 设置行：左侧标题（可选灰色副标题），可点击时右侧显示箭头。
class _SettingsRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;

  const _SettingsRow({
    required this.title,
    this.subtitle,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                      color: GalleryPreviewColors.textPrimary,
                      height: 1.3,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 13,
                        color: GalleryPreviewColors.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 12),
              const Icon(
                Icons.chevron_right_rounded,
                color: GalleryPreviewColors.textTertiary,
                size: 22,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 传输设置：备份并发数（默认 4，最高 8）。
class _TransferSection extends ConsumerWidget {
  const _TransferSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final concurrency = ref.watch(uploadConcurrencyProvider);
    return _Section(
      title: '传输',
      children: [
        _SettingsRow(
          title: '备份并发数',
          subtitle: '同时上传 $concurrency 个文件',
          onTap: () => _pickConcurrency(context, ref, concurrency),
        ),
      ],
    );
  }

  Future<void> _pickConcurrency(
    BuildContext context,
    WidgetRef ref,
    int current,
  ) async {
    final chosen = await _showOptionSheet<int>(
      context,
      title: '备份并发数',
      subtitle: '同时上传的文件数，过高可能被服务器限流（1 - $maxUploadConcurrency）',
      options: [
        for (var i = 1; i <= maxUploadConcurrency; i++) (i, '$i 个'),
      ],
      current: current,
    );
    if (chosen == null) return;
    await ref.read(uploadConcurrencyProvider.notifier).setConcurrency(chosen);
  }
}

/// 缓存设置：显示占用、设置上限、清除缓存。
class _CacheSection extends StatefulWidget {
  const _CacheSection();

  @override
  State<_CacheSection> createState() => _CacheSectionState();
}

class _CacheSectionState extends State<_CacheSection> {
  static const _limitOptions = <int>[
    200 * 1024 * 1024,
    500 * 1024 * 1024,
    1024 * 1024 * 1024,
    2 * 1024 * 1024 * 1024,
  ];

  final CacheService _cache = CacheService();
  int? _size;
  int? _limit;
  int? _retentionDays;
  int _originalSize = 0;
  int _thumbnailSize = 0;
  int _videoSize = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    await _cache.init();
    final size = await _cache.getCacheSize();
    final limit = await _cache.getCacheLimit();
    final retention = await _cache.getCacheRetentionDays();
    final breakdown = await _cache.getCacheBreakdown();
    final videoSize = await VideoThumbnailService.instance.getCacheSize();
    if (!mounted) return;
    setState(() {
      _size = size + videoSize;
      _limit = limit;
      _retentionDays = retention;
      _originalSize = breakdown.originals;
      _thumbnailSize = breakdown.thumbnails;
      _videoSize = videoSize;
    });
  }

  String _formatBytes(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }

  Future<void> _clearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: GalleryPreviewColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        title: const Text(
          '清除缓存',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: GalleryPreviewColors.textPrimary,
          ),
        ),
        content: Text(
          '将删除照片缩略图、原图和视频封面缓存（约 ${_size == null ? '--' : _formatBytes(_size!)}），'
          '下次浏览时会重新从 SMB 加载。',
          style: GalleryPreviewText.secondary.copyWith(height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              '取消',
              style: TextStyle(color: GalleryPreviewColors.textSecondary),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              '清除',
              style: TextStyle(color: GalleryPreviewColors.accent),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    await _cache.clearAllCache();
    SmbService.clearThumbnailMemoryCache();
    await VideoThumbnailService.instance.clearCache();
    await _refresh();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('缓存已清除'), duration: Duration(seconds: 1)),
    );
  }

  Future<void> _pickLimit() async {
    final chosen = await _showOptionSheet<int>(
      context,
      title: '缓存上限',
      subtitle: '照片缓存超出后优先清理原图；视频封面另限 100 MB',
      options: [for (final bytes in _limitOptions) (bytes, _formatBytes(bytes))],
      current: _limit,
    );
    if (chosen == null) return;
    await _cache.setCacheLimit(chosen);
    await _refresh();
  }

  Future<void> _pickRetention() async {
    const options = <int>[7, 30, 90];
    final chosen = await _showOptionSheet<int>(
      context,
      title: '原图与视频封面保留时间',
      subtitle: '缩略图长期保留；到期后清理原图与视频封面。',
      options: [for (final days in options) (days, '$days 天')],
      current: _retentionDays,
    );
    if (chosen == null) return;
    await _cache.setCacheRetentionDays(chosen);
    await VideoThumbnailService.instance.clearExpiredCache();
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: '缓存',
      children: [
        _SettingsRow(
          title: '已用缓存',
          subtitle: _size == null
              ? '统计中…'
              : '照片 ${_formatBytes(_originalSize + _thumbnailSize)} · 视频 ${_formatBytes(_videoSize)}',
        ),
        _SettingsRow(
          title: '照片缓存明细',
          subtitle:
              '缩略图 ${_formatBytes(_thumbnailSize)} · 原图 ${_formatBytes(_originalSize)}',
        ),
        _SettingsRow(
          title: '缓存上限',
          subtitle: _limit == null ? '统计中…' : '${_formatBytes(_limit!)}（照片缓存）',
          onTap: _pickLimit,
        ),
        _SettingsRow(
          title: '自动清理周期',
          subtitle: _retentionDays == null
              ? '读取中…'
              : '原图与视频封面保留 ${_retentionDays!} 天；缩略图长期保留',
          onTap: _pickRetention,
        ),
        _SettingsRow(
          title: '清除缓存',
          subtitle: _busy ? '正在清理…' : '删除照片和视频封面缓存',
          onTap: _busy ? null : _clearCache,
        ),
      ],
    );
  }
}
