import 'dart:math' as math;
import 'dart:typed_data';

import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/material.dart';

import 'glass_interaction.dart';
import 'preview_theme.dart';

/// 液态玻璃效果封装。
///
/// 底层使用 [fluid_glass] —— Kyant0/AndroidLiquidGlass（backdrop）的 Flutter
/// 移植，折射 / 色散 / 高光数学与原 AGSL 着色器一致，参数含义相同：
/// `lens(折射高度, 折射强度, depthEffect: 厚玻璃感, chromaticAberration: 棱镜色散)`。
///
/// 观感对齐 SaltUI（Haze Glass）与 AndroidLiquidGlass：
/// - 高透视、低模糊（4dp），底图色块与明暗边界保持可辨；
/// - 边缘强折射（20/40）把内部内容折向边界形成液态鼓包；
/// - 表面只叠均匀白雾，上下内缘 1dp 细亮唇 + 极轻内阴影/投影；
/// - 按压/悬停使用 SaltUI 的弹簧形变与指针高光。
///
/// Web 与 Skia 后端没有运行时 shader（`ImageFilter.shader` 不可用），
/// 这里按 `refraction.frag` 的 SDF 位移场在纯 Canvas 上做分片仿射采样，
/// 保证预览与 Impeller 真机观感一致。
abstract final class GalleryGlass {
  /// 边缘折射带宽度（与 [floatingBar] 的 lens 高度一致）。
  static const double _refractionHeight = 20;

  /// 边缘采样点向内的最大位移（与 [floatingBar] 的 lens amount 一致）。
  static const double _refractionAmount = 40;

  /// 折射带按距边缘的归一化距离划分的环带（越靠边越密：
  /// circleMap 在 x→1 附近斜率趋于无穷，位移变化集中在最外圈）。
  static const List<double> _bandStops = [
    0.0,
    0.03,
    0.09,
    0.19,
    0.34,
    0.52,
    0.72,
    1.0,
  ];

  /// 每个圆角按角度切分的扇区数，用于贴合径向弯折。
  static const int _cornerWedges = 3;

  static bool get _usesShadedRim =>
      isRuntimeShaderSupported() &&
      GlassDeviceTier.instance.quality.hasShadedRim;

  /// 悬浮玻璃条（底部导航、工具栏、按钮）：通透、折射明显的液态玻璃。
  ///
  /// 对齐 AndroidLiquidGlass / SaltUI 的配方：vibrancy 提饱和 + 低模糊
  /// 保留底图信息 + 边缘 lens 折射，表面只叠均匀白色薄雾与上下亮唇，
  /// 不用大面积斜向反光（那会变成磨砂亚克力）。
  static void floatingBar(BackdropEffectScope scope) {
    scope
      ..vibrancy()
      ..blur(4)
      ..lens(
        _refractionHeight,
        _refractionAmount,
        depthEffect: true,
      );
  }

  /// 弹层玻璃（菜单、弹层）：雾面稍厚，折射收敛，保证文字可读。
  static void menuPanel(BackdropEffectScope scope) {
    scope
      ..vibrancy()
      ..blur(5)
      ..lens(16, 28, depthEffect: true);
  }

  /// 胶囊控件的背板采样（边缘折射由 fluid_glass 的 lens 或本文件的回退完成）。
  static void capsuleBackdrop(
    BackdropDrawContext context,
    void Function() drawBackdrop,
  ) {
    _drawBackdropLens(context, drawBackdrop, context.size.height / 2);
  }

  /// 圆角面板的背板采样。
  static void panelBackdrop(
    BackdropDrawContext context,
    void Function() drawBackdrop,
    double radius,
  ) {
    _drawBackdropLens(context, drawBackdrop, radius);
  }

  /// 无 shader 时手绘镜面亮边（左上、右下最亮）与极细暗边，勾勒玻璃厚度。
  static void capsuleRim(Canvas canvas, Size size) {
    _paintFallbackRim(canvas, size, size.height / 2);
  }

  /// 圆角面板的无 shader 亮边。
  static void panelRim(Canvas canvas, Size size, double radius) {
    _paintFallbackRim(canvas, size, radius);
  }

  /// 玻璃表面叠层：均匀白色薄雾，画在内容之下。
  static void paintSurface(Canvas canvas, Size size, Color tint) {
    canvas.drawRect(Offset.zero & size, Paint()..color = tint);
  }

