import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// 液态玻璃按压形变与指针高光。
///
/// 数学与参数移植自 SaltUI 的 `GlassInteractionState`（Apache-2.0）：
/// 压力弹簧驱动整体收缩约 2%，位移弹簧让控件跟随指针轻微偏移，
/// 松手回弹；白色径向高光跟随鼠标悬停或按压点。
class GlassInteractionController extends ChangeNotifier {
  // 与 Compose Spring.StiffnessMedium / StiffnessMediumLow 一致。
  static const double _stiffnessMedium = 1500;
  static const double _stiffnessMediumLow = 400;

  bool _pressed = false;
  bool _animating = false;
  bool _reducedMotion = false;
  Offset _origin = Offset.zero;
  Size _size = Size.zero;

  double _pressure = 0;
  double _pressureVelocity = 0;
  Offset _displacement = Offset.zero;
  Offset _velocity = Offset.zero;
  Offset _target = Offset.zero;

  double _scale = 1;
  Offset _translation = Offset.zero;
  Offset _pivot = Offset.zero;
  Offset? _hoverPosition;

  Ticker? _ticker;
  Duration? _lastElapsed;

  double get scale => _scale;
  Offset get translation => _translation;
  Offset get pivot => _pivot;
  Offset? get hoverPosition => _hoverPosition;

  double get lightStrength => _pressed && !_animating && _scale == 1
      ? 1
      : _pressure.clamp(0.0, 1.0);

  bool press(Offset position, Size size, {bool reducedMotion = false}) {
    if (!position.isFinite || size.width <= 0 || size.height <= 0) {
      return false;
    }
    _reducedMotion = reducedMotion;
    _pressed = true;
    _origin = position;
    _size = size;
    _updatePivot(position);
    _target = Offset.zero;
    _requestAnimation();
    notifyListeners();
    return true;
  }

  void move(Offset position) {
    if (!_pressed || !position.isFinite) return;
    _updatePivot(position);
    final Offset delta = (position - _origin) / _size.height;
    _target = Offset(_tanh(delta.dx * 0.65), _tanh(delta.dy * 0.65));
    _requestAnimation();
    notifyListeners();
  }

  void release({bool cancelled = false, Offset? position}) {
    if (!_pressed) return;
    if (position != null) move(position);
    _pressed = false;
    // 快速轻点可能在压力弹簧启动前就松开，补一点冲量让回弹可见。
    if (!cancelled && _pressure < 0.15) {
      _pressureVelocity += 7;
    }
    _target = Offset.zero;
    _requestAnimation();
    notifyListeners();
  }

  void updateHover(Offset position, Size size) {
    if (!position.isFinite) return;
    _size = size;
    final Offset? next =
        position.dx >= 0 &&
                position.dy >= 0 &&
                position.dx <= size.width &&
                position.dy <= size.height
            ? position
            : null;
    if (next != _hoverPosition) {
      _hoverPosition = next;
      notifyListeners();
    }
  }

  void clearHover() {
    if (_hoverPosition == null) return;
    _hoverPosition = null;
    notifyListeners();
  }

  void _updatePivot(Offset position) {
    final Offset local = position - _translation;
    _pivot = Offset(
      local.dx.clamp(0.0, _size.width),
      local.dy.clamp(0.0, _size.height),
    );
  }

  void _requestAnimation() {
    final bool needs = !_isSettled();
    if (_reducedMotion) {
      _stopMotion();
      _animating = false;
      return;
    }
    if (needs && !_animating) {
      _start();
    }
    _animating = needs;
    if (!needs) _ticker?.stop();
  }

  void _start() {
    _animating = true;
    _lastElapsed = null;
    (_ticker ??= Ticker(_onTick)).start();
  }

  void _onTick(Duration elapsed) {
    final Duration? last = _lastElapsed;
    final double seconds = last == null
        ? 1 / 120
        : (elapsed - last).inMicroseconds / 1000000;
    _lastElapsed = elapsed;
    if (!seconds.isFinite || seconds <= 0) return;
    _advance(seconds);
    notifyListeners();
    if (!_animating) _ticker?.stop();
  }

