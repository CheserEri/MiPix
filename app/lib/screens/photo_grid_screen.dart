import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../providers/album_provider.dart';
import '../providers/photo_provider.dart';
import '../providers/smb_provider.dart';
import '../providers/transfer_provider.dart';
import '../services/smb_service.dart';
import '../services/video_thumbnail_service.dart';
import '../services/download_service.dart';
import '../services/local_storage_service.dart';
import '../services/photo_service.dart';
import '../design_preview/preview_theme.dart';
import '../widgets/animations.dart';
import '../widgets/delete_confirm_sheet.dart';
import '../widgets/local_media_thumb.dart';
import 'photo_viewer_screen.dart';

/// 相册内页：进入某个相册后的照片网格。
///
/// 布局对齐小米相册：4 列密排（3px 间距）、左对齐日期分组头、居中标题；
/// 支持多选（瓦片右下角圆形勾选圈 + 分组头「全选」胶囊）。
class PhotoGridScreen extends ConsumerStatefulWidget {
  final String albumId;
  final String albumName;
  final bool isLocal;
  final bool isSettingCover;
  final String? albumPath;

  const PhotoGridScreen({
    super.key,
    required this.albumId,
    required this.albumName,
    required this.isLocal,
    this.isSettingCover = false,
    this.albumPath,
  });

  @override
  ConsumerState<PhotoGridScreen> createState() => _PhotoGridScreenState();
}

class _PhotoGridScreenState extends ConsumerState<PhotoGridScreen> {
  /// 设为封面场景下的单选（按文件名）。
  String? _selectedPhotoName;

  /// 普通浏览场景下的多选状态：选中的 [MediaItem.id] 集合。
  bool _multiSelect = false;
  final Set<String> _selected = {};

  /// 本次动态刷新相对上次新增的照片 id：只让这些瓦片播放入场动画。
  Set<String> _newIds = {};

  /// 本地相册正在追加下一页（用于显示底部加载指示）。
  bool _loadingMoreLocal = false;

  /// 是否展示过本地相册内容，用于区分「进入时就是空相册」与「内容被删空」。
  bool _hasShownLocalItems = false;

  /// 相册内容被删空后待执行的自动返回。
  bool _pendingEmptyExit = false;
  bool _leavingEmptyAlbum = false;

  final ScrollController _scrollController = ScrollController();

