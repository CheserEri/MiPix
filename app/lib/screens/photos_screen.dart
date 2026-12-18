import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../design_preview/preview_theme.dart';
import '../models/models.dart';
import '../providers/album_provider.dart';
import '../providers/photo_provider.dart';
import '../providers/transfer_provider.dart';
import '../services/photo_service.dart';
import '../widgets/animations.dart';
import '../widgets/local_media_thumb.dart';
import 'photo_viewer_screen.dart';

/// 「照片」标签页（新版液态玻璃 UI）：大标题 + 按日期分组的 4 列网格 +
/// 备份状态角标 + 多选模式（选择状态由主界面统一持有，底部玻璃操作栏也由主界面绘制）。
class PhotosScreen extends ConsumerStatefulWidget {
  const PhotosScreen({
    super.key,
    required this.selectMode,
    required this.selectedIds,
    required this.onToggleSelect,
    required this.onLongPressItem,
  });

  final bool selectMode;
  final Set<String> selectedIds;
  final ValueChanged<String> onToggleSelect;
  final ValueChanged<String> onLongPressItem;

  @override
  ConsumerState<PhotosScreen> createState() => _PhotosScreenState();
}

class _PhotosScreenState extends ConsumerState<PhotosScreen>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scrollController = ScrollController();

  /// 正在追加下一页（用于底部加载指示）。
  bool _loadingMore = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(localPhotosProvider.notifier).load();
    });
  }

  /// 滚动到接近底部时追加更早的照片，直到覆盖整个媒体库。
  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 600) {
      _loadMore();
    }
  }

  Future<void> _loadMore() async {
    final notifier = ref.read(localPhotosProvider.notifier);
    if (_loadingMore || !notifier.hasMore) return;
    setState(() => _loadingMore = true);
    await notifier.loadMore();
    if (mounted) setState(() => _loadingMore = false);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  int? _indexByKey(List<MediaItem> items, Key key) {
    if (key is! ValueKey<String>) return null;
    final i = items.indexWhere((p) => p.id == key.value);
    return i < 0 ? null : i;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen(mediaChangeTickProvider, (_, __) {
      ref.read(localPhotosProvider.notifier).load(fromChange: true);
    });

    // 列表刷新后在「非顶部」被插入新内容时补偿滚动偏移。
    ref.listen<AsyncValue<List<MediaItem>>>(localPhotosProvider, (prev, next) {
      final prevItems = prev?.valueOrNull;
      final nextItems = next.valueOrNull;
      if (prevItems != null &&
          nextItems != null &&
          prevItems.isNotEmpty &&
          nextItems.isNotEmpty &&
          prevItems.first.id == nextItems.first.id) {
        return;
      }
      final pos =
          _scrollController.hasClients ? _scrollController.position : null;
      if (pos == null || pos.pixels <= 1) return;
      final oldExtent = pos.maxScrollExtent;
      final oldOffset = pos.pixels;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_scrollController.hasClients) return;
        final p = _scrollController.position;
        final delta = p.maxScrollExtent - oldExtent;
        if (delta.abs() < 0.5) return;
        final target =
            (oldOffset + delta).clamp(0.0, p.maxScrollExtent).toDouble();
        if ((target - p.pixels).abs() > 0.5) _scrollController.jumpTo(target);
      });
    });

    final photosAsync = ref.watch(localPhotosProvider);
    final access = ref.watch(localAccessProvider).valueOrNull;
    final synced = ref.watch(syncedForCurrentServerProvider);
    final uploading = ref.watch(uploadingPathsProvider);
    final newIds = ref.watch(newlyAddedPhotoIdsProvider);

    final topInset = MediaQuery.of(context).padding.top + 60;
    final bottomInset = 150 + MediaQuery.of(context).padding.bottom;
    final title = widget.selectMode
        ? '已选择${widget.selectedIds.length}项'
        : '照片';

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, topInset, 20, 6),
          child: Text(title, style: GalleryPreviewText.largeTitle),
        ),
      ),
    ];

    slivers.addAll(
      photosAsync.when(
        loading: () => [
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: CircularProgressIndicator(
                color: GalleryPreviewColors.accent,
              ),
            ),
          ),
        ],
        error: (err, _) => [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: EdgeInsets.fromLTRB(24, 0, 24, bottomInset),
                child: Text(
                  '加载失败: $err',
                  textAlign: TextAlign.center,
                  style: GalleryPreviewText.secondary,
                ),
              ),
            ),
          ),
        ],
        data: (photos) {
          if (access != null && !access.canRead) {
            return [
              _stateSliver(
                icon: Icons.lock_outline_rounded,
                title: '需要相册访问权限',
                subtitle: access == LocalAccess.restricted
                    ? '系统限制了本应用读取相册，请在系统设置中为 米影相册 开启"存储/照片"权限。'
                    : '米影相册 需要相册权限才能显示照片，请前往系统设置为 米影相册 开启权限。',
                bottomInset: bottomInset,
                actions: [
                  _GlassActionButton(
                    label: '打开设置',
                    primary: true,
                    onTap: () => PhotoService.openSettings(),
                  ),
                  const SizedBox(width: 12),
                  _GlassActionButton(
                    label: '重新检测',
                    onTap: () => ref.read(localPhotosProvider.notifier).load(),
                  ),
                ],
              ),
            ];
          }
          if (photos.isEmpty) {
            return [
              _stateSliver(
                icon: Icons.photo_library_outlined,
                title: '暂无照片',
                subtitle: '设备上还没有可显示的图片或视频',
                bottomInset: bottomInset,
              ),
            ];
          }

          // 首屏不足一屏时自动补下一页，否则没有滚动事件可触发加载更多。
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_scrollController.hasClients) return;
            if (ref.read(localPhotosProvider.notifier).hasMore &&
                _scrollController.position.maxScrollExtent <= 0) {
              _loadMore();
            }
          });
          if (newIds.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted &&
                  ref.read(newlyAddedPhotoIdsProvider).isNotEmpty) {
                ref.read(newlyAddedPhotoIdsProvider.notifier).state = {};
              }
            });
          }

          final grouped = _groupByDate(photos);
          final out = <Widget>[];
          for (final entry in grouped.entries) {
            out.add(
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                  child: Text(
                    _formatDateHeader(entry.key),
                    style: GalleryPreviewText.dateHeader,
                  ),
                ),
              ),
            );
            out.add(
              SliverGrid(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 4,
                  mainAxisSpacing: 2,
                  crossAxisSpacing: 2,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final photo = entry.value[index];
                    return AppearIn(
                      key: ValueKey(photo.id),
                      animate: newIds.contains(photo.id),
                      child: _PhotoCell(
                        photo: photo,
                        selectMode: widget.selectMode,
                        selected: widget.selectedIds.contains(photo.id),
                        isSynced: synced.contains(photo.path),
                        isUploading: uploading.contains(photo.path),
                        onTap: () {
                          if (widget.selectMode) {
                            HapticFeedback.lightImpact();
                            widget.onToggleSelect(photo.id);
                          } else {
                            _openViewer(photos, photo);
                          }
                        },
                        onLongPress: () {
                          if (!widget.selectMode) {
                            HapticFeedback.mediumImpact();
                            widget.onLongPressItem(photo.id);
                          }
                        },
                      ),
                    );
                  },
                  findChildIndexCallback: (key) =>
                      _indexByKey(entry.value, key),
                  childCount: entry.value.length,
                ),
              ),
            );
          }
          if (_loadingMore) {
            out.add(
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: GalleryPreviewColors.accent,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }
          out.add(SliverToBoxAdapter(child: SizedBox(height: bottomInset)));
          return out;
        },
      ),
    );

    return CustomScrollView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: slivers,
    );
  }

  Widget _stateSliver({
    required IconData icon,
    required String title,
    required String subtitle,
    required double bottomInset,
    List<Widget>? actions,
  }) {
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(32, 0, 32, bottomInset),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 56, color: GalleryPreviewColors.textTertiary),
              const SizedBox(height: 14),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: GalleryPreviewColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                style: GalleryPreviewText.secondary.copyWith(height: 1.5),
              ),
              if (actions != null) ...[
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Map<DateTime, List<MediaItem>> _groupByDate(List<MediaItem> photos) {
    final map = <DateTime, List<MediaItem>>{};
    for (final photo in photos) {
      final date = DateTime(
        photo.modifiedAt.year,
        photo.modifiedAt.month,
        photo.modifiedAt.day,
      );
      map.putIfAbsent(date, () => []).add(photo);
    }
    final sorted = Map.fromEntries(
      map.entries.toList()..sort((a, b) => b.key.compareTo(a.key)),
    );
    return sorted;
  }

  String _formatDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    if (date == today) return '今天';
    if (date == yesterday) return '昨天';
    if (date.year != now.year) {
      return DateFormat('yyyy年M月d日').format(date);
    }
    return DateFormat('M月d日').format(date);
  }

  void _openViewer(List<MediaItem> photos, MediaItem initial) {
    final index = photos.indexWhere((p) => p.id == initial.id);
    Navigator.push(
      context,
      PageFadeTransition(
        child: PhotoViewerScreen(
          photos: photos,
          initialIndex: index < 0 ? 0 : index,
        ),
      ),
    ).then((deleted) {
      if (mounted && deleted == true) {
        ref.read(localPhotosProvider.notifier).load();
      }
    });
  }
}

