import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'glass_kit.dart';
import 'preview_data.dart';
import 'preview_menus.dart';
import 'preview_theme.dart';

/// 「照片查看页」设计稿：顶部日期 / 时间 + 大图 + 底部液态玻璃工具栏。
class PreviewViewerScreen extends StatefulWidget {
  const PreviewViewerScreen({super.key, required this.photo});

  final PreviewPhoto photo;

  @override
  State<PreviewViewerScreen> createState() => _PreviewViewerScreenState();
}

class _PreviewViewerScreenState extends State<PreviewViewerScreen> {
  final LayerBackdrop _backdrop = LayerBackdrop();

  bool _moreOpen = false;
  bool _detailsOpen = false;

  @override
  void dispose() {
    _backdrop.dispose();
    super.dispose();
  }

  void _backupToSmb() {
    setState(() => _moreOpen = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('已加入备份队列 · 家庭 NAS'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottomSafe = MediaQuery.of(context).padding.bottom;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        body: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: BackdropLayer(
                backdrop: _backdrop,
                child: Column(
                  children: [
                    SizedBox(height: MediaQuery.of(context).padding.top + 8),
                    _topBar(context),
                    Expanded(
                      child: Center(
                        child: AspectRatio(
                          aspectRatio: 3 / 2,
                          child: DecoratedBox(
                            decoration:
                                BoxDecoration(gradient: widget.photo.gradient),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: 120 + bottomSafe),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 20,
              right: 20,
              bottom: 28 + bottomSafe,
              child: GalleryGlassToolbar(
                backdrop: _backdrop,
                items: [
                  (Icons.ios_share_outlined, '发送', () {}),
                  (Icons.delete_outline_rounded, '删除', () {}),
                  (
                    Icons.more_horiz_rounded,
                    '更多',
                    () => setState(() {
                      _moreOpen = !_moreOpen;
                      _detailsOpen = false;
                    }),
                  ),
                ],
              ),
            ),
            if (_moreOpen)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _moreOpen = false),
                  child: ColoredBox(
                    color: Colors.transparent,
                    child: Align(
                      alignment: Alignment.bottomRight,
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: 20,
                          bottom: 28 + bottomSafe + 74 + 12,
                        ),
                        child: ViewerMoreMenu(
                          backdrop: _backdrop,
                          onBackupSmb: _backupToSmb,
                          onDetails: () => setState(() {
                            _moreOpen = false;
                            _detailsOpen = true;
                          }),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_detailsOpen)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _detailsOpen = false),
                  child: ColoredBox(
                    color: Colors.transparent,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 20 + bottomSafe),
                        child: _detailsSheet(),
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

  Widget _topBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_ios_new_rounded,
                size: 22, color: GalleryPreviewColors.textPrimary),
          ),
          const SizedBox(width: 4),
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('2026年12月16日',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: GalleryPreviewColors.textPrimary)),
              SizedBox(height: 2),
              Text('01:10', style: GalleryPreviewText.secondary),
            ],
          ),
        ],
      ),
    );
  }

  /// 详情弹层：拍摄时间 / 文件信息 / 路径（对应真实 EXIF 详情页）。
  Widget _detailsSheet() {
    const rows = <(String, String)>[
      ('拍摄时间', '2026年12月16日 01:10'),
      ('文件名', 'IMG_20261216_011003.jpg'),
      ('大小', '4.6 MB'),
      ('分辨率', '4096 × 3072'),
      ('路径', '内部存储/DCIM/Camera'),
    ];
    return GalleryGlassPanel(
      backdrop: _backdrop,
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '详情',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: GalleryPreviewColors.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            for (final (label, value) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    SizedBox(
                      width: 76,
                      child: Text(label, style: GalleryPreviewText.secondary),
                    ),
                    Expanded(
                      child: Text(
                        value,
                        textAlign: TextAlign.right,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                          color: GalleryPreviewColors.textPrimary,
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