  /// 复刻 `refraction.frag`：
  /// `refractedCoord = coord - circleMap(1 - s/h) * amount * grad`。
  ///
  /// 有运行时光照 shader 时由 fluid_glass 的 lens 处理背板，这里只需原样绘制；
  /// 无 shader（Web/Skia）时把边缘折射带切成小块，每块按 shader 位移场求出
  /// 「内容 → 屏幕」仿射变换后重绘底图；边缘处位移大于环带宽度，会像真透镜
  /// 一样产生镜像折返，折射带以外的区域保持 1:1。
  static void _drawBackdropLens(
    BackdropDrawContext context,
    void Function() drawBackdrop,
    double radius,
  ) {
    final Size size = context.size;
    final Canvas canvas = context.canvas;
    if (size.isEmpty) return;

    drawBackdrop();

    if (isRuntimeShaderSupported() &&
        context.quality.hasRefraction &&
        GlassDeviceTier.instance.quality.hasRefraction) {
      return;
    }

    final _LensGeometry lens = _LensGeometry(size, radius);
    if (lens.band <= 0 || lens.radius <= 0) return;

    // 从内圈向外圈绘制：外圈带略微盖住内圈，避免相邻环带间出现发缝。
    for (int i = _bandStops.length - 2; i >= 0; i--) {
      final double s0 = _bandStops[i] * lens.band;
      final double s1 = _bandStops[i + 1] * lens.band;
      _drawStraightBands(canvas, lens, s0, s1, drawBackdrop);
      _drawCornerBands(canvas, lens, s0, s1, drawBackdrop);
    }
  }

  static void _drawStraightBands(
    Canvas canvas,
    _LensGeometry lens,
    double s0,
    double s1,
    void Function() drawBackdrop,
  ) {
    final double w = lens.size.width;
    final double h = lens.size.height;
    final double r = lens.radius;
    if (w > r * 2) {
      _drawStraightCell(
        canvas,
        lens,
        Rect.fromLTRB(r, s0, w - r, s1),
        drawBackdrop,
      );
      _drawStraightCell(
        canvas,
        lens,
        Rect.fromLTRB(r, h - s1, w - r, h - s0),
        drawBackdrop,
      );
    }
    if (h > r * 2) {
      _drawStraightCell(
        canvas,
        lens,
        Rect.fromLTRB(s0, r, s1, h - r),
        drawBackdrop,
      );
      _drawStraightCell(
        canvas,
        lens,
        Rect.fromLTRB(w - s1, r, w - s0, h - r),
        drawBackdrop,
      );
    }
  }

  static void _drawStraightCell(
    Canvas canvas,
    _LensGeometry lens,
    Rect rect,
    void Function() drawBackdrop,
  ) {
    if (rect.width <= 0 || rect.height <= 0) return;
    _drawRefractedCell(
      canvas,
      Path()..addRect(rect.inflate(0.3)),
      lens,
      [rect.topLeft, rect.topRight, rect.bottomLeft],
      drawBackdrop,
    );
  }

  static void _drawCornerBands(
    Canvas canvas,
    _LensGeometry lens,
    double s0,
    double s1,
    void Function() drawBackdrop,
  ) {
    final double r = lens.radius;
    final double outer = r - s0;
    if (outer <= 0) return;
    final double inner = math.max(0.0, r - s1);
    final double w = lens.size.width;
    final double h = lens.size.height;
    final List<(Offset, double, double)> corners = [
      (Offset(r, r), math.pi, math.pi * 1.5),
      (Offset(w - r, r), math.pi * 1.5, math.pi * 2),
      (Offset(w - r, h - r), 0, math.pi * 0.5),
      (Offset(r, h - r), math.pi * 0.5, math.pi),
    ];
    for (final (Offset center, double start, double end) in corners) {
      final double sweep = end - start;
      for (int j = 0; j < _cornerWedges; j++) {
        final double a0 = start + sweep * j / _cornerWedges;
        final double a1 = start + sweep * (j + 1) / _cornerWedges;
        final Offset unit0 = Offset(math.cos(a0), math.sin(a0));
        final Offset unit1 = Offset(math.cos(a1), math.sin(a1));
        final Path clip = _sector(
          center,
          outer + 0.3,
          math.max(0.0, inner - 0.3),
          a0 - 0.012,
          a1 + 0.012,
        );
        _drawRefractedCell(
          canvas,
          clip,
          lens,
          [center + unit0 * outer, center + unit1 * outer, center + unit0 * inner],
          drawBackdrop,
        );
      }
    }
  }