  void _advance(double seconds) {
    if (!seconds.isFinite || seconds <= 0) return;
    _advancePressure(seconds);
    _advanceDisplacement(seconds);
    if (_isSettled()) {
      _pressure = _pressed ? 1 : 0;
      _pressureVelocity = 0;
      _displacement = _target;
      _velocity = Offset.zero;
      _animating = false;
    }
    final double height = _size.height;
    _translation = Offset(
      _displacement.dx * height * 0.13,
      _displacement.dy * height * 0.09,
    );
    _scale = math.max(1 - _pressure * 0.02, 0.01);
  }

  void _advancePressure(double seconds) {
    final double frequency = math.sqrt(
      _pressed ? _stiffnessMedium : _stiffnessMediumLow,
    );
    final double damping = _pressed ? 0.82 : 0.72;
    final double target = _pressed ? 1 : 0;
    final double decayRate = frequency * damping;
    final double angularRate = frequency * math.sqrt(1 - damping * damping);
    final double distance = _pressure - target;
    final double sineCoefficient =
        (_pressureVelocity + distance * decayRate) / angularRate;
    final double angle = angularRate * seconds;
    final double decay = math.exp(-decayRate * seconds);
    final double sine = math.sin(angle);
    final double cosine = math.cos(angle);
    final double wave = distance * cosine + sineCoefficient * sine;
    _pressureVelocity = decay *
        (-decayRate * wave -
            distance * angularRate * sine +
            sineCoefficient * angularRate * cosine);
    _pressure = target + decay * wave;
  }

  void _advanceDisplacement(double seconds) {
    final double frequency = _pressed ? 38 : 26;
    final double damping = _pressed ? 0.72 : 0.55;
    final double decayRate = frequency * damping;
    final double angularRate = frequency * math.sqrt(1 - damping * damping);
    final double distanceX = _displacement.dx - _target.dx;
    final double distanceY = _displacement.dy - _target.dy;
    final double sineX = (_velocity.dx + distanceX * decayRate) / angularRate;
    final double sineY = (_velocity.dy + distanceY * decayRate) / angularRate;
    final double angle = angularRate * seconds;
    final double decay = math.exp(-decayRate * seconds);
    final double sine = math.sin(angle);
    final double cosine = math.cos(angle);
    final double waveX = distanceX * cosine + sineX * sine;
    final double waveY = distanceY * cosine + sineY * sine;
    _velocity = Offset(
      (waveX * -decayRate -
              distanceX * (angularRate * sine) +
              sineX * (angularRate * cosine)) *
          decay,
      (waveY * -decayRate -
              distanceY * (angularRate * sine) +
              sineY * (angularRate * cosine)) *
          decay,
    );
    _displacement = Offset(
      _target.dx + waveX * decay,
      _target.dy + waveY * decay,
    );
  }

  void _stopMotion() {
    _pressure = 0;
    _pressureVelocity = 0;
    _displacement = Offset.zero;
    _velocity = Offset.zero;
    _target = Offset.zero;
    _translation = Offset.zero;
    _scale = 1;
    _ticker?.stop();
  }

  bool _isSettled() {
    final double pressureTarget = _pressed ? 1 : 0;
    return (_pressure - pressureTarget).abs() < 0.0001 &&
        _pressureVelocity.abs() < 0.003 &&
        (_displacement.dx - _target.dx).abs() < 0.0001 &&
        (_displacement.dy - _target.dy).abs() < 0.0001 &&
        _velocity.dx.abs() < 0.003 &&
        _velocity.dy.abs() < 0.003;
  }

  static double _tanh(double x) {
    if (!x.isFinite) return x.sign;
    if (x > 10) return 1;
    if (x < -10) return -1;
    final double e = math.exp(2 * x);
    return (e - 1) / (e + 1);
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _ticker = null;
    super.dispose();
  }
}

/// 给玻璃控件接入按压形变：命中区域保持原位，只有视觉随弹簧移动。
class GlassInteractive extends StatefulWidget {
  const GlassInteractive({
    super.key,
    required this.controller,
    required this.child,
  });

