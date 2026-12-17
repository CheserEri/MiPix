import 'package:flutter/material.dart';

import 'preview_data.dart';
import 'preview_theme.dart';

/// 「照片」标签页：大标题 + 按日期分组的 4 列全出血网格 + 备份状态角标 + 多选模式。
class PreviewPhotosTab extends StatelessWidget {
  const PreviewPhotosTab({
    super.key,
    required this.selectMode,
    required this.selectedIndexes,
    required this.onToggleSelect,
    required this.onLongPressItem,
    required this.onOpenItem,
  });

  final bool selectMode;
  final Set<int> selectedIndexes;
  final ValueChanged<int> onToggleSelect;
  final ValueChanged<int> onLongPressItem;
  final ValueChanged<int> onOpenItem;

  /// 每个分组在全局照片序列中的起始下标。
  List<int> get _groupOffsets {
    final offsets = <int>[];
    var next = 0;
    for (final group in previewGroups) {
      offsets.add(next);
      next += group.photos.length;
    }
    return offsets;
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.of(context).padding.top + 60;
    final offsets = _groupOffsets;

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, topInset, 20, 6),
            child: Text(
              selectMode ? '已选择${selectedIndexes.length}项' : '照片',
              style: GalleryPreviewText.largeTitle,
            ),
          ),
        ),
        for (var g = 0; g < previewGroups.length; g++) ...[
          SliverToBoxAdapter(
            child: _GroupHeader(group: previewGroups[g]),
          ),
          SliverGrid(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisSpacing: 2,
              crossAxisSpacing: 2,
              childAspectRatio: 1,
            ),
            delegate: SliverChildBuilderDelegate(
              (context, i) {
                final index = offsets[g] + i;
                return _PhotoCell(
                  photo: previewGroups[g].photos[i],
                  selectMode: selectMode,
                  selected: selectedIndexes.contains(index),
                  onTap: () => selectMode
                      ? onToggleSelect(index)
                      : onOpenItem(index),
                  onLongPress: () => onLongPressItem(index),
                );
              },
              childCount: previewGroups[g].photos.length,
            ),
          ),
        ],
        SliverToBoxAdapter(child: SizedBox(height: 150 + MediaQuery.of(context).padding.bottom)),
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.group});

  final PreviewDateGroup group;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
      child: Text(group.date, style: GalleryPreviewText.dateHeader),
    );
  }
}

class _PhotoCell extends StatelessWidget {
  const _PhotoCell({
    required this.photo,
    required this.selectMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final PreviewPhoto photo;
  final bool selectMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Stack(
        fit: StackFit.expand,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(gradient: photo.gradient),
          ),
          if (photo.isVideo)
            Positioned(
              left: 6,
              bottom: 6,
              child: Container(
                padding: const EdgeInsets.fromLTRB(5, 2, 8, 2),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.42),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.play_arrow_rounded,
                        size: 15, color: Colors.white),
                    const SizedBox(width: 1),
                    Text(photo.duration ?? '',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.white)),
                  ],
                ),
              ),
            ),
          if (photo.sync == PreviewSyncStatus.uploading && !selectMode)
            Positioned(
              top: 5,
              right: 5,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
          if (!selectMode && photo.sync != PreviewSyncStatus.uploading)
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
                  photo.sync == PreviewSyncStatus.backed
                      ? Icons.cloud_done_rounded
                      : Icons.cloud_off_rounded,
                  size: 13,
                  color: photo.sync == PreviewSyncStatus.backed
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
    );
  }
}
