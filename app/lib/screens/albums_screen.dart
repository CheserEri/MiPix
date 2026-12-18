import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_preview/preview_theme.dart';
import '../models/models.dart';
import '../providers/album_provider.dart';
import '../providers/photo_provider.dart';
import '../providers/smb_provider.dart';
import '../providers/transfer_provider.dart';
import '../services/photo_service.dart';
import '../widgets/animations.dart';
import '../widgets/gallery_server_picker.dart';
import '../widgets/smb_image_widget.dart';
import '../widgets/thumb_image.dart';
import 'photo_grid_screen.dart';
import 'settings_screen.dart';

/// 「相册」标签页（新版液态玻璃 UI）：系统相册 / 我的相册 / 更多相册 / SMB 相册。
class AlbumsScreen extends ConsumerStatefulWidget {
  const AlbumsScreen({super.key});

  @override
  ConsumerState<AlbumsScreen> createState() => _AlbumsScreenState();
}

class _AlbumsScreenState extends ConsumerState<AlbumsScreen>
    with AutomaticKeepAliveClientMixin {
  bool _refreshingSmb = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(localLibraryProvider.notifier).load();
    });
  }

  Future<void> _refreshSmb() async {
    if (_refreshingSmb) return;
    setState(() => _refreshingSmb = true);
    try {
      final servers = ref.read(smbServersProvider).valueOrNull ?? const [];
      await rescanSmbAlbums(servers);
      if (!mounted) return;
      ref.invalidate(allSmbAlbumsProvider);
    } finally {
      if (mounted) setState(() => _refreshingSmb = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    ref.listen(mediaChangeTickProvider, (_, __) {
      ref.read(localLibraryProvider.notifier).load();
    });

    final localLibrary = ref.watch(localLibraryProvider);
    final smbServers =
        ref.watch(smbServersProvider).valueOrNull ?? const <SmbConfig>[];
    final activeServerId = ref.watch(effectiveServerIdProvider);
    final activeId = activeServerId ??
        (smbServers.isEmpty ? '' : smbServers.first.id);
    final activeServer = smbServers.isEmpty
        ? null
        : smbServers.firstWhere(
            (s) => s.id == activeId,
            orElse: () => smbServers.first,
          );

    final topInset = MediaQuery.of(context).padding.top + 60;
    final bottomInset = 150 + MediaQuery.of(context).padding.bottom;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(0, topInset, 0, bottomInset),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
          child: Text('相册', style: GalleryPreviewText.largeTitle),
        ),
        ..._buildLocalLibrary(localLibrary),
        _smbHeader(smbServers, activeServer, activeId),
        ..._buildSmbAlbums(smbServers, activeId),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Center(
            child: Text(
              smbServers.isEmpty ? '配置 SMB 服务器后展示远端相册' : '长按 SMB 相册可设置自定义封面',
              style: const TextStyle(
                fontSize: 12,
                color: GalleryPreviewColors.textTertiary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _buildLocalLibrary(AsyncValue<LocalLibrary> localLibrary) {
    return localLibrary.when(
      loading: () => [
        const SizedBox(
          height: 180,
          child: Center(
            child: CircularProgressIndicator(color: GalleryPreviewColors.accent),
          ),
        ),
      ],
      error: (err, _) => [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Center(
            child: Text('加载失败: $err', style: GalleryPreviewText.secondary),
          ),
        ),
      ],
      data: (library) {
        if (!library.canRead) {
          return [
            _LibraryState(
              icon: Icons.lock_outline_rounded,
              title: '需要相册访问权限',
              subtitle: library.access == LocalAccess.restricted
                  ? '系统限制了本应用读取相册，请在系统设置中为 米影相册 开启"存储/照片"权限。'
                  : '米影相册 需要相册权限才能显示本地相册，请前往系统设置为 米影相册 开启权限。',
              actions: [
                _GlassActionButton(
                  label: '打开设置',
                  primary: true,
                  onTap: () => PhotoService.openSettings(),
                ),
                const SizedBox(width: 12),
                _GlassActionButton(
                  label: '重新检测',
                  onTap: () => ref.read(localLibraryProvider.notifier).load(),
                ),
              ],
            ),
          ];
        }
        if (library.blank) {
          return [
            _LibraryState(
              icon: Icons.visibility_off_outlined,
              title: '读不到任何照片',
              subtitle:
                  '已获得权限但仍读不到照片。MIUI 可能授予了"空白权限"，请在系统设置中先关闭再重新开启 米影相册 的存储/照片权限，然后重试。',
              actions: [
                _GlassActionButton(
                  label: '打开设置',
                  primary: true,
                  onTap: () => PhotoService.openSettings(),
                ),
                const SizedBox(width: 12),
                _GlassActionButton(
                  label: '重新检测',
                  onTap: () => ref.read(localLibraryProvider.notifier).load(),
                ),
              ],
            ),
          ];
        }
        if (library.view.isEmpty) {
          return [
            const _LibraryState(
              icon: Icons.photo_library_outlined,
              title: '暂无本地相册',
              subtitle: '设备上还没有可显示的图片或视频',
            ),
          ];
        }
        return [
          ..._albumSection('系统相册', library.view.system),
          ..._albumSection('我的相册', library.view.mine),
          ..._albumSection('更多相册', library.view.more),
        ];
      },
    );
  }

  List<Widget> _albumSection(String title, List<Album> albums) {
    if (albums.isEmpty) return const [];
    return [
      _sectionHeader(title),
      _albumCovers(albums, onTap: _openAlbum),
    ];
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
      child: Text(title, style: GalleryPreviewText.sectionTitle),
    );
  }

  Widget _smbHeader(
    List<SmbConfig> servers,
    SmbConfig? activeServer,
    String activeId,
  ) {
    final serverLabel = activeServer?.name ?? '添加服务器';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 16, 12),
      child: Row(
        children: [
          const Text('SMB 相册', style: GalleryPreviewText.sectionTitle),
          const Spacer(),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 150),
            child: GestureDetector(
              onTap: servers.isEmpty
                  ? () => Navigator.push(
                        context,
                        PageSlideTransition(child: const SettingsScreen()),
                      )
                  : () => showGalleryServerPicker(
                        context,
                        ref,
                        activeId: activeId,
                      ),
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                decoration: BoxDecoration(
                  color: GalleryPreviewColors.surface,
                  borderRadius: BorderRadius.circular(17),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        serverLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: GalleryPreviewColors.textPrimary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    const Icon(Icons.expand_more_rounded,
                        size: 18, color: GalleryPreviewColors.textSecondary),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: _refreshSmb,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: GalleryPreviewColors.surface,
                borderRadius: BorderRadius.circular(17),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_refreshingSmb)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: GalleryPreviewColors.accent,
                      ),
                    )
                  else
                    const Icon(Icons.refresh_rounded,
                        size: 16, color: GalleryPreviewColors.textPrimary),
                  const SizedBox(width: 4),
                  const Text(
                    '刷新',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: GalleryPreviewColors.textPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSmbAlbums(List<SmbConfig> servers, String activeId) {
    if (servers.isEmpty) {
      return const [
        _LibraryState(
          icon: Icons.cloud_off_rounded,
          title: '暂无线 SMB 相册',
          subtitle: '请先在「设置 > SMB 服务器」中添加服务器',
          compact: true,
        ),
      ];
    }
    return ref.watch(allSmbAlbumsProvider(activeId)).when(
      loading: () => [
        const SizedBox(
          height: 170,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(color: GalleryPreviewColors.accent),
              SizedBox(height: 14),
              Text('正在扫描 SMB 相册…', style: GalleryPreviewText.secondary),
            ],
          ),
        ),
      ],
      error: (err, _) => [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Center(
            child: Text('加载失败: $err',
                textAlign: TextAlign.center,
                style: GalleryPreviewText.secondary),
          ),
        ),
      ],
      data: (albums) {
        if (albums.isEmpty) {
          return const [
            _LibraryState(
              icon: Icons.folder_off_outlined,
              title: '暂无线 SMB 相册',
              subtitle: '请检查服务器 rootPath 设置是否正确',
              compact: true,
            ),
          ];
        }
        return [
          _albumCovers(
            albums,
            onTap: _openSmbAlbum,
            onLongPress: _setSmbCover,
          ),
        ];
      },
    );
  }

  // 3 列圆角封面。
  Widget _albumCovers(
    List<Album> albums, {
    void Function(Album album)? onTap,
    void Function(Album album)? onLongPress,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (var row = 0; row < (albums.length + 2) ~/ 3; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var col = 0; col < 3; col++)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: col < 2 ? 12 : 0),
                        child: row * 3 + col < albums.length
                            ? _AlbumCover(
                                album: albums[row * 3 + col],
                                onTap: onTap == null
                                    ? null
                                    : () => onTap(albums[row * 3 + col]),
                                onLongPress: onLongPress == null
                                    ? null
                                    : () =>
                                        onLongPress(albums[row * 3 + col]),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  void _openAlbum(Album album) {
    Navigator.push(
      context,
      PageSlideTransition(
        child: PhotoGridScreen(
          albumId: album.id,
          albumName: album.name,
          isLocal: true,
        ),
      ),
    );
  }

  void _openSmbAlbum(Album album) {
    final serverId =
        album.source is SmbSource ? (album.source as SmbSource).serverId : '';
    if (serverId.isEmpty) return;
    ref.read(selectedSmbServerProvider.notifier).state = serverId;
    ref.read(smbCurrentPathProvider.notifier).state = album.id;
    Navigator.push(
      context,
      PageSlideTransition(
        child: PhotoGridScreen(
          albumId: serverId,
          albumName: album.name,
          isLocal: false,
        ),
      ),
    );
  }

  Future<void> _setSmbCover(Album album) async {
    final serverId =
        album.source is SmbSource ? (album.source as SmbSource).serverId : '';
    if (serverId.isEmpty) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('设置自定义封面'),
        content: Text('为相册 "${album.name}" 选择一张照片作为封面？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('选择照片'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final result = await Navigator.push(
      context,
      PageSlideTransition(
        child: PhotoGridScreen(
          albumId: serverId,
          albumName: album.name,
          isLocal: false,
          isSettingCover: true,
          albumPath: album.id,
        ),
      ),
    );
    if (result != null && mounted) {
      ref.invalidate(allSmbAlbumsProvider(serverId));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('封面已更新'), duration: Duration(seconds: 1)),
      );
    }
  }
}