  static Path _sector(
    Offset center,
    double outer,
    double inner,
    double a0,
    double a1,
  ) {
    const int segments = 4;
    final Path path = Path();
    for (int k = 0; k <= segments; k++) {
      final double a = a0 + (a1 - a0) * k / segments;
      final Offset point = center + Offset(math.cos(a), math.sin(a)) * outer;
      if (k == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    for (int k = segments; k >= 0; k--) {
      final double a = a0 + (a1 - a0) * k / segments;
      final Offset point = center + Offset(math.cos(a), math.sin(a)) * inner;
      path.lineTo(point.dx, point.dy);
    }
    path.close();
    return path;
  }

  /// 由三个屏幕点及其折射后的内容点求出「内容 → 屏幕」仿射矩阵，
  /// 裁剪到 [clip] 后按该矩阵重绘底图；折返处矩阵行列式为负（镜像）。
  static void _drawRefractedCell(
    Canvas canvas,
    Path clip,
    _LensGeometry lens,
    List<Offset> screenPoints,
    void Function() drawBackdrop,
  ) {
    final Offset s0 = screenPoints[0];
    final Offset s1 = screenPoints[1];
    final Offset s2 = screenPoints[2];
    final Offset c0 = lens.refract(s0);
    final Offset c1 = lens.refract(s1);
    final Offset c2 = lens.refract(s2);
    final Offset a1 = c1 - c0;
    final Offset a2 = c2 - c0;
    final double det = a1.dx * a2.dy - a1.dy * a2.dx;
    if (det.abs() < 1e-4) return;
    final Offset b1 = s1 - s0;
    final Offset b2 = s2 - s0;
    final double m00 = (b1.dx * a2.dy - b2.dx * a1.dy) / det;
    final double m01 = (b2.dx * a1.dx - b1.dx * a2.dx) / det;
    final double m10 = (b1.dy * a2.dy - b2.dy * a1.dy) / det;
    final double m11 = (b2.dy * a1.dx - b1.dy * a2.dx) / det;
    final double tx = s0.dx - (m00 * c0.dx + m01 * c0.dy);
    final double ty = s0.dy - (m10 * c0.dx + m11 * c0.dy);
    final Float64List matrix = Float64List.fromList([
      m00, m10, 0, 0, //
      m01, m11, 0, 0, //
      0, 0, 1, 0, //
      tx, ty, 0, 1, //
    ]);
    canvas.save();
    canvas.clipPath(clip);
    canvas.transform(matrix);
    drawBackdrop();
    canvas.restore();
  }

  /// 无 shader 时手绘 SaltUI / Haze 风格边缘：仅在上下内缘画 1dp 亮唇
  /// （中间亮、向圆角淡出），外侧叠极轻的轮廓暗影，左右不描边。
  static void _paintFallbackRim(Canvas canvas, Size size, double radius) {
    if (_usesShadedRim || size.isEmpty) return;
    final double r = radius.clamp(0.0, size.shortestSide / 2);
    final Rect rect = Offset.zero & size;
    final Path outline = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(r)));

    // SaltUI glassRimHighlight：1dp 细线，顶部 0→25% 淡出，底部 75%→100% 提亮，
    // 峰值仅 35% 白；不要叠发光/plus，否则在明亮底图上会烧成硬白边。
    final Shader lipShader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        Color(0x59FFFFFF),
        Color(0x00FFFFFF),
        Color(0x00FFFFFF),
        Color(0x4DFFFFFF),
      ],
      stops: [0.0, 0.25, 0.75, 1.0],
    ).createShader(rect);

    final double inset = 0.5;
    final Path lipPath = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          rect.deflate(inset),
          Radius.circular(math.max(0, r - inset)),
        ),
      );

    final Paint contourPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.8)
      ..color = const Color(0x14000000);
    final Paint lipPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = lipShader;

    canvas.save();
    canvas.clipPath(outline);
    canvas.drawPath(outline, contourPaint);
    canvas.drawPath(lipPath, lipPaint);
    canvas.restore();
  }
}

/// `refraction.frag` 的 SDF 折射位移场（纯 Dart 复刻，供无 shader 回退使用）。
class _LensGeometry {
  _LensGeometry(this.size, double cornerRadius)
      : half = Offset(size.width / 2, size.height / 2),
        radius = cornerRadius.clamp(0.0, size.shortestSide / 2) {
    band = math.min(GalleryGlass._refractionHeight, size.shortestSide / 2);
    amount =
        GalleryGlass._refractionAmount * (band / GalleryGlass._refractionHeight);
  }

  final Size size;
  final Offset half;
  final double radius;
  late final double band;
  late final double amount;

