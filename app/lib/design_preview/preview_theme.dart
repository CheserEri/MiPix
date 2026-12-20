import 'package:flutter/material.dart';

/// 新版界面设计令牌（设计稿为浅色风格）。
abstract final class GalleryPreviewColors {
  /// 页面底色：浅灰。
  static const Color background = Color(0xFFF4F4F5);

  /// 白色卡片。
  static const Color surface = Color(0xFFFFFFFF);

  /// 主文字。
  static const Color textPrimary = Color(0xFF1A1A1A);

  /// 次要文字。
  static const Color textSecondary = Color(0xFF8E8E93);

  /// 更弱的文字 / 图标。
  static const Color textTertiary = Color(0xFFB2B2B7);

  /// MIUI 蓝。
  static const Color accent = Color(0xFF3482FF);

  /// 填充底色（按钮 / 占位）。
  static const Color fill = Color(0xFFF2F2F4);

  /// 分割线。
  static const Color divider = Color(0xFFE8E8EA);

  /// 悬浮玻璃条的白色薄雾：保留通透感，底图色块和明暗可透出。
  static const Color glassTint = Color(0x52FFFFFF);

  /// 弹层玻璃的白色薄雾（略厚，保证长文案可读）。
  static const Color menuTint = Color(0xCCFFFFFF);

  /// 传输状态色（与真实应用胶囊配色一致）。
  static const Color statusUploading = Color(0xFFF59E0B);
  static const Color statusSuccess = Color(0xFF10B981);
  static const Color statusDanger = Color(0xFFEF4444);
  static const Color statusWaiting = Color(0xFF8E8E93);
  static const Color statusSkipped = Color(0xFF9CA3AF);
}

/// 新版 UI 的文字样式。
abstract final class GalleryPreviewText {
  /// 页面大标题（照片 / 相册 / 传输 / 已选择N项）。
  static const TextStyle largeTitle = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w700,
    color: GalleryPreviewColors.textPrimary,
    height: 1.15,
    letterSpacing: 0.2,
  );

  /// 板块标题（系统相册 / 我的相册 / SMB 相册 / 未同步 / 传输队列）。
  static const TextStyle sectionTitle = TextStyle(
    fontSize: 21,
    fontWeight: FontWeight.w700,
    color: GalleryPreviewColors.textPrimary,
  );

  /// 日期分组标题。
  static const TextStyle dateHeader = TextStyle(
    fontSize: 15.5,
    fontWeight: FontWeight.w600,
    color: GalleryPreviewColors.textPrimary,
  );

  /// 列表行标题（菜单 / 弹层）。
  static const TextStyle rowTitle = TextStyle(
    fontSize: 16.5,
    fontWeight: FontWeight.w500,
    color: GalleryPreviewColors.textPrimary,
  );

  /// 副标题 / 计数等弱化文字。
  static const TextStyle secondary = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: GalleryPreviewColors.textSecondary,
  );

  /// 玻璃组件上的图标标签。
  static const TextStyle glassLabel = TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
    color: GalleryPreviewColors.textPrimary,
    height: 1.1,
  );
}
