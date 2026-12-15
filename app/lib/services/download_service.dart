import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:path_provider/path_provider.dart';
import 'package:photo_manager/photo_manager.dart';

import '../models/models.dart';
import 'photo_service.dart';
import 'smb_service.dart';

/// 单个远端文件下载到本机相册的结果。
class DownloadOutcome {
  /// 是否成功写入系统相册。
  final bool success;

  /// 实际使用的相册名（来源名不可用时为 [DownloadService.fallbackAlbum]）。
  final String albumName;

  /// 目标相对目录，如 `Pictures/动漫`、`Movies/动漫`。
  final String relativePath;

  /// 来源相册名为空或含系统不允许的字符，已回退到默认目录。
  final bool usedFallback;

  /// 系统忽略了 `relativePath`（Android 9 及以下），文件落在默认位置。
  final bool legacyPathIgnored;

  /// 失败原因（成功时为 null）。
  final String? error;

  const DownloadOutcome({
    required this.success,
    required this.albumName,
    required this.relativePath,
    this.usedFallback = false,
    this.legacyPathIgnored = false,
    this.error,
  });
}

/// 一批文件的下载汇总（相册网格多选下载用）。
class DownloadBatchResult {
  final List<DownloadOutcome> outcomes;

  const DownloadBatchResult(this.outcomes);

  int get successCount => outcomes.where((o) => o.success).length;
  int get failedCount => outcomes.length - successCount;

  /// 成功写入的目录（去重，保持首次出现顺序）。
  List<String> get succeededAlbums {
    final seen = <String>{};
    final result = <String>[];
    for (final o in outcomes) {
      if (o.success && seen.add(o.relativePath)) result.add(o.relativePath);
    }
    return result;
  }

  bool get hasFallback => outcomes.any((o) => o.usedFallback);

  bool get hasLegacyPathIgnored =>
      outcomes.any((o) => o.success && o.legacyPathIgnored);
}

/// 远端文件下载落盘服务：统一「按来源相册归类 + 视频流式写入」两条链路。
///
/// 之前查看器与相册网格各自实现了一份下载逻辑，且都写死到
/// `Pictures/MiPix`（视频写死 `Movies/MiPix`）；网格那份还把视频整份
/// 读进内存（大视频直接 OOM）。这里收口为一处：
///  * 图片：SMB 读取 → `Pictures/<来源相册名>`；
///  * 视频：`remoteFileSize` + `openRemoteVideoRange` 流式落临时文件 →
///    `Movies/<来源相册名>`，全程不在内存里缓存整个视频。
class DownloadService {
  DownloadService._();

  /// 来源相册名不可用时的回退目录名（沿用原有的默认目录）。
  static const String fallbackAlbum = 'MiPix';

  /// 图片 / 视频的目标根目录。
  static const String imageRoot = 'Pictures';
  static const String videoRoot = 'Movies';

  /// 下载前的目标解析结果：同一批文件只需解析一次，避免每个文件都全量查一次相册。
  static Future<DownloadTarget> resolveTarget(
    String sourceAlbumName, {
    required bool isVideo,
  }) async {
    final normalized = normalizeAlbumName(sourceAlbumName);
    final usedFallback = normalized == null;
    final name = normalized ?? fallbackAlbum;
    final root = isVideo ? videoRoot : imageRoot;

    String relativePath = '$root/$name';
    if (!usedFallback) {
      try {
        final existing = await _existingAlbumPath(name, isVideo: isVideo);
        if (existing != null) relativePath = existing;
      } catch (e) {
        // 相册查询失败不影响下载：按默认根目录新建即可。
        debugPrint('[download] 查询同名相册失败，使用 $root/$name：$e');
      }
    }
    return DownloadTarget(
      albumName: name,
      relativePath: relativePath,
      usedFallback: usedFallback,
    );
  }

  /// 下载一批远端文件到本机相册。逐个串行执行，单个失败不影响其余文件。
  static Future<DownloadBatchResult> downloadBatch(
    SmbConfig server,
    List<MediaItem> items,
  ) async {
    final targets = <String, DownloadTarget>{};
    final outcomes = <DownloadOutcome>[];
    for (final item in items) {
      final source = albumNameFromRemotePath(item.path);
      // 同一批里同名相册只解析一次，避免每个文件都全量查一次系统相册。
      final key = '$source|${item.isVideo}';
      final target = targets[key] ??=
          await resolveTarget(source, isVideo: item.isVideo);
      outcomes.add(await _downloadOne(server, item, target));
    }
    return DownloadBatchResult(outcomes);
  }