class _PhotoCell extends StatelessWidget {
  const _PhotoCell({
    required this.photo,
    required this.selectMode,
    required this.selected,
    required this.isSynced,
    required this.isUploading,
    required this.onTap,
    required this.onLongPress,
  });

  final MediaItem photo;
  final bool selectMode;
  final bool selected;
  final bool isSynced;
  final bool isUploading;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          fit: StackFit.expand,
          children: [
            LocalMediaThumb(item: photo, showPlayIcon: false),
            if (photo.isVideo)
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(4, 2, 6, 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(Icons.play_arrow_rounded,
                      size: 15, color: Colors.white),
                ),
              ),
            if (isUploading && !selectMode)
              Positioned(
                top: 5,
                right: 5,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    '上传中',
                    style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: Colors.white),
                  ),
                ),
              ),
            if (!selectMode && !isUploading)
              Positioned(
                right: 5,
                bottom: 5,
                child: Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.28),
                  ),
                  child: Icon(
                    isSynced
                        ? Icons.cloud_done_rounded
                        : Icons.cloud_off_rounded,
                    size: 13,
                    color: isSynced
                        ? const Color(0xFF8AB8FF)
                        : Colors.white70,
                  ),
                ),
              ),
            if (selectMode)
              Positioned(
                right: 6,
                bottom: 6,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected
                        ? GalleryPreviewColors.accent
                        : Colors.black.withValues(alpha: 0.18),
                    border: Border.all(color: Colors.white, width: 2.2),
                  ),
                  child: selected
                      ? const Icon(Icons.check_rounded,
                          size: 15, color: Colors.white)
                      : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GlassActionButton extends StatelessWidget {
  const _GlassActionButton({
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 42,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: primary ? GalleryPreviewColors.accent : GalleryPreviewColors.fill,
          borderRadius: BorderRadius.circular(21),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            color: primary ? Colors.white : GalleryPreviewColors.textPrimary,
          ),
        ),
      ),
    );
  }
}
