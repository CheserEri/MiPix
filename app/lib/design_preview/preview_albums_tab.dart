import 'package:flutter/material.dart';

import 'preview_data.dart';
import 'preview_theme.dart';

/// 「相册」标签页：系统相册 / 我的相册 / SMB 相册（带服务器切换与刷新）。
class PreviewAlbumsTab extends StatefulWidget {
  const PreviewAlbumsTab({super.key});

  @override
  State<PreviewAlbumsTab> createState() => _PreviewAlbumsTabState();
}

class _PreviewAlbumsTabState extends State<PreviewAlbumsTab> {
  int _serverIndex = 0;

  @override
  Widget build(BuildContext context) {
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
        _sectionHeader('系统相册'),
        _albumCovers(previewSystemAlbums),
        _sectionHeader('我的相册'),
        _albumCovers(previewLocalAlbums),
        _smbHeader(),
        _albumCovers(previewSmbAlbums),
        const Padding(
          padding: EdgeInsets.only(top: 4, bottom: 8),
          child: Center(
            child: Text(
              '长按 SMB 相册可设置自定义封面',
              style: TextStyle(
                fontSize: 12,
                color: GalleryPreviewColors.textTertiary,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
      child: Text(title, style: GalleryPreviewText.sectionTitle),
    );
  }

  /// SMB 相册标题行：标题 + 服务器切换胶囊 + 刷新按钮。
  Widget _smbHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 16, 12),
      child: Row(
        children: [
          const Text('SMB 相册', style: GalleryPreviewText.sectionTitle),
          const Spacer(),
          GestureDetector(
            onTap: () => setState(() {
              _serverIndex = (_serverIndex + 1) % previewSmbServers.length;
            }),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
              decoration: BoxDecoration(
                color: GalleryPreviewColors.surface,
                borderRadius: BorderRadius.circular(17),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    previewSmbServers[_serverIndex],
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: GalleryPreviewColors.textPrimary,
                    ),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.expand_more_rounded,
                      size: 18, color: GalleryPreviewColors.textSecondary),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () {},
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: GalleryPreviewColors.surface,
                borderRadius: BorderRadius.circular(17),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh_rounded,
                      size: 16, color: GalleryPreviewColors.textPrimary),
                  SizedBox(width: 4),
                  Text(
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

  // 3 列圆角封面。
  Widget _albumCovers(List<PreviewAlbum> albums) {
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
                            ? _AlbumCover(album: albums[row * 3 + col])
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
}

class _AlbumCover extends StatelessWidget {
  const _AlbumCover({required this.album});

  final PreviewAlbum album;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(gradient: album.gradient),
                ),
                if (album.isVideo)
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
          album.title,
          style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              color: GalleryPreviewColors.textPrimary),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        Text('${album.count}', style: GalleryPreviewText.secondary),
      ],
    );
  }
}