class _AlbumCover extends StatelessWidget {
  const _AlbumCover({
    required this.album,
    required this.onTap,
    required this.onLongPress,
  });

  final Album album;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final source = album.source;
    final coverPath = album.coverPath;
    final isVideoAlbum = album.id == SystemAlbum.videos;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (coverPath != null && coverPath.isNotEmpty)
                    if (source is SmbSource)
                      SmbRemoteImage(
                        serverId: source.serverId,
                        remotePath: coverPath,
                      )
                    else
                      ThumbImage(
                        path: coverPath,
                        fit: BoxFit.cover,
                        cacheWidth: 400,
                        errorBuilder: (_, __, ___) =>
                            _placeholder(isVideoAlbum),
                      )
                  else
                    _placeholder(isVideoAlbum),
                  if (isVideoAlbum)
                    Positioned(
                      left: 8,
                      bottom: 8,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: Colors.black.withValues(alpha: 0.35),
                        ),
                        child: const Icon(Icons.play_arrow_rounded,
                            size: 16, color: Colors.white),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            album.name,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: GalleryPreviewColors.textPrimary,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Text('${album.count}', style: GalleryPreviewText.secondary),
        ],
      ),
    );
  }

  Widget _placeholder(bool isVideoAlbum) {
    return Container(
      color: GalleryPreviewColors.fill,
      child: Center(
        child: Icon(
          isVideoAlbum ? Icons.videocam_outlined : Icons.folder_rounded,
          size: 36,
          color: GalleryPreviewColors.textTertiary,
        ),
      ),
    );
  }
}

class _LibraryState extends StatelessWidget {
  const _LibraryState({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.actions,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget>? actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(32, compact ? 16 : 36, 32, compact ? 12 : 30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon,
              size: compact ? 40 : 54,
              color: GalleryPreviewColors.textTertiary),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: GalleryPreviewColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GalleryPreviewText.secondary.copyWith(height: 1.5),
          ),
          if (actions != null) ...[
            const SizedBox(height: 18),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: actions!),
          ],
        ],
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