  /// 下载单个远端文件到本机相册。
  static Future<DownloadOutcome> downloadOne(
    SmbConfig server,
    MediaItem item,
  ) async {
    final target = await resolveTarget(
      albumNameFromRemotePath(item.path),
      isVideo: item.isVideo,
    );
    return _downloadOne(server, item, target);
  }

  static Future<DownloadOutcome> _downloadOne(
    SmbConfig server,
    MediaItem item,
    DownloadTarget target,
  ) async {
    try {
      if (item.isVideo) {
        return await _downloadVideo(server, item, target);
      }
      return await _downloadImage(server, item, target);
    } catch (e) {
      return DownloadOutcome(
        success: false,
        albumName: target.albumName,
        relativePath: target.relativePath,
        usedFallback: target.usedFallback,
        error: e.toString(),
      );
    }
  }

  /// 图片：读取 → 写入 `Pictures/<相册名>`。
  static Future<DownloadOutcome> _downloadImage(
    SmbConfig server,
    MediaItem item,
    DownloadTarget target,
  ) async {
    final data = await SmbService().readFile(server, item.path);
    if (data.isEmpty) throw Exception('文件内容为空');

    MediaItem? saved;
    var legacy = false;
    try {
      saved = await PhotoService.saveBytesToGallery(
        data,
        filename: item.name,
        relativePath: target.relativePath,
      );
    } catch (e) {
      // Android 9 及以下 MediaStore 不支持 RELATIVE_PATH，带目录的插入可能直接
      // 失败。此时退回系统默认目录再存一次，并把「未按相册归类」如实告知用户，
      // 而不是让下载悄无声息地失败。
      debugPrint('[download] 按相册写入失败，回退默认目录：$e');
      saved = await PhotoService.saveBytesToGallery(
        data,
        filename: item.name,
      );
      legacy = true;
    }
    if (saved == null) {
      // 插入成功但解析不出落盘路径（极少见）：按成功处理，不对目录下断言。
      return DownloadOutcome(
        success: true,
        albumName: target.albumName,
        relativePath: target.relativePath,
        usedFallback: target.usedFallback,
        legacyPathIgnored: legacy,
      );
    }

    return DownloadOutcome(
      success: true,
      albumName: target.albumName,
      relativePath: target.relativePath,
      usedFallback: target.usedFallback,
      legacyPathIgnored: legacy || !_pathMatches(saved.path, target.relativePath),
    );
  }