  /// 屏幕点 [point] 在 shader 里实际采样的底图位置。
  Offset refract(Offset point) {
    final Offset centered = point - half;
    final double inside = -_sdRoundedRect(centered, half, radius);
    if (inside >= band) return point;

    // shader 给 lens 传入的是 -amount：负位移沿外法线即向内采样。
    final double displacement = -amount * _circleMap(1.0 - inside / band);
    final Offset shapeGrad = _gradSdRoundedRect(
      centered,
      half,
      math.min(radius * 1.5, math.min(half.dx, half.dy)),
    );
    final double radialLength = centered.distance;
    final Offset radialGrad =
        radialLength > 1e-6 ? centered / radialLength : Offset.zero;
    final Offset grad = shapeGrad + radialGrad;
    final double gradLength = grad.distance;
    if (gradLength <= 1e-6) return point;
    return point + grad * (displacement / gradLength);
  }

  static double _sdRoundedRect(Offset p, Offset half, double radius) {
    final Offset corner = Offset(
      p.dx.abs() - (half.dx - radius),
      p.dy.abs() - (half.dy - radius),
    );
    final double outside =
        Offset(math.max(corner.dx, 0), math.max(corner.dy, 0)).distance -
            radius;
    final double inside = math.min(math.max(corner.dx, corner.dy), 0);
    return outside + inside;
  }

  static Offset _gradSdRoundedRect(Offset p, Offset half, double radius) {
    final Offset corner = Offset(
      p.dx.abs() - (half.dx - radius),
      p.dy.abs() - (half.dy - radius),
    );
    final Offset sign = Offset(p.dx.sign, p.dy.sign);
    if (corner.dx >= 0 || corner.dy >= 0) {
      final double cx = math.max(corner.dx, 0);
      final double cy = math.max(corner.dy, 0);
      final double length = math.sqrt(cx * cx + cy * cy);
      if (length <= 1e-9) return Offset.zero;
      return Offset(sign.dx * cx / length, sign.dy * cy / length);
    }
    final double gradX = corner.dx >= corner.dy ? 1.0 : 0.0;
    return Offset(sign.dx * gradX, sign.dy * (1.0 - gradX));
  }

  static double _circleMap(double x) {
    final double c = x.clamp(0.0, 1.0);
    return 1.0 - math.sqrt(1.0 - c * c);
  }
}

Highlight? _capsuleHighlight() => _usesShadedRimGlobal()
    ? Highlight.standard.copyWith(
        width: 1.15,
        blurRadius: 0.45,
        alpha: 0.85,
      )
    : null;

bool _usesShadedRimGlobal() =>
    isRuntimeShaderSupported() &&
    GlassDeviceTier.instance.quality.hasShadedRim;

/// 胶囊形液态玻璃容器（底部导航、工具栏、圆形按钮）。
class GalleryGlassCapsule extends StatefulWidget {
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
  State<GalleryGlassCapsule> createState() => _GalleryGlassCapsuleState();
}

class _GalleryGlassCapsuleState extends State<GalleryGlassCapsule> {
  final GlassInteractionController _interaction = GlassInteractionController();

  @override
  void dispose() {
    _interaction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GlassInteractive(
      controller: _interaction,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          DrawBackdrop(
            backdrop: widget.backdrop,
            shape: () => const Capsule(),
            effects: GalleryGlass.floatingBar,
            highlight: _capsuleHighlight,
            shadow: _capsuleShadow,
            innerShadow: _capsuleInnerShadow,
            onDrawBackdrop: GalleryGlass.capsuleBackdrop,
            onDrawFront: GalleryGlass.capsuleRim,
            onDrawSurface: (Canvas canvas, Size size) =>
                GalleryGlass.paintSurface(canvas, size, widget.tint),
            isolateSurface: false,
            child: SizedBox(
              width: widget.width,
              height: widget.height,
              child: widget.child,
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: GlassInteractionLightPainter(interaction: _interaction),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

GlassShadow _capsuleShadow() => GlassShadow(
      radius: 18,
      offset: const Offset(0, 6),
      color: const Color(0x1F000000),
    );

GlassInnerShadow _capsuleInnerShadow() => GlassInnerShadow(
      radius: 4,
      offset: const Offset(0, 1),
      color: const Color(0x1F000000),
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
      highlight: _capsuleHighlight,
      shadow: _capsuleShadow,
      innerShadow: _capsuleInnerShadow,
      onDrawBackdrop: (BackdropDrawContext context, void Function() draw) =>
          GalleryGlass.panelBackdrop(context, draw, radius),
      onDrawFront: (Canvas canvas, Size size) =>
          GalleryGlass.panelRim(canvas, size, radius),
      onDrawSurface: (Canvas canvas, Size size) =>
          GalleryGlass.paintSurface(canvas, size, tint),
      isolateSurface: false,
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
