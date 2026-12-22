import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../design_preview/preview_theme.dart';
import '../models/models.dart';
import '../providers/album_provider.dart';
import '../providers/app_provider.dart';
import '../providers/photo_provider.dart';
import '../providers/smb_provider.dart';
import '../providers/transfer_provider.dart';
import '../services/photo_service.dart';
import '../services/smb_service.dart';
import '../widgets/animations.dart';
import '../widgets/gallery_server_picker.dart';
import 'settings_screen.dart';

/// 「传输」标签页（新版液态玻璃 UI）：未同步（全部备份）+ 传输队列。
class TransfersScreen extends ConsumerStatefulWidget {
  const TransfersScreen({super.key});

  @override
  ConsumerState<TransfersScreen> createState() => _TransfersScreenState();
}

/// 「全部备份」当前所处阶段。
enum _AllBackupStage { idle, counting, preparing, uploading }

class _TransfersScreenState extends ConsumerState<TransfersScreen>
    with AutomaticKeepAliveClientMixin {
  _AllBackupStage _allBackupStage = _AllBackupStage.idle;

  bool get _preparingAll => _allBackupStage != _AllBackupStage.idle;

  String get _backupButtonLabel => switch (_allBackupStage) {
        _AllBackupStage.idle => '全部备份',
        _AllBackupStage.counting => '正在统计',
        _AllBackupStage.preparing => '正在准备',
        _AllBackupStage.uploading => '正在备份',
      };

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !ref.read(localPhotosProvider).hasValue) {
        ref.read(localPhotosProvider.notifier).load();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final transfersAsync = ref.watch(transfersProvider);
    final unsynced = ref.watch(unsyncedPhotosProvider);
    final hasUnloaded = ref.read(localPhotosProvider.notifier).hasMore;
    final servers =
        ref.watch(smbServersProvider).valueOrNull ?? const <SmbConfig>[];
    final activeServerId = ref.watch(effectiveServerIdProvider);
    final activeId =
        activeServerId ?? (servers.isEmpty ? '' : servers.first.id);
    final activeServer = servers.isEmpty
        ? null
        : servers.firstWhere(
            (s) => s.id == activeId,
            orElse: () => servers.first,
          );

    final failedUploadCount =
        (transfersAsync.valueOrNull ?? const <TransferTask>[])
            .where((t) =>
                t.status == TransferStatus.failed &&
                t.transferType == TransferType.upload)
            .length;

    final topInset = MediaQuery.of(context).padding.top + 60;
    final bottomInset = 150 + MediaQuery.of(context).padding.bottom;
    final canBackupAll = unsynced.isNotEmpty || hasUnloaded;

    final slivers = <Widget>[
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, topInset, 20, 12),
          child: const Text('传输', style: GalleryPreviewText.largeTitle),
        ),
      ),
      if (ref.watch(mediaLocationGrantedProvider) == false)
        SliverToBoxAdapter(child: _locationWarning()),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: _unsyncedCard(
            unsyncedCount: unsynced.length,
            hasUnloaded: hasUnloaded,
            canBackupAll: canBackupAll,
            serverLabel: activeServer?.name ?? '添加服务器',
            onServerTap: () {
              if (servers.isEmpty) {
                Navigator.push(
                  context,
                  PageSlideTransition(child: const SettingsScreen()),
                );
              } else {
                showGalleryServerPicker(context, ref, activeId: activeId);
              }
            },
          ),
        ),
      ),
      if (unsynced.isEmpty)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
            child: Text(
              hasUnloaded
                  ? '还有更早的相片尚未加载；点击「全部备份」会统计并备份整个媒体库（含视频）。'
                  : '本地照片都已同步到 SMB 服务器',
              style: const TextStyle(
                fontSize: 12.5,
                color: GalleryPreviewColors.textSecondary,
              ),
            ),
          ),
        ),
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 26, 16, 10),
          child: Row(
            children: [
              const Text('传输队列', style: GalleryPreviewText.sectionTitle),
              const Spacer(),
              if (failedUploadCount > 0) ...[
                GestureDetector(
                  onTap: _retryFailed,
                  child: Text(
                    '重试失败 $failedUploadCount',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: GalleryPreviewColors.accent,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              GestureDetector(
                onTap: () =>
                    ref.read(transfersProvider.notifier).clearCompleted(),
                child: const Text(
                  '清除已完成',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: GalleryPreviewColors.accent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      ...transfersAsync.when(
        loading: () => [
          const SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.all(32),
              child: Center(
                child: CircularProgressIndicator(
                  color: GalleryPreviewColors.accent,
                ),
              ),
            ),
          ),
        ],
        error: (err, _) => [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text('加载失败，请稍后重试',
                    style: GalleryPreviewText.secondary),
              ),
            ),
          ),
        ],
        data: (tasks) {
          if (tasks.isEmpty) {
            return const [
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text('暂无传输任务',
                      style: GalleryPreviewText.secondary),
                ),
              ),
            ];
          }
          final sorted = [...tasks]..sort(compareTransferTasks);
          return [
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: _TransferCard(task: sorted[index]),
                ),
                childCount: sorted.length,
              ),
            ),
          ];
        },
      ),
      SliverToBoxAdapter(child: SizedBox(height: bottomInset)),
    ];

    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      slivers: slivers,
    );
  }

  Widget _unsyncedCard({
    required int unsyncedCount,
    required bool hasUnloaded,
    required bool canBackupAll,
    required String serverLabel,
    required VoidCallback onServerTap,
  }) {
    return Container(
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
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '未同步',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: GalleryPreviewColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      hasUnloaded
                          ? '已加载 $unsyncedCount 项待同步'
                          : '共 $unsyncedCount 项待备份',
                      style: GalleryPreviewText.secondary,
                    ),
                  ],
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: GestureDetector(
                  onTap: onServerTap,
                  child: Container(
                    padding:
                        const EdgeInsets.fromLTRB(12, 6, 8, 6),
                    decoration: BoxDecoration(
                      color: GalleryPreviewColors.fill,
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
                            size: 18,
                            color: GalleryPreviewColors.textSecondary),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          GestureDetector(
            onTap: canBackupAll && !_preparingAll ? _backupAll : null,
            child: Container(
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: canBackupAll
                    ? GalleryPreviewColors.accent
                        .withValues(alpha: _preparingAll ? 0.7 : 1)
                    : GalleryPreviewColors.fill,
                borderRadius: BorderRadius.circular(22),
              ),
              child: _preparingAll
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _backupButtonLabel,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    )
                  : Text(
                      '全部备份',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: canBackupAll
                            ? Colors.white
                            : GalleryPreviewColors.textSecondary,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _locationWarning() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
        decoration: BoxDecoration(
          color: const Color(0x1FF59E0B),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 1),
              child: Icon(Icons.location_off_outlined,
                  size: 18, color: Color(0xFFF59E0B)),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '未授予「位置信息」权限：备份不会包含照片的 GPS 位置。'
                '请在系统设置中为 米影相册 开启该权限后重新备份。',
                style: TextStyle(
                  color: GalleryPreviewColors.textSecondary,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
            GestureDetector(
              onTap: () => PhotoService.openSettings(),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Text(
                  '去授权',
                  style: TextStyle(
                    color: GalleryPreviewColors.accent,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _backupAll() async {
    if (_allBackupStage != _AllBackupStage.idle) return;
    setState(() => _allBackupStage = _AllBackupStage.counting);
    try {
      final paths = await PhotoService.getAllMediaPaths();
      if (!mounted) return;
      final synced = ref.read(syncedForCurrentServerProvider);
      final pending = paths.where((p) => !synced.contains(p)).toList();
      if (pending.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('本地照片与视频都已同步到 SMB 服务器')),
        );
        return;
      }
      setState(() => _allBackupStage = _AllBackupStage.preparing);
      await _backup(pending);
    } catch (e) {
      debugPrint('[transfers] 读取本地媒体库失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('读取本地媒体库失败，请稍后重试')),
      );
    } finally {
      if (mounted) setState(() => _allBackupStage = _AllBackupStage.idle);
    }
  }

  Future<void> _retryFailed() async {
    final result =
        await ref.read(transfersProvider.notifier).retryFailedUploads();
    if (!mounted) return;
    final String message;
    if (result.successCount == 0 &&
        result.failedCount == 0 &&
        result.conflictSkippedCount > 0) {
      message = '${result.conflictSkippedCount} 项同名冲突未备份（详见传输列表）';
    } else if (result.successCount == 0 && result.failedCount == 0) {
      message = '没有可重试的失败项（本地文件可能已删除）';
    } else if (result.failedCount == 0) {
      message = '续传完成，成功 ${result.successCount} 项';
    } else {
      message = '续传：成功 ${result.successCount}，仍失败 ${result.failedCount}';
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _backup(List<String> paths) async {
    final servers = ref.read(smbServersProvider).valueOrNull ?? [];
    if (servers.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在「⋮ > 设置 > SMB 服务器」中添加服务器')),
      );
      return;
    }
    var serverId = ref.read(defaultServerProvider);
    if (serverId == null || !servers.any((s) => s.id == serverId)) {
      serverId = servers.first.id;
    }

    final BackupResult result;
    try {
      result = await ref.read(transfersProvider.notifier).backupPhotos(
            serverId,
            paths,
            onPlanReady: () {
              if (mounted) {
                setState(() => _allBackupStage = _AllBackupStage.uploading);
              }
            },
          );
    } catch (e) {
      debugPrint('[transfers] 备份失败：$e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('备份失败，请检查 SMB 配置或后端连接')),
      );
      return;
    }
    if (!mounted) return;
    final String message;
    if (result.allAlreadyBackedUp) {
      message = '所选照片均已在服务器上，无需重复备份（${result.skippedCount} 项）';
    } else if (result.successCount == 0 &&
        result.failedCount == 0 &&
        result.conflictSkippedCount > 0) {
      message = '${result.conflictSkippedCount} 项同名冲突未备份（详见传输列表）';
    } else if (result.successCount == 0 && result.failedCount == 0) {
      message = '所选照片均在上传中，已跳过';
    } else if (result.allSucceeded) {
      message = [
        '已加入备份队列 ${result.successCount} 项',
        if (result.skippedCount > 0) '${result.skippedCount} 项已备份跳过',
        if (result.conflictSkippedCount > 0)
          '${result.conflictSkippedCount} 项冲突未备份',
      ].join('，');
    } else if (result.allFailed) {
      message = '备份失败，请检查 SMB 配置';
    } else {
      message = '部分备份成功：${[
        '成功 ${result.successCount}',
        '失败 ${result.failedCount}',
        if (result.skippedCount > 0) '跳过 ${result.skippedCount}',
        if (result.conflictSkippedCount > 0)
          '冲突未备份 ${result.conflictSkippedCount}',
      ].join('，')}';
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }
}

class _TransferCard extends StatelessWidget {
  const _TransferCard({required this.task});

  final TransferTask task;

  (String, Color) get _statusStyle => switch (task.status) {
        TransferStatus.pending => (
            '等待中',
            GalleryPreviewColors.statusWaiting
          ),
        TransferStatus.running => (
            '传输中',
            GalleryPreviewColors.statusUploading
          ),
        TransferStatus.paused => ('已暂停', const Color(0xFF3B82F6)),
        TransferStatus.done => ('完成', GalleryPreviewColors.statusSuccess),
        TransferStatus.failed => ('失败', GalleryPreviewColors.statusDanger),
        TransferStatus.skipped => ('已跳过', GalleryPreviewColors.statusSkipped),
      };

  @override
  Widget build(BuildContext context) {
    final (statusLabel, statusColor) = _statusStyle;
    final name = task.remotePath.split('/').last;
    final isVideo = SmbService.isVideoName(name);
    final running = task.status == TransferStatus.running;
    final total = task.totalBytes > 0 ? task.totalBytes : 1;
    final progress = task.progress.clamp(0.0, 1.0).toDouble();
    final error =
        normalizeTransferErrorMessage(task.errorMessage).trim();
    final hasError = error.isNotEmpty;

    String? detail;
    if (!running) {
      if (task.status == TransferStatus.pending ||
          task.status == TransferStatus.paused) {
        detail = _phaseLabel(task);
      } else {
        detail = '${_formatBytes(task.writtenBytes)} / '
            '${_formatBytes(total)} · '
            '${task.transferType == TransferType.upload ? '上传' : '下载'}';
      }
    }
    final phaseDetail = running ? _phaseDetail(task) : '';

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
                  isVideo ? Icons.movie_outlined : Icons.image_outlined,
                  size: 20,
                  color: GalleryPreviewColors.textSecondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  name,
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
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
          if (running) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor: GalleryPreviewColors.fill,
                valueColor: AlwaysStoppedAnimation<Color>(statusColor),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  _phaseLabel(task),
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: statusColor,
                  ),
                ),
                if (phaseDetail.isNotEmpty) ...[
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      phaseDetail,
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
          ] else if (hasError) ...[
            const SizedBox(height: 8),
            Text(
              error,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                color: task.status == TransferStatus.failed
                    ? GalleryPreviewColors.statusDanger
                    : GalleryPreviewColors.statusSkipped,
              ),
            ),
          ] else if (detail != null) ...[
            const SizedBox(height: 8),
            Text(
              detail,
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

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  String _phaseLabel(TransferTask task) {
    switch (task.status) {
      case TransferStatus.pending:
        return '准备 / 等待上传';
      case TransferStatus.paused:
        return '已暂停';
      default:
        break;
    }
    switch (task.phase) {
      case TransferPhase.preparing:
        return '准备 / 冲突比对';
      case TransferPhase.uploading:
        return '上传';
      case TransferPhase.finalizing:
        return '改名与时间戳回写';
    }
  }

  String _phaseDetail(TransferTask task) {
    final parts = <String>[];
    final total = task.totalBytes;
    final bytes = task.phase == TransferPhase.uploading
        ? task.writtenBytes
        : task.phaseBytes;
    if (task.phase != TransferPhase.finalizing && total > 0) {
      parts.add('${_formatBytes(bytes)} / ${_formatBytes(total)}');
    }
    final started = task.phaseStartedAt;
    if (started != null) {
      final secs = DateTime.now().difference(started).inMilliseconds / 1000.0;
      if (secs > 0.3) {
        if (bytes > 0) {
          parts.add('${(bytes / 1048576 / secs).toStringAsFixed(1)} MB/s');
        }
        if (task.phase != TransferPhase.uploading) {
          parts.add('已用 ${_formatDuration(secs)}');
        }
      }
    }
    return parts.join(' · ');
  }

  String _formatDuration(double seconds) {
    final s = seconds.round();
    if (s < 60) return '${s}s';
    final m = s ~/ 60;
    final r = s % 60;
    return r == 0 ? '${m}m' : '${m}m${r}s';
  }
}
