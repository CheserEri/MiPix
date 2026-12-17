import 'package:flutter/material.dart';

import 'preview_data.dart';
import 'preview_theme.dart';

/// 「传输」标签页：未同步（全部备份）+ 传输队列。
class PreviewTransfersTab extends StatelessWidget {
  const PreviewTransfersTab({super.key});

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
          padding: EdgeInsets.fromLTRB(20, 0, 20, 12),
          child: Text('传输', style: GalleryPreviewText.largeTitle),
        ),
        _unsyncedCard(),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 26, 16, 10),
          child: Row(
            children: [
              Text('传输队列', style: GalleryPreviewText.sectionTitle),
              Spacer(),
              Text(
                '清除已完成',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: GalleryPreviewColors.accent,
                ),
              ),
            ],
          ),
        ),
        for (final task in previewTransfers)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _TransferCard(task: task),
          ),
      ],
    );
  }

  Widget _unsyncedCard() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: GalleryPreviewColors.surface,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '未同步',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: GalleryPreviewColors.textPrimary,
                        ),
                      ),
                      SizedBox(height: 3),
                      Text(
                        '共 $previewUnsyncedCount 项待备份',
                        style: GalleryPreviewText.secondary,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                  decoration: BoxDecoration(
                    color: GalleryPreviewColors.fill,
                    borderRadius: BorderRadius.circular(17),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '家庭 NAS',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: GalleryPreviewColors.textPrimary,
                        ),
                      ),
                      SizedBox(width: 2),
                      Icon(Icons.expand_more_rounded,
                          size: 18, color: GalleryPreviewColors.textSecondary),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: GalleryPreviewColors.accent,
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Text(
                '全部备份',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({required this.task});

  final PreviewTransferTask task;

  (String, Color) get _statusStyle => switch (task.status) {
        PreviewTransferStatus.uploading => ('传输中', GalleryPreviewColors.statusUploading),
        PreviewTransferStatus.waiting => ('等待中', GalleryPreviewColors.statusWaiting),
        PreviewTransferStatus.completed => ('完成', GalleryPreviewColors.statusSuccess),
        PreviewTransferStatus.failed => ('失败', GalleryPreviewColors.statusDanger),
        PreviewTransferStatus.skipped => ('已跳过', GalleryPreviewColors.statusSkipped),
      };

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusColor) = _statusStyle;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: GalleryPreviewColors.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: GalleryPreviewColors.fill,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  task.isVideo
                      ? Icons.movie_outlined
                      : Icons.image_outlined,
                  size: 20,
                  color: GalleryPreviewColors.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  task.name,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: GalleryPreviewColors.textPrimary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: statusColor,
                  ),
                ),
              ),
            ],
          ),
          if (task.status == PreviewTransferStatus.uploading) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: task.progress,
                minHeight: 4,
                backgroundColor: GalleryPreviewColors.fill,
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  task.phase ?? '',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: statusColor,
                  ),
                ),
                if (task.detail != null) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      task.detail!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: GalleryPreviewColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ],
            ),
          ] else if (task.error != null) ...[
            const SizedBox(height: 8),
            Text(
              task.error!,
              style: TextStyle(
                fontSize: 12.5,
                color: task.status == PreviewTransferStatus.failed
                    ? GalleryPreviewColors.statusDanger
                    : GalleryPreviewColors.statusSkipped,
              ),
            ),
          ] else if (task.detail != null) ...[
            const SizedBox(height: 8),
            Text(
              task.detail!,
              style: const TextStyle(
                fontSize: 12.5,
                color: GalleryPreviewColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
