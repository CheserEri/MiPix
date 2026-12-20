import 'dart:async';

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/keep_alive_wrapper.dart';
import 'glass_kit.dart';
import 'preview_albums_tab.dart';
import 'preview_data.dart';
import 'preview_menus.dart';
import 'preview_photos_tab.dart';
import 'preview_theme.dart';
import 'preview_transfers_tab.dart';
import 'preview_viewer_screen.dart';

/// 新版 UI 设计预览（对齐 MiPix 真实业务：照片 / 相册 / 传输）。
///
/// 悬浮组件使用 Kyant0/AndroidLiquidGlass 的 Flutter 移植（fluid_glass）
/// 实现液态玻璃：底部胶囊导航、玻璃弹出菜单、备份弹层、查看页 / 多选工具栏。
class GalleryPreviewScreen extends StatefulWidget {
  const GalleryPreviewScreen({super.key});

  @override
  State<GalleryPreviewScreen> createState() => _GalleryPreviewScreenState();
}

class _GalleryPreviewScreenState extends State<GalleryPreviewScreen> {
  final LayerBackdrop _backdrop = LayerBackdrop();
  late final PageController _pageController;

  /// 0 = 照片，1 = 相册，2 = 传输。
  int _tab = 0;

  bool _menuOpen = false;
  bool _selectMode = false;
  bool _backupSheetOpen = false;
  final Set<int> _selected = <int>{};

  int get _totalPhotos =>
      previewGroups.fold<int>(0, (sum, group) => sum + group.photos.length);

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    // 预热液态玻璃着色器，避免首帧未折射。
    unawaited(FluidGlass.ensureInitialized());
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

  void _openViewer(PreviewPhoto photo) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PreviewViewerScreen(photo: photo),
      ),
    );
  }

  PreviewPhoto _photoAt(int index) {
    var next = 0;
    for (final group in previewGroups) {
      if (index < next + group.photos.length) {
        return group.photos[index - next];
      }
      next += group.photos.length;
    }
    return previewGroups.first.photos.first;
  }

  void _enterSelect(int index) {
    setState(() {
      _selectMode = true;
      _menuOpen = false;
      _backupSheetOpen = false;
      _selected
        ..clear()
        ..add(index);
    });
  }

  void _exitSelect() {
    setState(() {
      _selectMode = false;
      _backupSheetOpen = false;
      _selected.clear();
    });
  }

  void _toggleSelectAll() {
    setState(() {
      if (_selected.length == _totalPhotos) {
        _selectMode = false;
        _selected.clear();
      } else {
        _selected
          ..clear()
          ..addAll(List<int>.generate(_totalPhotos, (i) => i));
      }
    });
  }

  void _startBackup(String server) {
    final count = _selected.length;
    setState(() {
      _backupSheetOpen = false;
      _selectMode = false;
      _selected.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('已开始备份 $count 项到 $server'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final topSafe = MediaQuery.of(context).padding.top;
    final bottomSafe = MediaQuery.of(context).padding.bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: GalleryPreviewColors.background,
        body: Stack(
          clipBehavior: Clip.none,
          children: [
            // 被玻璃折射的页面内容。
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
                      child: PreviewPhotosTab(
                        selectMode: _selectMode,
                        selectedIndexes: _selected,
                        onToggleSelect: (index) => setState(() {
                          _selected.contains(index)
                              ? _selected.remove(index)
                              : _selected.add(index);
                          if (_selected.isEmpty) {
                            _selectMode = false;
                          }
                        }),
                        onLongPressItem: _enterSelect,
                        onOpenItem: (index) => _openViewer(_photoAt(index)),
                      ),
                    ),
                    const KeepAliveWrapper(child: PreviewAlbumsTab()),
                    const KeepAliveWrapper(child: PreviewTransfersTab()),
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
                              _selected.length == _totalPhotos ? '取消全选' : '全选',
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

            // 弹层（液态玻璃菜单）。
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
                        padding: EdgeInsets.only(
                            top: topSafe + 52, right: 12),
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
                      () => setState(() => _backupSheetOpen = true),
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
                child: Center(child: _buildBottomNav()),
              ),

            // 备份弹层：选择 SMB 服务器。
            if (_backupSheetOpen)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _backupSheetOpen = false),
                  child: ColoredBox(
                    color: Colors.transparent,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomSafe),
                        child: BackupSheet(
                          backdrop: _backdrop,
                          count: _selected.length,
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

  /// 底部胶囊导航：照片 / 相册 / 传输 三个标签 + 滑动切换的选中底块。
  Widget _buildBottomNav() {
    return GalleryGlassCapsule(
      backdrop: _backdrop,
      width: 321,
      height: 64,
      child: Stack(
        children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            // 内层选中块与外层胶囊四周均留 7 的内距，圆角 25 = 外圆角 32 - 7，
            // 内外圆弧同心对应。
            left: 7 + _tab * 107,
            top: 7,
            width: 93,
            height: 50,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(25),
              ),
            ),
          ),
          Row(
            children: [
              _navTab(0, Icons.photo_outlined, '照片'),
              _navTab(1, Icons.album_outlined, '相册'),
              _navTab(2, Icons.sync_rounded, '传输 $previewUnsyncedCount'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _navTab(int index, IconData icon, String label) {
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
                    .withValues(alpha: _tab == index ? 1 : 0.55)),
            const SizedBox(height: 3),
            Text(
              label,
              style: GalleryPreviewText.glassLabel.copyWith(
                color: GalleryPreviewColors.textPrimary
                    .withValues(alpha: _tab == index ? 1 : 0.55),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
