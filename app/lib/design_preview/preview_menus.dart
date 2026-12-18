import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';

import 'glass_kit.dart';
import 'preview_data.dart';
import 'preview_theme.dart';

/// 「更多选项」菜单：设置 / 刷新照片 / 刷新相册 / 刷新 SMB。
class MoreOptionsMenu extends StatelessWidget {
  const MoreOptionsMenu({
    super.key,
    required this.backdrop,
    required this.onClose,
    this.onSettings,
    this.onRefreshPhotos,
    this.onRefreshAlbums,
    this.onRefreshSmb,
  });

  final LayerBackdrop backdrop;
  final VoidCallback onClose;
  final VoidCallback? onSettings;
  final VoidCallback? onRefreshPhotos;
  final VoidCallback? onRefreshAlbums;
  final VoidCallback? onRefreshSmb;

  @override
  Widget build(BuildContext context) {
    return _MenuFrame(
      width: 200,
      backdrop: backdrop,
      children: [
        _MenuRow(title: '设置', onTap: onSettings ?? onClose),
        _MenuRow(title: '刷新照片', onTap: onRefreshPhotos ?? onClose),
        _MenuRow(title: '刷新相册', onTap: onRefreshAlbums ?? onClose),
        _MenuRow(title: '刷新 SMB', onTap: onRefreshSmb ?? onClose),
      ],
    );
  }
}

/// 查看页「更多」菜单：备份到 SMB / 详情。
class ViewerMoreMenu extends StatelessWidget {
  const ViewerMoreMenu({
    super.key,
    required this.backdrop,
    this.onBackupSmb,
    required this.onDetails,
  });

  final LayerBackdrop backdrop;
  final VoidCallback? onBackupSmb;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    return _MenuFrame(
      width: 190,
      backdrop: backdrop,
      children: [
        if (onBackupSmb != null)
          _MenuRow(title: '备份到 SMB', onTap: onBackupSmb!),
        _MenuRow(title: '详情', onTap: onDetails),
      ],
    );
  }
}

/// 多选「备份」后的选择服务器弹层。
class BackupSheet extends StatefulWidget {
  const BackupSheet({
    super.key,
    required this.backdrop,
    required this.count,
    required this.onStart,
    this.servers,
    this.initialServer,
    this.busy = false,
  });

  final LayerBackdrop backdrop;
  final int count;
  final ValueChanged<String> onStart;
  final List<String>? servers;
  final String? initialServer;
  final bool busy;

  @override
  State<BackupSheet> createState() => _BackupSheetState();
}

class _BackupSheetState extends State<BackupSheet> {
  late String _server;

  List<String> get _servers => widget.servers ?? previewSmbServers;

  @override
  void initState() {
    super.initState();
    _server = _resolveInitial();
  }

  @override
  void didUpdateWidget(covariant BackupSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_servers.contains(_server) && _servers.isNotEmpty) {
      _server = _servers.first;
    }
  }

  String _resolveInitial() {
    final initial = widget.initialServer;
    if (initial != null && _servers.contains(initial)) return initial;
    return _servers.isEmpty ? '' : _servers.first;
  }

  @override
  Widget build(BuildContext context) {
    return GalleryGlassPanel(
      backdrop: widget.backdrop,
      width: double.infinity,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '备份到 SMB',
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                color: GalleryPreviewColors.textPrimary,
              ),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final server in _servers)
                  GestureDetector(
                    onTap: () {
                      if (widget.busy) return;
                      setState(() => _server = server);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 9),
                      decoration: BoxDecoration(
                        color: _server == server
                            ? GalleryPreviewColors.accent
                            : GalleryPreviewColors.fill,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(
                        server,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: _server == server
                              ? Colors.white
                              : GalleryPreviewColors.textPrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            const Text(
              '将按手机相册名称在 SMB 上创建同名文件夹',
              style: GalleryPreviewText.secondary,
            ),
            const SizedBox(height: 4),
            Text('共 ${widget.count} 项', style: GalleryPreviewText.secondary),
            const SizedBox(height: 18),
            GestureDetector(
              onTap: widget.busy || _server.isEmpty
                  ? null
                  : () => widget.onStart(_server),
              child: Container(
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: GalleryPreviewColors.accent
                      .withValues(alpha: widget.busy ? 0.7 : 1),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: widget.busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text(
                        '开始备份',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuFrame extends StatelessWidget {
  const _MenuFrame({
    required this.backdrop,
    required this.width,
    required this.children,
  });

  final LayerBackdrop backdrop;
  final double width;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return GalleryGlassPanel(
      backdrop: backdrop,
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          ...children,
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.title, required this.onTap});

  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        child: Row(
          children: [
            Expanded(child: Text(title, style: GalleryPreviewText.rowTitle)),
          ],
        ),
      ),
    );
  }
}
