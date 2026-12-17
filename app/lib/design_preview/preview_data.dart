import 'package:flutter/material.dart';

/// 新版 UI 预览的模拟数据。
///
/// 缩略图用渐变色块代替真实照片，保证设计稿自包含、离线可展示；
/// 数据结构对齐真实业务（本地照片、系统/本地/SMB 相册、SMB 备份传输）。
class PreviewPhoto {
  const PreviewPhoto({
    required this.colors,
    this.isVideo = false,
    this.duration,
    this.sync = PreviewSyncStatus.unsynced,
  });

  final List<Color> colors;
  final bool isVideo;
  final String? duration;
  final PreviewSyncStatus sync;

  LinearGradient get gradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      );
}

/// 单张照片的 SMB 备份状态（对应真实页面的瓦片角标）。
enum PreviewSyncStatus {
  /// 正在上传：黑色「上传中」标签。
  uploading,

  /// 已备份到 SMB：cloud_done 角标。
  backed,

  /// 尚未备份：cloud_off 角标。
  unsynced,
}

class PreviewDateGroup {
  const PreviewDateGroup({
    required this.date,
    required this.photos,
  });

  final String date;
  final List<PreviewPhoto> photos;
}

class PreviewAlbum {
  const PreviewAlbum({
    required this.title,
    required this.count,
    required this.colors,
    this.isVideo = false,
  });

  final String title;
  final int count;
  final List<Color> colors;
  final bool isVideo;

  LinearGradient get gradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      );
}

/// 传输队列状态（颜色对应真实应用的胶囊配色）。
enum PreviewTransferStatus { uploading, waiting, completed, failed, skipped }

class PreviewTransferTask {
  const PreviewTransferTask({
    required this.name,
    required this.status,
    this.isVideo = false,
    this.progress = 0,
    this.phase,
    this.detail,
    this.error,
  });

  final String name;
  final bool isVideo;
  final PreviewTransferStatus status;

  /// 0..1，仅传输中任务展示进度条。
  final double progress;

  /// 阶段文案（准备 / 冲突比对 / 上传 / 回写时间戳）。
  final String? phase;

  /// 字节 / 速度 / 耗时等附加信息。
  final String? detail;

  /// 失败或跳过的原因。
  final String? error;
}

const List<List<Color>> _gradients = <List<Color>>[
  <Color>[Color(0xFFB7A6E8), Color(0xFF5E4FA8)],
  <Color>[Color(0xFFFFC1D6), Color(0xFFB76E9F)],
  <Color>[Color(0xFF9FD8E8), Color(0xFF3E7CB1)],
  <Color>[Color(0xFF2B2D42), Color(0xFF6B7094)],
  <Color>[Color(0xFFF7E8D0), Color(0xFFC98F6B)],
  <Color>[Color(0xFFB8E0C8), Color(0xFF4E9A6B)],
  <Color>[Color(0xFFE8D8F8), Color(0xFF8E6BC8)],
  <Color>[Color(0xFF3A3A55), Color(0xFF8A87B8)],
  <Color>[Color(0xFFFFE2B8), Color(0xFFE8765C)],
  <Color>[Color(0xFFCDE8F5), Color(0xFF63A4C9)],
  <Color>[Color(0xFFE8B8C8), Color(0xFF9E4A6B)],
  <Color>[Color(0xFF28304B), Color(0xFF67729E)],
  <Color>[Color(0xFFD8E8C8), Color(0xFF7FA85C)],
  <Color>[Color(0xFFF8D8E2), Color(0xFFC96E9B)],
  <Color>[Color(0xFFB8C8E8), Color(0xFF5C6EA8)],
  <Color>[Color(0xFF1F2430), Color(0xFF4C5568)],
];

List<Color> previewColors(int index) => _gradients[index % _gradients.length];

