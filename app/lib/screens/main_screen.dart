import 'dart:async';

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_preview/glass_kit.dart';
import '../design_preview/preview_menus.dart';
import '../design_preview/preview_theme.dart';
import '../models/models.dart';
import '../providers/album_provider.dart';
import '../providers/app_provider.dart';
import '../providers/photo_provider.dart';
import '../providers/smb_provider.dart';
import '../providers/transfer_provider.dart';
import '../widgets/animations.dart';
import '../widgets/keep_alive_wrapper.dart';
import 'albums_screen.dart';
import 'photos_screen.dart';
import 'settings_screen.dart';
import 'transfers_screen.dart';

/// 主界面：新版液态玻璃 UI（底部胶囊导航 + 玻璃弹出菜单 + 玻璃备份弹层）。
class MainScreen extends ConsumerStatefulWidget {
  const MainScreen({super.key});

  @override
  ConsumerState<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends ConsumerState<MainScreen> {
  final LayerBackdrop _backdrop = LayerBackdrop();
  late final PageController _pageController;

  /// 0 = 照片，1 = 相册，2 = 传输。
  int _tab = 0;

  bool _menuOpen = false;
  bool _selectMode = false;
  bool _backupSheetOpen = false;
  bool _backingUp = false;
  final Set<String> _selected = <String>{};

  /// 已核对（或已发起核对）的服务器，避免「启动」与「切换」两条路径重复触发。
  String? _reconciledServerId;

  void _reconcileCurrent() {
    final serverId = ref.read(effectiveServerIdProvider);
    if (serverId == null || serverId == _reconciledServerId) return;
    _reconciledServerId = serverId;
    ref.read(transfersProvider.notifier).reconcileWithServer(serverId);
  }

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    unawaited(FluidGlass.ensureInitialized());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reconcileCurrent();
    });
  }

  @override
  void dispose() {
    _pageController.dispose();
    _backdrop.dispose();
    super.dispose();
  }

  void _switchTab(int index) {
    if (_menuOpen) setState(() => _menuOpen = false);
    if (_tab != index) setState(() => _tab = index);
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _handlePageChanged(int index) {
    if (_tab == index && !_menuOpen) return;
    setState(() {
      _tab = index;
      _menuOpen = false;
    });
  }

  void _enterSelect(String id) {
    setState(() {
      _selectMode = true;
      _menuOpen = false;
      _backupSheetOpen = false;
      _selected
        ..clear()
        ..add(id);
    });
  }

  void _toggleSelect(String id) {
    setState(() {
      if (_selected.contains(id)) {
        _selected.remove(id);
      } else {
        _selected.add(id);
      }
      if (_selected.isEmpty) {
        _selectMode = false;
        _backupSheetOpen = false;
      }
    });
  }

  void _exitSelect() {
    setState(() {
      _selectMode = false;
      _backupSheetOpen = false;
      _backingUp = false;
      _selected.clear();
    });
  }

  void _toggleSelectAll() {
    final photos = ref.read(localPhotosProvider).valueOrNull ?? const [];
    if (photos.isEmpty) return;
    final allIds = photos.map((p) => p.id).toSet();
    final allSelected = _selected.length == allIds.length &&
        allIds.every(_selected.contains);
    setState(() {
      if (allSelected) {
        _selected.clear();
        _selectMode = false;
        _backupSheetOpen = false;
      } else {
        _selected
          ..clear()
          ..addAll(allIds);
      }
    });
  }

  void _openBackupSheet() {
    if (_selected.isEmpty) return;
    final servers = ref.read(smbServersProvider).valueOrNull ?? const [];
    if (servers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先添加 SMB 服务器')),
      );
      return;
    }
    setState(() => _backupSheetOpen = true);
  }

  String _backupResultMessage(BackupResult result) {
    if (result.allAlreadyBackedUp) {
      return '所选照片均已在服务器上，无需重复备份（${result.skippedCount} 项）';
    }
    if (result.successCount == 0 &&
        result.failedCount == 0 &&
        result.conflictSkippedCount > 0) {
      return '${result.conflictSkippedCount} 项同名冲突未备份（详见传输列表）';
    }
    if (result.successCount == 0 && result.failedCount == 0) {
      return '所选照片均在上传中，已跳过';
    }
    if (result.allSucceeded) {
      return [
        '已加入备份队列 ${result.successCount} 项',
        if (result.skippedCount > 0) '${result.skippedCount} 项已备份跳过',
        if (result.conflictSkippedCount > 0)
          '${result.conflictSkippedCount} 项冲突未备份',
      ].join('，');
    }
    if (result.allFailed) {
      return '备份失败，请检查 SMB 配置或后端连接';
    }
    return '部分备份已加入队列：${[
      '成功 ${result.successCount}',
      '失败 ${result.failedCount}',
      if (result.skippedCount > 0) '跳过 ${result.skippedCount}',
      if (result.conflictSkippedCount > 0)
        '冲突未备份 ${result.conflictSkippedCount}',
    ].join('，')}';
  }

  Future<void> _startBackup(String serverName) async {
    if (_backingUp) return;
    final servers = ref.read(smbServersProvider).valueOrNull ?? const [];
    if (servers.isEmpty) {
      setState(() => _backupSheetOpen = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先添加 SMB 服务器')),
      );
      return;
    }
    final server = servers.firstWhere(
      (s) => s.name == serverName,
      orElse: () => servers.first,
    );
    final photos = ref.read(localPhotosProvider).valueOrNull ?? const [];
    final paths = photos
        .where((p) => _selected.contains(p.id) && p.path.isNotEmpty)
        .map((p) => p.path)
        .toList();
    if (paths.isEmpty) {
      setState(() => _backupSheetOpen = false);
      return;
    }
    setState(() => _backingUp = true);
    // 任务真正入队后立即收起弹层，让用户能马上切到传输页看到新任务；
    // 后续上传进度由传输队列展示，不再让弹层一直转圈等到整批上传结束。
    var queuedNotified = false;
    try {
      final result = await ref.read(transfersProvider.notifier).backupPhotos(
            server.id,
            paths,
            onQueued: (queued) {
              if (!mounted || queued <= 0) return;
              queuedNotified = true;
              setState(() {
                _backingUp = false;
                _backupSheetOpen = false;
                _selectMode = false;
                _selected.clear();
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  duration: const Duration(seconds: 2),
                  content: Text('已加入备份队列 $queued 项，正在上传'),
                ),
              );
            },
          );
      unawaited(ref.read(defaultServerProvider.notifier).select(server.id));
      if (!mounted || queuedNotified) return;
      setState(() {
        _backingUp = false;
        _backupSheetOpen = false;
        _selectMode = false;
        _selected.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_backupResultMessage(result))),
      );
    } catch (e) {
      debugPrint('[backup] 备份失败：$e');
      if (!mounted) return;
      setState(() => _backingUp = false);
      if (queuedNotified) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('备份失败，请检查 SMB 配置或后端连接')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(mediaWatcherProvider);
    ref.listen(effectiveServerIdProvider, (prev, next) {
      if (next != null && next != prev) _reconcileCurrent();
    });

    final pendingCount = ref.watch(unsyncedCountProvider);
    final servers =
        ref.watch(smbServersProvider).valueOrNull ?? const <SmbConfig>[];
    final activeServerId = ref.watch(effectiveServerIdProvider);
    final activeServer = servers.isEmpty
        ? null
        : servers.firstWhere(
            (s) => s.id == activeServerId,
            orElse: () => servers.first,
          );
    final photos = ref.watch(localPhotosProvider).valueOrNull ?? const [];
    final allLoadedSelected = photos.isNotEmpty &&
        photos.length == _selected.length &&
        photos.every((p) => _selected.contains(p.id));

    final topSafe = MediaQuery.of(context).padding.top;
    final bottomSafe = MediaQuery.of(context).padding.bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        systemStatusBarContrastEnforced: false,
      ),
      child: Scaffold(
        backgroundColor: GalleryPreviewColors.background,
        body: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: BackdropLayer(
                backdrop: _backdrop,
                child: PageView(
                  controller: _pageController,
                  onPageChanged: _handlePageChanged,
                  physics: _selectMode
                      ? const NeverScrollableScrollPhysics()
                      : const PageScrollPhysics(),
                  children: [
                    KeepAliveWrapper(
                      child: PhotosScreen(
                        selectMode: _selectMode,
                        selectedIds: _selected,
                        onToggleSelect: _toggleSelect,
                        onLongPressItem: _enterSelect,
                      ),
                    ),
                    const KeepAliveWrapper(child: AlbumsScreen()),
                    const KeepAliveWrapper(child: TransfersScreen()),
                  ],
                ),
              ),
            ),

            // 右上角工具按钮。
            Positioned(
              top: topSafe + 4,
              right: 8,
              child: Row(
                children: _selectMode
                    ? [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _toggleSelectAll,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 10),
                            child: Text(
                              allLoadedSelected ? '取消全选' : '全选',
                              style: const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w600,
                                color: GalleryPreviewColors.accent,
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _exitSelect,
                          icon: const Icon(Icons.close_rounded,
                              size: 26,
                              color: GalleryPreviewColors.textPrimary),
                        ),
                      ]
                    : [
                        IconButton(
                          onPressed: () =>
                              setState(() => _menuOpen = !_menuOpen),
                          icon: const Icon(Icons.more_vert_rounded,
                              size: 25,
                              color: GalleryPreviewColors.textPrimary),
                        ),
                      ],
              ),
            ),

            // 更多菜单（液态玻璃）。
            if (_menuOpen)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _menuOpen = false),
                  child: ColoredBox(
                    color: Colors.transparent,
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Padding(
                        padding: EdgeInsets.only(top: topSafe + 52, right: 12),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 180),
                          switchInCurve: Curves.easeOutCubic,
                          transitionBuilder: (child, animation) =>
                              FadeTransition(
                            opacity: animation,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.92, end: 1)
                                  .animate(animation),
                              alignment: Alignment.topRight,
                              child: child,
                            ),
                          ),
                          child: MoreOptionsMenu(
                            key: const ValueKey('more'),
                            backdrop: _backdrop,
                            onClose: () => setState(() => _menuOpen = false),
                            onSettings: () {
                              setState(() => _menuOpen = false);
                              Navigator.push(
                                context,
                                PageSlideTransition(
                                    child: const SettingsScreen()),
                              );
                            },
                            onRefreshPhotos: () {
                              setState(() => _menuOpen = false);
                              ref.read(localPhotosProvider.notifier).load();
                            },
                            onRefreshAlbums: () {
                              setState(() => _menuOpen = false);
                              ref.read(localLibraryProvider.notifier).load();
                            },
                            onRefreshSmb: () {
                              setState(() => _menuOpen = false);
                              ref.invalidate(allSmbAlbumsProvider);
                              ref.invalidate(smbServersProvider);
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

            // 底部玻璃导航 / 多选操作栏。
            if (_selectMode)
              Positioned(
                left: 18,
                right: 18,
                bottom: 24 + bottomSafe,
                child: GalleryGlassToolbar(
                  backdrop: _backdrop,
                  items: [
                    (
                      Icons.cloud_upload_outlined,
                      '备份 ${_selected.length}',
                      _openBackupSheet,
                    ),
                    (Icons.clear_all_rounded, '清除选择', _exitSelect),
                  ],
                ),
              )
            else
              Positioned(
                left: 0,
                right: 0,
                bottom: 26 + bottomSafe,
                child: Center(
                  child: _buildBottomNav(
                    pendingCount > 0 ? '传输 $pendingCount' : '传输',
                  ),
                ),
              ),

            // 备份弹层：选择 SMB 服务器。
            if (_backupSheetOpen)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _backingUp
                      ? null
                      : () => setState(() => _backupSheetOpen = false),
                  child: ColoredBox(
                    color: Colors.transparent,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomSafe),
                        child: BackupSheet(
                          backdrop: _backdrop,
                          count: _selected.length,
                          servers: [for (final s in servers) s.name],
                          initialServer: activeServer?.name,
                          busy: _backingUp,
                          onStart: _startBackup,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomNav(String transfersLabel) {
    return GalleryGlassCapsule(
      backdrop: _backdrop,
      width: 321,
      height: 64,
      child: Stack(
        children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            // 选中内胶囊与底部外胶囊同高、同圆角（32），左右各占 1/3；
            // 首尾选中时外轮廓与外胶囊边界完全重合。
            left: _tab * 107,
            top: 0,
            width: 107,
            height: 64,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(32),
              ),
            ),
          ),
          Row(
            children: [
              _navTab(0, Icons.photo_outlined, '照片'),
              _navTab(1, Icons.album_outlined, '相册'),
              _navTab(2, Icons.sync_rounded, transfersLabel),
            ],
          ),
        ],
      ),
    );
  }

  Widget _navTab(int index, IconData icon, String label) {
    final active = _tab == index;
    return SizedBox(
      width: 107,
      height: 64,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _switchTab(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 25,
                color: GalleryPreviewColors.textPrimary
                    .withValues(alpha: active ? 1 : 0.55)),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GalleryPreviewText.glassLabel.copyWith(
                  color: GalleryPreviewColors.textPrimary
                      .withValues(alpha: active ? 1 : 0.55),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