  /// 4 列网格，与「照片」页保持一致。
  static const SliverGridDelegateWithFixedCrossAxisCount _gridDelegate =
      SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: 4,
    crossAxisSpacing: 2,
    mainAxisSpacing: 2,
  );

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    if (widget.isLocal) {
      // 本地相册改为分页数据源，进入时主动加载首屏。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(albumItemsProvider(widget.albumId).notifier).load();
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 订阅路由状态：从查看器 / 弹层返回后若相册已空，补一次自动退页。
    ModalRoute.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.isLocal) {
        final items = ref.read(albumItemsProvider(widget.albumId)).valueOrNull;
        if (items != null) _handleLocalItems(items);
      }
      _leaveEmptyAlbumIfCurrent();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _handleLocalItems(List<MediaItem> items) {
    if (widget.isSettingCover) return;
    if (items.isNotEmpty) {
      _hasShownLocalItems = true;
      _pendingEmptyExit = false;
      return;
    }
    if (!_hasShownLocalItems) return;
    _pendingEmptyExit = true;
    _leaveEmptyAlbumIfCurrent();
  }

  void _leaveEmptyAlbumIfCurrent() {
    if (!_pendingEmptyExit || _leavingEmptyAlbum || !mounted) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isCurrent) return;
    _leavingEmptyAlbum = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = ModalRoute.of(context);
      if (current != null && !current.isCurrent) {
        _leavingEmptyAlbum = false;
        return;
      }
      // 相册已空（最后一张被删除或移出）：刷新相册列表后回到上一级。
      ref.read(localLibraryProvider.notifier).load();
      Navigator.of(context).maybePop();
    });
  }

  void _onScroll() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 500) {
      _loadMore();
    }
  }

  void _loadMore() {
    if (widget.isLocal) {
      _loadMoreLocal();
      return;
    }
    final path = ref.read(smbCurrentPathProvider);
    ref
        .read(smbItemsPagedProvider((serverId: widget.albumId, path: path))
            .notifier)
        .loadMore();
  }

  /// 本地相册分页：滚动到底追加下一页，直到与相册总数对齐。
  Future<void> _loadMoreLocal() async {
    final notifier = ref.read(albumItemsProvider(widget.albumId).notifier);
    if (_loadingMoreLocal || !notifier.hasMore) return;
    setState(() => _loadingMoreLocal = true);
    await notifier.loadMore();
    if (mounted) setState(() => _loadingMoreLocal = false);
  }

  /// 刷新当前相册内容（返回查看器删除照片后也会调用）。
  void _refresh() {
    if (widget.isLocal) {
      ref.read(albumItemsProvider(widget.albumId).notifier).load();
    } else {
      final path = ref.read(smbCurrentPathProvider);
      ref
          .read(smbItemsPagedProvider((serverId: widget.albumId, path: path))
              .notifier)
          .load();
    }
  }

  List<MediaItem> _localItems() =>
      ref.read(albumItemsProvider(widget.albumId)).valueOrNull ??
      const <MediaItem>[];

  List<MediaItem> _remoteItems() {
    final path = ref.read(smbCurrentPathProvider);
    return ref
            .read(smbItemsPagedProvider((serverId: widget.albumId, path: path)))
            .valueOrNull
            ?.items ??
        const <MediaItem>[];
  }

  List<MediaItem> _allItems() => widget.isLocal ? _localItems() : _remoteItems();

  void _exitMultiSelect() {
    setState(() {
      _multiSelect = false;
      _selected.clear();
    });
  }

  void _selectAll() {
    final items = _allItems();
    setState(() {
      if (items.isNotEmpty && _selected.length == items.length) {
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(items.map((e) => e.id));
      }
    });
  }

  void _toggleGroupSelection(List<MediaItem> group) {
    final ids = group.map((e) => e.id).toSet();
    final allSelected = ids.every(_selected.contains);
    setState(() {
      if (allSelected) {
        _selected.removeAll(ids);
      } else {
        _selected.addAll(ids);
      }
    });
  }

  void _enterMultiSelect(String id) {
    setState(() {
      _multiSelect = true;
      _selected.add(id);
    });
    HapticFeedback.mediumImpact();
  }

  void _toggleSelect(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
    });
    HapticFeedback.lightImpact();
  }

  void _openViewer(List<MediaItem> items, MediaItem item,
      {required bool isRemote}) {
    final index = items.indexWhere((e) => e.id == item.id);
    Navigator.push(
      context,
      PageFadeTransition(
        child: PhotoViewerScreen(
          photos: items,
          initialIndex: index < 0 ? 0 : index,
          isRemote: isRemote,
          serverId: isRemote ? widget.albumId : null,
        ),
      ),
    ).then((deleted) {
      // 只有查看器里确实删除了照片才需要重载列表；否则重载会把分页
      // 退回到第一页，返回时滚动位置也跟着丢失（老照片页跳回近期页）。
      if (!mounted) return;
      if (deleted == true) _refresh();
      if (widget.isLocal) {
        final items = ref.read(albumItemsProvider(widget.albumId)).valueOrNull;
        if (items != null) _handleLocalItems(items);
      }
      _leaveEmptyAlbumIfCurrent();
    });
  }

  void _showGridMenu() {
    showModalBottomSheet<String>(
      context: context,
      backgroundColor: GalleryPreviewColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            _SheetActionRow(
              label: '选择',
              onTap: () => Navigator.pop(ctx, 'select'),
            ),
            _SheetActionRow(
              label: '刷新',
              onTap: () => Navigator.pop(ctx, 'refresh'),
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    ).then((v) {
      if (!mounted || v == null) return;
      if (v == 'select') {
        setState(() => _multiSelect = true);
      } else {
        _refresh();
      }
    });
  }

  // ---------------------------------------------------------------------------
  // 顶栏
  // ---------------------------------------------------------------------------

  PreferredSizeWidget _buildHeader(bool multi) {
    final topSafe = MediaQuery.of(context).padding.top;
    final items = _allItems();
    final allSelected = items.isNotEmpty && _selected.length == items.length;
    final Widget left;
    final String title;
    final List<Widget> actions;

    if (multi) {
      left = IconButton(
        onPressed: _exitMultiSelect,
        icon: const Icon(Icons.close_rounded,
            size: 25, color: GalleryPreviewColors.textPrimary),
      );
      title = '已选择 ${_selected.length} 项';
      actions = [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _selectAll,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              allSelected ? '取消全选' : '全选',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: GalleryPreviewColors.accent,
              ),
            ),
          ),
        ),
      ];
    } else {
      left = IconButton(
        onPressed: () => Navigator.pop(context),
        icon: const Icon(Icons.arrow_back_ios_new_rounded,
            size: 21, color: GalleryPreviewColors.textPrimary),
      );
      title = widget.albumName;
      actions = widget.isSettingCover
          ? const []
          : [
              IconButton(
                onPressed: _showGridMenu,
                icon: const Icon(Icons.more_vert_rounded,
                    size: 24, color: GalleryPreviewColors.textPrimary),
              ),
            ];
    }

    return PreferredSize(
      preferredSize: Size.fromHeight(topSafe + 52),
      child: ColoredBox(
        color: GalleryPreviewColors.background,
        child: Padding(
          padding: EdgeInsets.only(top: topSafe),
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 4),
                left,
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: GalleryPreviewColors.textPrimary,
                    ),
                  ),
                ),
                ...actions,
                const SizedBox(width: 4),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.photo_library_outlined,
                size: 56, color: GalleryPreviewColors.textTertiary),
            SizedBox(height: 14),
            Text(
              '暂无照片',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: GalleryPreviewColors.textPrimary,
              ),
            ),
            SizedBox(height: 8),
            Text(
              '该相册里还没有可显示的内容',
              textAlign: TextAlign.center,
              style: GalleryPreviewText.secondary,
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 页面构建
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    if (widget.isLocal) {
      // 系统媒体库变化（如本相册内新增截图）时自动刷新，无需手动刷新。
      ref.listen(mediaChangeTickProvider, (_, __) {
        ref.read(albumItemsProvider(widget.albumId).notifier).load();
      });
      // 记录本次刷新增的照片 id，只让新瓦片播放入场动画。
      ref.listen<AsyncValue<List<MediaItem>>>(
        albumItemsProvider(widget.albumId),
        (prev, next) {
          final prevItems = prev?.valueOrNull;
          final nextItems = next.valueOrNull;
          if (nextItems != null) _handleLocalItems(nextItems);
          if (prevItems == null || nextItems == null) return;
          // 尾部追加（加载更早的内容）不是新增照片，不播放入场动画。
          if (prevItems.isNotEmpty &&
              nextItems.isNotEmpty &&
              prevItems.first.id == nextItems.first.id) {
            return;
          }
          final prevIds = prevItems.map((e) => e.id).toSet();
          final added = nextItems
              .where((e) => !prevIds.contains(e.id))
              .map((e) => e.id)
              .toSet();
          if (added.isEmpty) return;
          setState(() => _newIds = added);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _newIds.isNotEmpty) {
              setState(() => _newIds = {});
            }
          });
        },
      );
      return _buildLocalGrid();
    } else {
      return _buildRemoteGrid();
    }
  }

  /// 依据瓦片的 [ValueKey]（照片 id）找到它在分组内的新下标，
  /// 使 Sliver 在列表头部插入新照片时搬移已有瓦片而非重建它们。
  int? _indexByKey(List<MediaItem> items, Key key) {
    if (key is! ValueKey<String>) return null;
    final i = items.indexWhere((p) => p.id == key.value);
    return i < 0 ? null : i;
  }

  Widget _buildLocalGrid() {
    final itemsAsync = ref.watch(albumItemsProvider(widget.albumId));
    final uploading = ref.watch(uploadingPathsProvider);
    final coverMode = widget.isSettingCover;
    final multi = _multiSelect && !coverMode;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _gridOverlayStyle,
      child: Scaffold(
        backgroundColor: GalleryPreviewColors.background,
        appBar: _buildHeader(multi),
        body: itemsAsync.when(
          loading: () => const Center(
            child: CircularProgressIndicator(
              color: GalleryPreviewColors.accent,
            ),
          ),
          error: (err, _) => Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '加载失败，请稍后重试',
                textAlign: TextAlign.center,
                style: GalleryPreviewText.secondary,
              ),
            ),
          ),
          data: (items) {
            _handleLocalItems(items);
            if (items.isEmpty) {
              return _pendingEmptyExit
                  ? const SizedBox.shrink()
                  : _emptyState();
            }
            // 首屏不足一屏时自动补下一页，否则没有滚动事件可触发加载更多。
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted || !_scrollController.hasClients) return;
              final notifier =
                  ref.read(albumItemsProvider(widget.albumId).notifier);
              if (notifier.hasMore &&
                  _scrollController.position.maxScrollExtent <= 0) {
                _loadMoreLocal();
              }
            });
            final grouped = _groupByDate(items);
            return CustomScrollView(
              controller: _scrollController,
              slivers: [
                const SliverToBoxAdapter(child: SizedBox(height: 4)),
                for (final entry in grouped.entries) ...[
                  SliverToBoxAdapter(
                    child: _GroupHeader(
                      text: _formatDateHeader(entry.key),
                      multiSelect: multi,
                      allSelected: entry.value
                          .every((it) => _selected.contains(it.id)),
                      onToggleAll: () => _toggleGroupSelection(entry.value),
                    ),
                  ),
                  SliverGrid(
                    gridDelegate: _gridDelegate,
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final item = entry.value[index];
                        final selected = coverMode
                            ? _selectedPhotoName == item.name
                            : _selected.contains(item.id);
                        return AppearIn(
                          key: ValueKey(item.id),
                          animate: _newIds.contains(item.id),
                          child: _buildTile(
                            isRemote: false,
                            item: item,
                            selected: selected,
                            multiSelect: multi,
                            coverBorder: coverMode,
                            badge: (!multi && uploading.contains(item.path))
                                ? _uploadBadge()
                                : null,
                            onTap: () {
                              if (coverMode) {
                                setState(() {
                                  _selectedPhotoName =
                                      selected ? null : item.name;
                                });
                                return;
                              }
                              if (multi) {
                                _toggleSelect(item.id);
                                return;
                              }
                              _openViewer(items, item, isRemote: false);
                            },
                            onLongPress: coverMode
                                ? null
                                : () {
                                    if (!_multiSelect) {
                                      _enterMultiSelect(item.id);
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
                ],
                if (_loadingMoreLocal)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 16),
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
                const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
              ],
            );
          },
        ),
        bottomSheet: multi && _selected.isNotEmpty
            ? _SelectionActionBar(
                actions: [
                  _SelectionAction(Icons.ios_share_outlined, '发送', _shareSelected),
                  _SelectionAction(
                      Icons.delete_outline_rounded, '删除', _deleteSelected),
                ],
              )
            : null,
        floatingActionButton: coverMode && _selectedPhotoName != null
            ? _buildCoverFab()
            : null,
      ),
    );
  }

  Widget _buildRemoteGrid() {
    final path = ref.watch(smbCurrentPathProvider);
    final pagedAsync =
        ref.watch(smbItemsPagedProvider((serverId: widget.albumId, path: path)));
    final multi = _multiSelect;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _gridOverlayStyle,
      child: Scaffold(
        backgroundColor: GalleryPreviewColors.background,
        appBar: _buildHeader(multi),
        body: pagedAsync.when(
          loading: () {
            final progress = ref.watch(
              smbScanProgressProvider((serverId: widget.albumId, path: path)),
            );
            return _buildScanProgress(progress);
          },
          error: (err, _) => Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Text(
                '加载失败，请稍后重试',
                textAlign: TextAlign.center,
                style: GalleryPreviewText.secondary,
              ),
            ),
          ),
          data: (page) {
            final items = page.items;
            if (items.isEmpty) {
              return _emptyState();
            }
            final grouped = _groupByDate(items);
            return NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if (notification is ScrollEndNotification) {
                  if (notification.metrics.pixels >=
                      notification.metrics.maxScrollExtent - 500) {
                    _loadMore();
                  }
                }
                return false;
              },
              child: CustomScrollView(
                controller: _scrollController,
                slivers: [
                  const SliverToBoxAdapter(child: SizedBox(height: 4)),
                  for (final entry in grouped.entries) ...[
                    SliverToBoxAdapter(
                      child: _GroupHeader(
                        text: _formatDateHeader(entry.key),
                        multiSelect: multi,
                        allSelected: entry.value
                            .every((it) => _selected.contains(it.id)),
                        onToggleAll: () => _toggleGroupSelection(entry.value),
                      ),
                    ),
                    SliverGrid(
                      gridDelegate: _gridDelegate,
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final item = entry.value[index];
                          final selected = _selected.contains(item.id);
                          return _buildTile(
                            isRemote: true,
                            item: item,
                            selected: selected,
                            multiSelect: multi,
                            onTap: () {
                              if (multi) {
                                _toggleSelect(item.id);
                                return;
                              }
                              _openViewer(items, item, isRemote: true);
                            },
                            onLongPress: () {
                              if (!_multiSelect) _enterMultiSelect(item.id);
                            },
                          );
                        },
                        childCount: entry.value.length,
                      ),
                    ),
                  ],
                  if (page.hasMore)
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: GalleryPreviewColors.accent,
                            strokeWidth: 2,
                          ),
                        ),
                      ),
                    ),
                  const SliverPadding(padding: EdgeInsets.only(bottom: 24)),
                ],
              ),
            );
          },
        ),
        bottomSheet: multi && _selected.isNotEmpty
            ? _SelectionActionBar(
                actions: [
                  _SelectionAction(Icons.download_outlined, '下载', _downloadSelected),
                ],
              )
            : null,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // 选中态操作
  // ---------------------------------------------------------------------------

  Future<void> _shareSelected() async {
    final selected =
        _localItems().where((it) => _selected.contains(it.id)).toList();
    if (selected.isEmpty) return;
    try {
      await Share.shareXFiles(selected.map((e) => XFile(e.path)).toList());
    } catch (e) {
      debugPrint('[share] 发送失败：$e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('发送失败，请稍后重试')),
        );
      }
    }
  }

  Future<void> _deleteSelected() async {
    final messenger = ScaffoldMessenger.of(context);
    final selected =
        _localItems().where((it) => _selected.contains(it.id)).toList();
    if (selected.isEmpty) return;
    final message = selected.length == 1
        ? (selected.first.isVideo
            ? '要允许米影相册删除这段视频吗？'
            : '要允许米影相册删除这张照片吗？')
        : '要允许米影相册删除这 ${selected.length} 项内容吗？';
    final confirmed = await showDeleteConfirmSheet(context, message: message);
    if (!confirmed) return;
    try {
      final granted = await PhotoService.ensureDirectDeleteAccess();
      if (!granted) {
        messenger.showSnackBar(
          const SnackBar(content: Text('需要授予“所有文件访问权限”才能删除')),
        );
        return;
      }
      final deleted = await PhotoService.deleteMediaItems(selected);
      if (deleted.isEmpty) return;
      if (mounted) {
        setState(() {
          _multiSelect = false;
          _selected.clear();
        });
      }
      _refresh();
      messenger.showSnackBar(SnackBar(content: Text('已删除 ${deleted.length} 项')));
    } catch (e) {
      debugPrint('[album] 删除失败：$e');
      messenger.showSnackBar(const SnackBar(content: Text('删除失败，请稍后重试')));
    }
  }

  Future<void> _downloadSelected() async {
    final messenger = ScaffoldMessenger.of(context);
    final selected =
        _remoteItems().where((it) => _selected.contains(it.id)).toList();
    if (selected.isEmpty) return;
    messenger.showSnackBar(
        SnackBar(content: Text('开始下载 ${selected.length} 项…')));

    DownloadBatchResult? result;
    try {
      final servers = await LocalStorageService().getSmbServers();
      final server = servers.firstWhere((s) => s.id == widget.albumId);
      // 图片按 Pictures/<来源相册名>、视频按 Movies/<来源相册名> 写入；
      // 视频走流式落盘，不再把整段视频读进内存（大文件会 OOM）。
      result = await DownloadService.downloadBatch(server, selected);
    } catch (_) {
      // 服务器配置缺失 / 连接异常：按整批失败处理。
      result = null;
    }

    if (mounted) {
      setState(() {
        _multiSelect = false;
        _selected.clear();
      });
    }
    messenger.showSnackBar(SnackBar(content: Text(_downloadMessage(result))));
  }

  /// 多选下载结果文案：成功时给出实际写入的相册目录，回退与系统限制均明示。
  String _downloadMessage(DownloadBatchResult? result) {
    if (result == null) return '下载失败，请检查 SMB 配置';
    final ok = result.successCount;
    final fail = result.failedCount;
    var message = fail == 0
        ? '已下载 $ok 项到 ${result.succeededAlbums.join('、')}'
        : '下载完成：成功 $ok，失败 $fail';
    if (result.hasLegacyPathIgnored) {
      message += '；当前系统（Android 9 及以下）不支持指定相册目录，部分文件在默认相册';
    } else if (result.hasFallback) {
      message += '；部分来源相册名不可用，已回退到默认目录';
    }
    return message;
  }

  // ---------------------------------------------------------------------------
  // 网格单元与公共部件
  // ---------------------------------------------------------------------------

  Widget _buildTile({
    required bool isRemote,
    required MediaItem item,
    required bool selected,
    required bool multiSelect,
    Widget? badge,
    bool coverBorder = false,
    required VoidCallback onTap,
    VoidCallback? onLongPress,
  }) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (isRemote)
              _RemoteImage(serverId: widget.albumId, item: item)
            else
              LocalMediaThumb(item: item, showPlayIcon: false),
            if (item.isVideo)
              Positioned(
                left: 5,
                bottom: 5,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(3, 1, 5, 1),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: const Icon(Icons.play_arrow_rounded,
                      size: 14, color: Colors.white),
                ),
              ),
            // 设封面场景：选中瓦片加蓝色描边。
            if (coverBorder && selected)
              Positioned.fill(
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                          color: GalleryPreviewColors.accent, width: 3),
                    ),
                  ),
                ),
              ),
            if (badge != null) Positioned(right: 4, top: 4, child: badge),
            if (multiSelect) _selectionOverlay(selected),
          ],
        ),
      ),
    );
  }

  Widget _selectionOverlay(bool selected) {
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(
          children: [
            if (selected)
              Positioned.fill(
                child: Container(color: Colors.black.withValues(alpha: 0.24)),
              ),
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

  Widget _uploadBadge() => Container(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.42),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Text(
          '上传中',
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w500,
            height: 1.1,
            color: Colors.white,
          ),
        ),
      );

  Widget _buildCoverFab() {
    return FloatingActionButton.extended(
      onPressed: () async {
        if (widget.albumPath == null) return;
        try {
          final smbService = SmbService();
          final coverPath = widget.albumPath!.isEmpty
              ? _selectedPhotoName!
              : '${widget.albumPath}/$_selectedPhotoName!';
          await smbService.setCustomCover(
            widget.albumId,
            widget.albumPath!,
            coverPath,
          );
          if (mounted) {
            Navigator.pop(context, coverPath);
          }
        } catch (e) {
          debugPrint('[smb] 设置封面失败：$e');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('设置失败，请稍后重试')),
            );
          }
        }
      },
      backgroundColor: GalleryPreviewColors.accent,
      foregroundColor: Colors.white,
      icon: const Icon(Icons.check_rounded),
      label: const Text('设为封面',
          style: TextStyle(fontWeight: FontWeight.w600)),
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
    return Map.fromEntries(
      map.entries.toList()..sort((a, b) => b.key.compareTo(a.key)),
    );
  }

  String _formatDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    if (date == today) return '今天';
    if (date == yesterday) return '昨天';
    // 今年只显示「M月d日」；去年及更早必须带年份，否则 2025 年的照片
    // 会被误认为今年拍的（如只显示「8月23日」）。
    if (date.year != now.year) {
      return DateFormat('yyyy年M月d日').format(date);
    }
    return DateFormat('M月d日').format(date);
  }

  /// 远程相册首次进入需全量探测 EXIF 拍摄时间（大相册耗时较久），
  /// 用带百分比的进度条替代单纯转圈，让用户明确知道还要等多久。
  Widget _buildScanProgress(SmbScanProgress progress) {
    final hasTotal = progress.total > 0;
    final percent = (progress.fraction * 100).round();
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              hasTotal ? '正在读取拍摄时间' : '正在加载',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: GalleryPreviewColors.textPrimary,
              ),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: hasTotal ? progress.fraction : null,
                minHeight: 6,
                backgroundColor: GalleryPreviewColors.fill,
                valueColor: const AlwaysStoppedAnimation<Color>(
                    GalleryPreviewColors.accent),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              hasTotal ? '$percent%  ·  ${progress.done}/${progress.total}' : '',
              style: GalleryPreviewText.secondary,
            ),
          ],
        ),
      ),
    );
  }
}