  final GlassInteractionController controller;
  final Widget child;

  @override
  State<GlassInteractive> createState() => _GlassInteractiveState();
}

class _GlassInteractiveState extends State<GlassInteractive> {
  final GlobalKey _childKey = GlobalKey();
  Size _size = Size.zero;

  Size _surfaceSize() {
    final RenderObject? renderObject =
        _childKey.currentContext?.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      _size = renderObject.size;
    }
    return _size;
  }

  @override
  Widget build(BuildContext context) {
    final bool reducedMotion = MediaQuery.disableAnimationsOf(context);
    return MouseRegion(
      onHover: (PointerHoverEvent event) =>
          widget.controller.updateHover(event.localPosition, _surfaceSize()),
      onExit: (_) => widget.controller.clearHover(),
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (PointerDownEvent event) => widget.controller.press(
          event.localPosition,
          _surfaceSize(),
          reducedMotion: reducedMotion,
        ),
        onPointerMove: (PointerMoveEvent event) =>
            widget.controller.move(event.localPosition),
        onPointerUp: (PointerUpEvent event) =>
            widget.controller.release(position: event.localPosition),
        onPointerCancel: (_) => widget.controller.release(cancelled: true),
        child: ListenableBuilder(
          listenable: widget.controller,
          child: KeyedSubtree(key: _childKey, child: widget.child),
          builder: (BuildContext context, Widget? child) {
            double scale = widget.controller.scale;
            Offset translation = widget.controller.translation;
            if (!scale.isFinite || !translation.dx.isFinite ||
                !translation.dy.isFinite) {
              scale = 1;
              translation = Offset.zero;
            }
            final Size size = _surfaceSize();
            final Offset pivot = widget.controller.pivot;
            final Alignment alignment = size.width <= 0 || size.height <= 0
                ? Alignment.center
                : Alignment(
                    pivot.dx / size.width * 2 - 1,
                    pivot.dy / size.height * 2 - 1,
                  );
            return Transform.translate(
              offset: translation,
              transformHitTests: false,
              child: Transform.scale(
                scale: scale,
                alignment: alignment,
                transformHitTests: false,
                child: child,
              ),
            );
          },
        ),
      ),
    );
  }
}

/// 玻璃表面的白色径向高光（悬停 / 按压），画在表面内并裁剪为胶囊。
class GlassInteractionLightPainter extends CustomPainter {
  GlassInteractionLightPainter({
    required this.interaction,
    this.dark = false,
  }) : super(repaint: interaction);

  final GlassInteractionController interaction;
  final bool dark;

  static const Cubic _linearOutSlowIn = Cubic(0.0, 0.0, 0.2, 1.0);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final double progress =
        _linearOutSlowIn.transform(interaction.lightStrength);
    final Offset? hover = interaction.hoverPosition;
    final Offset? center = hover != null
        ? Offset.lerp(hover, interaction.pivot, progress)
        : (progress > 0 ? interaction.pivot : null);
    if (center == null) return;

    final double minDimension = size.shortestSide;
    final double hoverRadius = minDimension * 0.9;
    final double pressedRadius = minDimension * 1.4;
    final double pressedAlpha = dark ? 0.10 : 0.06;
    final double hoverAlpha = pressedAlpha * 0.25;
    final double restingAlpha = hover != null ? hoverAlpha : 0;
    final double alpha = restingAlpha + (pressedAlpha - restingAlpha) * progress;
    final double radius = hoverRadius + (pressedRadius - hoverRadius) * progress;
    if (radius <= 0 || alpha <= 0) return;

    final Paint paint = Paint()
      ..shader = RadialGradient(
        colors: [
          Colors.white.withValues(alpha: alpha),
          Colors.white.withValues(alpha: 0.35 * alpha),
          Colors.white.withValues(alpha: 0),
        ],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    final Path outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(size.height / 2),
        ),
      );
    canvas.save();
    canvas.clipPath(outline);
    canvas.drawRect(Offset.zero & size, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant GlassInteractionLightPainter oldDelegate) =>
      oldDelegate.interaction != interaction || oldDelegate.dark != dark;
}