  /// 视频：流式落临时文件 → 写入 `Movies/<相册名>`，避免整段视频进内存。
  static Future<DownloadOutcome> _downloadVideo(
    SmbConfig server,
    MediaItem item,
    DownloadTarget target,
  ) async {
    final smb = SmbService();
    final total = await smb.remoteFileSize(server, item.path);
    if (total <= 0) throw Exception('无法读取文件大小');

    final tempRoot = await getTemporaryDirectory();
    final tempDir = Directory('${tempRoot.path}/mipix_download');
    if (!await tempDir.exists()) {
      await tempDir.create(recursive: true);
    }
    // 保留原文件名写入临时目录：MediaStore 用文件名作为 DISPLAY_NAME。
    final tempFile = File('${tempDir.path}/${item.name.replaceAll('/', '_')}');
    IOSink? sink;
    try {
      sink = tempFile.openWrite();
      await for (final chunk in smb.openRemoteVideoRange(
        server,
        item.path,
        0,
        total,
      )) {
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      sink = null;

      MediaItem? saved;
      var legacy = false;
      try {
        saved = await PhotoService.saveVideoToGallery(
          file: tempFile,
          relativePath: target.relativePath,
        );
      } catch (e) {
        debugPrint('[download] 视频按相册写入失败，回退默认目录：$e');
        saved = await PhotoService.saveVideoToGallery(file: tempFile);
        legacy = true;
      }
      if (saved == null) {
        return DownloadOutcome(
          success: true,
          albumName: target.albumName,
          relativePath: target.relativePath,
          usedFallback: target.usedFallback,
          legacyPathIgnored: legacy,
        );
      }

      return DownloadOutcome(
        success: true,
        albumName: target.albumName,
        relativePath: target.relativePath,
        usedFallback: target.usedFallback,
        legacyPathIgnored:
            legacy || !_pathMatches(saved.path, target.relativePath),
      );
    } finally {
      try {
        await sink?.close();
      } catch (_) {
        // 关闭失败不影响后续清理。
      }
      try {
        if (await tempFile.exists()) await tempFile.delete();
      } catch (_) {
        // 临时文件清理失败不改变下载结果。
      }
    }
  }

  /// 由远端相对路径推导来源相册名：取父目录最后一段。
  ///
  /// SMB 侧按「相册名/文件名」扁平存放（见 [PhotoService.albumNameOf]），
  /// 因此 `动漫/xxx.jpg` → `动漫`；根目录下的文件返回空串（调用方回退默认目录）。
  static String albumNameFromRemotePath(String remotePath) {
    final normalized = remotePath.replaceAll('\\', '/');
    final segments =
        normalized.split('/').where((s) => s.isNotEmpty).toList();
    if (segments.length < 2) return '';
    return segments[segments.length - 2];
  }

  /// 校验来源相册名是否可作为 MediaStore 的目录名。
  ///
  /// 返回 null 表示不可用（调用方回退到 [fallbackAlbum]）。不做「改写后写入」，
  /// 因为静默改名会让用户在本机找不到与来源同名的相册。
  static String? normalizeAlbumName(String? raw) {
    final name = raw?.trim() ?? '';
    if (name.isEmpty) return null;
    if (name == '.' || name == '..') return null;
    if (name.length > 100) return null;
    if (name.endsWith('.') || name.endsWith(' ')) return null;
    // `/` 会改变目录层级；其余为 Windows/SMB 侧常见非法字符，MediaStore 同样拒绝。
    if (RegExp(r'[\\/:*?"<>|]').hasMatch(name)) return null;
    // 控制字符（含换行、制表符）。
    for (final code in name.codeUnits) {
      if (code < 0x20 || code == 0x7F) return null;
    }
    return name;
  }

  /// 系统是否接受并应用了 `relativePath`：用写入后的绝对路径反查。
  ///
  /// Android 9 及以下 `RELATIVE_PATH` 会被忽略（图片可能落到 DCIM，
  /// 视频落到 Movies 根目录），此时路径不含目标目录，需要提示用户。
  static bool _pathMatches(String savedPath, String relativePath) {
    if (savedPath.isEmpty) return true; // 路径未知时不误报
    final path = savedPath.replaceAll('\\', '/').toLowerCase();
    final target = relativePath.replaceAll('\\', '/').toLowerCase();
    return path.contains('/$target/');
  }

  /// 查找本机已有的同名相册目录并复用，避免每次下载都新建同名相册。
  ///
  /// 只在与媒体类型匹配的根目录下复用（图片：Pictures/DCIM，视频：Movies/DCIM），
  /// 避免把图片写进 Movies 之类的错误目录。
  static Future<String?> _existingAlbumPath(
    String name, {
    required bool isVideo,
  }) async {
    final paths = await PhotoManager.getAssetPathList(
      type: isVideo ? RequestType.video : RequestType.image,
      hasAll: false,
    );
    for (final path in paths) {
      // 与相册列表保持一致：SMB 侧存的是显示名（`相机` / `截屏录屏`），
      // 本机桶名可能是 `Camera` / `Screenshots`，需要按同一套本地化规则比较。
      if (PhotoService.displayNameOf(path.name.trim()) != name) continue;
      final assets = await path.getAssetListRange(start: 0, end: 1);
      if (assets.isEmpty) continue;
      final relative = assets.first.relativePath;
      if (relative == null || relative.isEmpty) continue;
      final trimmed = relative.replaceAll(RegExp(r'/+$'), '');
      if (!_isAllowedRoot(trimmed, isVideo: isVideo)) continue;
      return trimmed;
    }
    return null;
  }

  static bool _isAllowedRoot(String relativePath, {required bool isVideo}) {
    final lower = relativePath.toLowerCase();
    if (lower.startsWith('dcim/')) return true;
    return isVideo
        ? lower.startsWith('movies/')
        : lower.startsWith('pictures/');
  }
}

/// 解析好的下载目标目录。
class DownloadTarget {
  final String albumName;
  final String relativePath;
  final bool usedFallback;

  const DownloadTarget({
    required this.albumName,
    required this.relativePath,
    required this.usedFallback,
  });
}