/// 照片页：按日期分组（真实页面只有日期，没有地点）。
final List<PreviewDateGroup> previewGroups = <PreviewDateGroup>[
  PreviewDateGroup(date: '今天', photos: <PreviewPhoto>[
    const PreviewPhoto(
      colors: <Color>[Color(0xFF2B2D42), Color(0xFF6B7094)],
      isVideo: true,
      duration: '0:09',
      sync: PreviewSyncStatus.uploading,
    ),
    PreviewPhoto(colors: previewColors(4), sync: PreviewSyncStatus.backed),
    PreviewPhoto(colors: previewColors(5)),
    PreviewPhoto(colors: previewColors(6), sync: PreviewSyncStatus.backed),
  ]),
  PreviewDateGroup(date: '昨天', photos: <PreviewPhoto>[
    PreviewPhoto(colors: previewColors(0), sync: PreviewSyncStatus.backed),
    PreviewPhoto(colors: previewColors(10)),
    PreviewPhoto(colors: previewColors(13), sync: PreviewSyncStatus.backed),
  ]),
  PreviewDateGroup(date: '12月12日', photos: <PreviewPhoto>[
    PreviewPhoto(colors: previewColors(7), sync: PreviewSyncStatus.uploading),
    PreviewPhoto(colors: previewColors(2), sync: PreviewSyncStatus.backed),
    PreviewPhoto(colors: previewColors(11)),
    PreviewPhoto(colors: previewColors(12)),
    PreviewPhoto(colors: previewColors(1), sync: PreviewSyncStatus.backed),
  ]),
  PreviewDateGroup(date: '12月9日', photos: <PreviewPhoto>[
    PreviewPhoto(colors: previewColors(15), isVideo: true, duration: '0:15'),
    PreviewPhoto(colors: previewColors(8), sync: PreviewSyncStatus.backed),
  ]),
  PreviewDateGroup(date: '12月8日', photos: <PreviewPhoto>[
    PreviewPhoto(colors: previewColors(9), sync: PreviewSyncStatus.backed),
    PreviewPhoto(colors: previewColors(14), sync: PreviewSyncStatus.backed),
    PreviewPhoto(colors: previewColors(5), sync: PreviewSyncStatus.backed),
    PreviewPhoto(colors: previewColors(3), sync: PreviewSyncStatus.backed),
  ]),
  PreviewDateGroup(date: '12月1日', photos: <PreviewPhoto>[
    PreviewPhoto(colors: previewColors(1)),
    PreviewPhoto(colors: previewColors(6), sync: PreviewSyncStatus.backed),
    PreviewPhoto(colors: previewColors(11), sync: PreviewSyncStatus.backed),
    PreviewPhoto(colors: previewColors(4), sync: PreviewSyncStatus.backed),
    PreviewPhoto(colors: previewColors(0)),
    PreviewPhoto(colors: previewColors(13), sync: PreviewSyncStatus.backed),
  ]),
];

/// 相册页 - 系统相册（全部照片 / 相机 / 视频 / 截屏录屏）。
final List<PreviewAlbum> previewSystemAlbums = <PreviewAlbum>[
  PreviewAlbum(
    title: '全部照片',
    count: 510,
    colors: <Color>[
      const Color(0xFFB7A6E8),
      const Color(0xFF9FD8E8),
      const Color(0xFFFFC1D6),
    ],
  ),
  PreviewAlbum(title: '相机', count: 173, colors: previewColors(4)),
  PreviewAlbum(title: '视频', count: 1, colors: previewColors(3), isVideo: true),
  PreviewAlbum(title: '截屏录屏', count: 36, colors: previewColors(2)),
];

/// 相册页 - 我的相册（Pictures / Gallery 下的相册）。
final List<PreviewAlbum> previewLocalAlbums = <PreviewAlbum>[
  PreviewAlbum(title: '壁纸', count: 21, colors: previewColors(12)),
  PreviewAlbum(title: '摄影', count: 32, colors: previewColors(2)),
  PreviewAlbum(title: '生活', count: 15, colors: previewColors(8)),
  PreviewAlbum(title: '表情包', count: 64, colors: previewColors(0)),
];

/// 相册页 - SMB 相册（远端目录，随当前服务器切换）。
final List<PreviewAlbum> previewSmbAlbums = <PreviewAlbum>[
  PreviewAlbum(title: '家庭相册', count: 128, colors: previewColors(5)),
  PreviewAlbum(title: '旅行', count: 64, colors: previewColors(9)),
  PreviewAlbum(title: '宝宝', count: 210, colors: previewColors(13)),
  PreviewAlbum(title: '备用视频', count: 3, colors: previewColors(11), isVideo: true),
];

final List<String> previewSmbServers = <String>['家庭 NAS', '办公室 NAS'];

/// 传输页 - 未同步数量（「传输 N」标签与「全部备份」共用）。
const int previewUnsyncedCount = 12;

/// 传输页 - 模拟传输队列。
final List<PreviewTransferTask> previewTransfers = <PreviewTransferTask>[
  const PreviewTransferTask(
    name: 'IMG_20261216_011003.jpg',
    status: PreviewTransferStatus.uploading,
    progress: 0.62,
    phase: '上传中',
    detail: '3.2 MB/s · 4.6 / 7.4 MB',
  ),
  const PreviewTransferTask(
    name: 'VID_20261215_220101.mp4',
    status: PreviewTransferStatus.waiting,
    isVideo: true,
    detail: '156.8 MB',
  ),
  const PreviewTransferTask(
    name: 'IMG_20261214_083000.jpg',
    status: PreviewTransferStatus.completed,
    progress: 1,
    detail: '2.1 MB · 用时 1.4s',
  ),
  const PreviewTransferTask(
    name: 'IMG_20261212_193045.jpg',
    status: PreviewTransferStatus.failed,
    error: '连接中断，上传失败',
  ),
  const PreviewTransferTask(
    name: 'Screenshot_20261210-210311.png',
    status: PreviewTransferStatus.skipped,
    error: '远端已存在同名文件，已跳过',
  ),
];