const SystemUiOverlayStyle _gridOverlayStyle = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.transparent,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarDividerColor: Colors.transparent,
  systemNavigationBarContrastEnforced: false,
  systemStatusBarContrastEnforced: false,
);

class _SheetActionRow extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _SheetActionRow({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
        child: Text(label, style: GalleryPreviewText.rowTitle),
      ),
    );
  }
}

/// 日期分组头：左对齐日期文本，多选时右侧带「全选」胶囊（对齐小米相册）。
class _GroupHeader extends StatelessWidget {
  final String text;
  final bool multiSelect;
  final bool allSelected;
  final VoidCallback? onToggleAll;

  const _GroupHeader({
    required this.text,
    required this.multiSelect,
    this.allSelected = false,
    this.onToggleAll,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 16, 8),
      child: Row(
        children: [
          Text(
            text,
            style: GalleryPreviewText.dateHeader,
          ),
          const Spacer(),
          if (multiSelect)
            GestureDetector(
              onTap: onToggleAll,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: GalleryPreviewColors.fill,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  allSelected ? '取消' : '全选',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: GalleryPreviewColors.accent,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 单个选中操作。
class _SelectionAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _SelectionAction(this.icon, this.label, this.onTap);
}

/// 多选底部操作栏：图标在上、文字在下（对齐小米相册）。
class _SelectionActionBar extends StatelessWidget {
  final List<_SelectionAction> actions;

  const _SelectionActionBar({required this.actions});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: GalleryPreviewColors.surface,
        border: Border(top: BorderSide(color: GalleryPreviewColors.divider)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final action in actions)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: action.onTap,
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(action.icon,
                            size: 25,
                            color: GalleryPreviewColors.textPrimary),
                        const SizedBox(height: 4),
                        Text(
                          action.label,
                          style: GalleryPreviewText.glassLabel.copyWith(
                            color: GalleryPreviewColors.textPrimary,
                          ),
                        ),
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
}

class _RemoteImage extends StatefulWidget {
  final String serverId;
  final MediaItem item;

  const _RemoteImage({
    required this.serverId,
    required this.item,
  });

  @override
  State<_RemoteImage> createState() => _RemoteImageState();
}

class _RemoteImageState extends State<_RemoteImage> {
  Uint8List? _imageData;
  bool _loading = true;
  static final _loadingController = _ImageLoadingController();

  /// 当前瓦片的请求令牌：瓦片销毁时置位，队列会跳过它。
  _ImageRequestToken? _requestToken;

  /// 队列满时请求可能被丢弃，这里在瓦片仍挂载时自动重试，避免留下裂图。
  Timer? _retryTimer;
  int _retryAttempt = 0;

  bool get _isVideo => widget.item.isVideo;

  @override
  void dispose() {
    _requestToken?.cancelled = true;
    _retryTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (_isVideo) {
      _initVideoThumb();
      return;
    }
    // 内存缓存命中时同步展示，避免列表滚动/重建时重复加载。
    final cached = SmbService.peekThumbnail(widget.serverId, widget.item.path);
    if (cached != null && cached.isNotEmpty) {
      _imageData = cached;
      _loading = false;
    } else {
      _load();
    }
  }

  /// 视频瓦片：优先用视频缩略图服务的缓存，否则在后台抽帧。
  void _initVideoThumb() {
    final service = VideoThumbnailService.instance;
    final peeked = service.peek(serverId: widget.serverId, item: widget.item);
    if (peeked != null) {
      _imageData = peeked;
      _loading = false;
    } else if (service.knows(serverId: widget.serverId, item: widget.item)) {
      // 之前抽帧失败过：直接显示固定占位，避免滚动时反复重试。
      _loading = false;
    } else {
      _loadVideoThumb();
    }
  }

  Future<void> _loadVideoThumb() async {
    try {
      final servers = await LocalStorageService().getSmbServers();
      final server =
          servers.firstWhere((s) => s.id == widget.serverId);
      final data = await VideoThumbnailService.instance
          .load(server: server, item: widget.item);
      if (mounted) {
        setState(() {
          _imageData = data;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _load() async {
    final token = _ImageRequestToken();
    _requestToken = token;
    try {
      final servers = await LocalStorageService().getSmbServers();
      final server = servers.firstWhere((s) => s.id == widget.serverId);
      final data = await _loadingController.loadImage(
        server,
        widget.item.path,
        token,
      );
      if (!mounted || token.cancelled) return;
      if (data.isEmpty && _retryAttempt < 2) {
        // 请求可能在队列已满时被丢弃；瓦片仍挂载就再试一次，而不是显示裂图。
        _retryAttempt++;
        _retryTimer?.cancel();
        _retryTimer = Timer(const Duration(milliseconds: 1200), () {
          if (mounted && !token.cancelled) _load();
        });
        return;
      }
      setState(() {
        _imageData = data;
        _loading = false;
      });
    } catch (_) {
      if (mounted && !token.cancelled) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isVideo) {
      if (_loading) {
        return Container(
          color: GalleryPreviewColors.fill,
          child: Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                color: GalleryPreviewColors.textSecondary
                    .withValues(alpha: 0.5),
                strokeWidth: 1.6,
              ),
            ),
          ),
        );
      }
      final thumb = _imageData;
      if (thumb == null) {
        return Container(
          color: GalleryPreviewColors.fill,
          alignment: Alignment.center,
          child: Icon(
            Icons.play_circle_outline_rounded,
            size: 36,
            color: GalleryPreviewColors.textSecondary.withValues(alpha: 0.7),
          ),
        );
      }
      return Image.memory(
        thumb,
        fit: BoxFit.cover,
        cacheWidth: 256,
        errorBuilder: (_, __, ___) => Container(
          color: GalleryPreviewColors.fill,
          child: Icon(Icons.videocam_outlined,
              color: GalleryPreviewColors.textSecondary.withValues(alpha: 0.6)),
        ),
      );
    }
    if (_loading) {
      return Container(
        color: GalleryPreviewColors.fill,
        child: const Center(
          child: CircularProgressIndicator(
            color: GalleryPreviewColors.accent,
            strokeWidth: 2,
          ),
        ),
      );
    }
    if (_imageData == null) {
      return Container(
        color: GalleryPreviewColors.fill,
        child: Icon(Icons.broken_image_outlined,
            color: GalleryPreviewColors.textSecondary.withValues(alpha: 0.6)),
      );
    }
    return Image.memory(
      _imageData!,
      fit: BoxFit.cover,
      cacheWidth: 256,
      errorBuilder: (_, __, ___) => Container(
        color: GalleryPreviewColors.fill,
        child: Icon(Icons.broken_image_outlined,
            color: GalleryPreviewColors.textSecondary.withValues(alpha: 0.6)),
      ),
    );
  }
}

class _ImageRequestToken {
  /// 瓦片销毁后置位，队列出队时直接跳过，不再发起 SMB 读取。
  bool cancelled = false;
}

class _ImageLoadingController {
  // SMB requests are expensive and scrolling quickly can otherwise queue work
  // for thousands of tiles that are no longer on screen.
  static const int maxConcurrent = 3;

  /// 队列上限按「约 10 行可见 + 预加载」估算，太小会误伤当前可见的瓦片。
  static const int maxPendingRequests = 48;
  int _activeRequests = 0;
  final Queue<_PendingImageRequest> _queue = Queue<_PendingImageRequest>();

  Future<Uint8List> loadImage(
    SmbConfig server,
    String remotePath,
    _ImageRequestToken token,
  ) async {
    _dropCancelled();
    if (token.cancelled) return Uint8List(0);

    if (_activeRequests < maxConcurrent) {
      _activeRequests++;
      try {
        return await _doLoadImage(server, remotePath);
      } finally {
        _activeRequests--;
        _processQueue();
      }
    } else {
      // Keep the queue bounded. Complete the oldest request with an empty
      // result so its widget can settle; the tile schedules a short retry
      // while it is still mounted.
      if (_queue.length >= maxPendingRequests) {
        final stale = _queue.removeAt(0);
        if (!stale.completer.isCompleted) {
          stale.completer.complete(Uint8List(0));
        }
      }
      final completer = Completer<Uint8List>();
      _queue.add(_PendingImageRequest(server, remotePath, completer, token));
      return completer.future;
    }
  }

  /// 丢弃已销毁瓦片的排队请求；对应的 future 以空结果结束，调用方不再使用。
  void _dropCancelled() {
    _queue.removeWhere((request) {
      if (!request.token.cancelled) return false;
      if (!request.completer.isCompleted) {
        request.completer.complete(Uint8List(0));
      }
      return true;
    });
  }

  Future<Uint8List> _doLoadImage(SmbConfig server, String remotePath) async {
    final smbService = SmbService();
    try {
      // 网格只需缩略图，避免下载整张原图。
      return await smbService.readThumbnail(server, remotePath);
    } catch (e) {
      debugPrint('[smb] thumbLoad FAIL path=$remotePath ${e.runtimeType} $e');
      return Uint8List(0);
    }
  }

  void _processQueue() {
    while (_activeRequests < maxConcurrent && _queue.isNotEmpty) {
      final request = _queue.removeAt(0);
      if (request.token.cancelled) {
        if (!request.completer.isCompleted) {
          request.completer.complete(Uint8List(0));
        }
        continue;
      }
      _activeRequests++;
      _doLoadImage(request.server, request.remotePath).then((data) {
        request.completer.complete(data);
      }).catchError((e) {
        request.completer.completeError(e);
      }).whenComplete(() {
        _activeRequests--;
        _processQueue();
      });
    }
  }
}

class _PendingImageRequest {
  final SmbConfig server;
  final String remotePath;
  final Completer<Uint8List> completer;
  final _ImageRequestToken token;

  _PendingImageRequest(this.server, this.remotePath, this.completer, this.token);
}

class Queue<E> {
  final List<E> _list = [];
  void add(E e) => _list.add(e);
  E removeAt(int index) => _list.removeAt(index);
  void removeWhere(bool Function(E) test) => _list.removeWhere(test);
  bool get isEmpty => _list.isEmpty;
  bool get isNotEmpty => _list.isNotEmpty;
  int get length => _list.length;
}
