import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';

import 'preview_theme.dart';

/// 液态玻璃效果封装。
///
/// 底层使用 [fluid_glass] —— Kyant0/AndroidLiquidGlass（backdrop）的 Flutter
/// 移植，折射 / 色散 / 高光数学与原 AGSL 着色器一致，参数含义相同：
/// `lens(折射高度, 折射强度, depthEffect: 厚玻璃感, chromaticAberration: 棱镜色散)`。
abstract final class GalleryGlass {
  /// 悬浮玻璃条（底部导航、工具栏、搜索按钮）：液体玻璃质感，强模糊 + 边缘折射。
  static void floatingBar(BackdropEffectScope scope) {
    scope
      ..blur(24)
      ..lens(10, 16, depthEffect: true);
  }

  /// 弹层玻璃（菜单、弹层）：雾面更厚，折射收敛，保证文字可读。
  static void menuPanel(BackdropEffectScope scope) {
    scope
      ..blur(24)
      ..lens(6, 10);
  }
}

/// 胶囊形液态玻璃容器（底部导航、工具栏、圆形按钮）。
class GalleryGlassCapsule extends StatelessWidget {
  const GalleryGlassCapsule({
    super.key,
    required this.backdrop,
    required this.child,
    this.width,
    this.height,
    this.tint = GalleryPreviewColors.glassTint,
  });

  final LayerBackdrop backdrop;
  final Widget child;
  final double? width;
  final double? height;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return DrawBackdrop(
      backdrop: backdrop,
      shape: () => const Capsule(),
      effects: GalleryGlass.floatingBar,
      highlight: _capsuleHighlight,
      shadow: _capsuleShadow,
      onDrawSurface: (Canvas canvas, Size size) {
        final rect = Offset.zero & size;
        canvas.drawRect(rect, Paint()..color = tint);
        canvas.drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.0, 0.55, 1.0],
              colors: [
                Colors.white.withValues(alpha: 0.22),
                Colors.white.withValues(alpha: 0.0),
                Colors.white.withValues(alpha: 0.06),
              ],
            ).createShader(rect),
        );
      },
      child: SizedBox(width: width, height: height, child: child),
    );
  }
}

Highlight _capsuleHighlight() => Highlight(
      width: 0.9,
      blurRadius: 0.4,
      alpha: 0.9,
      style: HighlightStyle.plain,
    );

GlassShadow _capsuleShadow() => GlassShadow(
      radius: 24,
      offset: const Offset(0, 6),
      color: const Color(0x24000000),
    );

/// 大圆角液态玻璃面板（弹出菜单、浮层）。
class GalleryGlassPanel extends StatelessWidget {
  const GalleryGlassPanel({
    super.key,
    required this.backdrop,
    required this.child,
    this.width,
    this.radius = 28,
    this.tint = GalleryPreviewColors.menuTint,
  });

  final LayerBackdrop backdrop;
  final Widget child;
  final double? width;
  final double radius;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    return DrawBackdrop(
      backdrop: backdrop,
      shape: () => RoundedRectangle(radius),
      effects: GalleryGlass.menuPanel,
      onDrawSurface: (Canvas canvas, Size size) =>
          canvas.drawRect(Offset.zero & size, Paint()..color = tint),
      child: SizedBox(width: width, child: child),
    );
  }
}

/// 液态玻璃图标工具栏（查看页工具栏、多选操作栏）。
class GalleryGlassToolbar extends StatelessWidget {
  const GalleryGlassToolbar({
    super.key,
    required this.backdrop,
    required this.items,
    this.height = 74,
  });

  final LayerBackdrop backdrop;
  final List<(IconData, String, VoidCallback)> items;
  final double height;

  @override
  Widget build(BuildContext context) {
    return GalleryGlassCapsule(
      backdrop: backdrop,
      width: double.infinity,
      height: height,
      child: Row(
        children: [
          for (final (icon, label, onTap) in items)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 25, color: GalleryPreviewColors.textPrimary),
                    const SizedBox(height: 4),
                    Text(label, style: GalleryPreviewText.glassLabel),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
