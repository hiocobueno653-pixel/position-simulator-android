import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// 全局玻璃材质偏好：由 AppShell 根据“减少透明效果”设置注入。
class IosGlassScope extends InheritedWidget {
  final bool reduceTransparency;
  final bool hapticFeedback;
  const IosGlassScope({
    super.key,
    required this.reduceTransparency,
    this.hapticFeedback = true,
    required super.child,
  });

  static bool reduced(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IosGlassScope>()
          ?.reduceTransparency ??
      false;

  static bool hapticEnabled(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IosGlassScope>()
          ?.hapticFeedback ??
      true;

  @override
  bool updateShouldNotify(covariant IosGlassScope oldWidget) =>
      oldWidget.reduceTransparency != reduceTransparency ||
      oldWidget.hapticFeedback != hapticFeedback;
}

/// 统一的触感反馈入口，遵守“触感反馈”开关。
void iosHaptic(BuildContext context, {bool selection = true}) {
  if (!IosGlassScope.hapticEnabled(context)) return;
  if (selection) {
    HapticFeedback.selectionClick();
  } else {
    HapticFeedback.lightImpact();
  }
}

/// iOS 26 Liquid Glass 材质表面：
/// 真实背景模糊 + 半透明着色 + 顶部高光渐变描边 + 柔和多层投影。
class LiquidGlassSurface extends StatelessWidget {
  final Widget child;
  final double radius;
  final double blur;
  final Color? tint;
  final EdgeInsetsGeometry padding;
  final bool elevated;
  final double borderOpacity;

  const LiquidGlassSurface({
    super.key,
    required this.child,
    this.radius = 22,
    this.blur = 22,
    this.tint,
    this.padding = const EdgeInsets.all(16),
    this.elevated = true,
    this.borderOpacity = 0.85,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotionOf(context);
    final solid = IosGlassScope.reduced(context);
    final surfaceColor = tint ?? Colors.white.withValues(alpha: solid ? 0.98 : 0.82);
    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(Colors.white.withValues(alpha: 0.28), surfaceColor),
            surfaceColor,
          ],
        ),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: Colors.white.withValues(alpha: borderOpacity),
          width: 0.9,
        ),
      ),
      child: child,
    );
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color: const Color(0x14000000),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                  spreadRadius: -4,
                ),
                BoxShadow(
                  color: const Color(0x0D000000),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: blur <= 0 || reduce || solid
            ? content
            : BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
                child: content,
              ),
      ),
    );
  }
}

/// 带弹簧缩放反馈的可点击区域：按下即缩，松开弹性回弹，模拟 iOS 触控质感。
class LiquidPressable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final double pressedScale;
  final bool splashes;
  final String? feedback;

  const LiquidPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = 16,
    this.pressedScale = 0.96,
    this.splashes = true,
    this.feedback,
  });

  @override
  State<LiquidPressable> createState() => _LiquidPressableState();
}

class _LiquidPressableState extends State<LiquidPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _press = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
    reverseDuration: const Duration(milliseconds: 320),
  );

  @override
  void dispose() {
    _press.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (pressed) {
      _press.forward();
    } else {
      _press.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null;
    final reduce = reduceMotionOf(context);
    final child = AnimatedBuilder(
      animation: _press,
      builder: (context, c) {
        final t = reduce ? 0.0 : _press.value;
        final scale = 1 - (1 - widget.pressedScale) * t;
        return Transform.scale(scale: scale, child: c);
      },
      child: widget.child,
    );
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(widget.radius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: enabled
            ? () {
                iosHaptic(
                  context,
                  selection: widget.feedback != null,
                );
                widget.onTap?.call();
              }
            : null,
        onLongPress: widget.onLongPress,
        onTapDown: (_) => _setPressed(true),
        onTapUp: (_) => _setPressed(false),
        onTapCancel: () => _setPressed(false),
        splashColor: widget.splashes
            ? Palette.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        highlightColor: Colors.transparent,
        borderRadius: BorderRadius.circular(widget.radius),
        child: child,
      ),
    );
  }
}

/// 水滴 / 水波涟漪：点击或切换时扩散、带表面张力回弹的圆环。
class DropletRipple extends StatefulWidget {
  final Offset? origin;
  final Color color;
  final double maxRadius;
  final Duration duration;
  final int waves;
  final VoidCallback? onCompleted;

  const DropletRipple({
    super.key,
    this.origin,
    this.color = Palette.primary,
    this.maxRadius = 80,
    this.duration = IosDurations.ripple,
    this.waves = 3,
    this.onCompleted,
  });

  @override
  State<DropletRipple> createState() => _DropletRippleState();
}

class _DropletRippleState extends State<DropletRipple>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
  );

  @override
  void initState() {
    super.initState();
    _controller
      ..addStatusListener((s) {
        if (s == AnimationStatus.completed) widget.onCompleted?.call();
      })
      ..forward();
  }

  @override
  void didUpdateWidget(covariant DropletRipple oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.origin != widget.origin) {
      _controller
        ..reset()
        ..forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (reduceMotionOf(context)) return const SizedBox.shrink();
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final p = _controller.value;
          final origin = widget.origin ?? Offset.zero;
          return CustomPaint(
            painter: _DropletRipplePainter(
              progress: p,
              origin: origin,
              color: widget.color,
              maxRadius: widget.maxRadius,
              waves: widget.waves,
            ),
            size: Size.infinite,
          );
        },
      ),
    );
  }
}

class _DropletRipplePainter extends CustomPainter {
  final double progress;
  final Offset origin;
  final Color color;
  final double maxRadius;
  final int waves;

  _DropletRipplePainter({
    required this.progress,
    required this.origin,
    required this.color,
    required this.maxRadius,
    required this.waves,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0 || progress >= 1) return;
    final eased = Curves.easeOutCubic.transform(progress);
    for (var i = 0; i < waves; i++) {
      final delay = i * 0.14;
      final t = ((progress - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final radius = CurveTween(curve: const SpringCurve(stiffness: 240, damping: 16))
              .transform(t) *
          (maxRadius * (1 - i * 0.18));
      final opacity = (1 - t) * (0.42 - i * 0.1);
      if (opacity <= 0) continue;
      // 水滴表面张力带来的轻微非正圆变形
      final wobble = math.sin(t * math.pi * 3 + i) * 0.035 * (1 - t);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * (1 - t * 0.5)
        ..color = color.withValues(alpha: opacity)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.5);
      final rect = Rect.fromCenter(
        center: origin,
        width: radius * 2 * (1 + wobble),
        height: radius * 2 * (1 - wobble),
      );
      canvas.drawOval(rect, paint);
    }
    // 中心水滴填充的柔和光晕
    final fillT = (progress * 2.2).clamp(0.0, 1.0);
    final fillOpacity = (1 - fillT) * 0.18;
    if (fillOpacity > 0) {
      final grad = RadialGradient(
        colors: [
          color.withValues(alpha: fillOpacity),
          color.withValues(alpha: 0),
        ],
      );
      final r = maxRadius * 0.7 * CurveTween(curve: Curves.easeOut).transform(fillT);
      canvas.drawCircle(
        origin,
        r,
        Paint()..shader = grad.createShader(Rect.fromCircle(center: origin, radius: r)),
      );
      canvas.drawCircle(
        origin + Offset(0, -r * 0.15),
        r * 0.42,
        Paint()..color = Colors.white.withValues(alpha: fillOpacity * 1.4),
      );
    }
    // 细小的水珠飞溅（顶部少量）
    final splashT = ((progress - 0.18) / 0.6).clamp(0.0, 1.0);
    if (splashT > 0 && splashT < 1) {
      for (var k = 0; k < 4; k++) {
        final angle = -math.pi / 2 + (k - 1.5) * 0.45;
        final dist = maxRadius * (0.45 + splashT * 0.55);
        final pos = origin + Offset(math.cos(angle) * dist, math.sin(angle) * dist);
        final r = (1 - splashT) * 2.4;
        if (r <= 0.2) continue;
        canvas.drawCircle(
          pos,
          r,
          Paint()..color = color.withValues(alpha: (1 - splashT) * 0.4),
        );
      }
    }
    // 未使用的 eased 保留以兼容意图
    assert(eased >= 0);
  }

  @override
  bool shouldRepaint(covariant _DropletRipplePainter old) =>
      old.progress != progress ||
      old.origin != origin ||
      old.color != color ||
      old.maxRadius != maxRadius ||
      old.waves != waves;
}

/// 水滴形指示器（底部选中高亮、按钮焦点）。
class WaterDropIndicator extends StatelessWidget {
  final double width;
  final double height;
  final Color color;
  const WaterDropIndicator({
    super.key,
    this.width = 44,
    this.height = 30,
    this.color = Palette.primary,
  });

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(width, height),
        painter: _WaterDropPainter(color: color),
      );
}

class _WaterDropPainter extends CustomPainter {
  final Color color;
  _WaterDropPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    final w = size.width;
    final h = size.height;
    // 起点：顶部水滴尖，平滑过渡到圆润底部
    path.moveTo(w / 2, 0);
    path.cubicTo(
      w * 0.78,
      h * 0.28,
      w * 0.96,
      h * 0.46,
      w * 0.96,
      h * 0.64,
    );
    path.cubicTo(w * 0.96, h * 0.86, w * 0.72, h, w / 2, h);
    path.cubicTo(w * 0.28, h, w * 0.04, h * 0.86, w * 0.04, h * 0.64);
    path.cubicTo(w * 0.04, h * 0.46, w * 0.22, h * 0.28, w / 2, 0);
    path.close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.72), color],
        ).createShader(Offset.zero & size),
    );
    // 水滴高光
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(w * 0.38, h * 0.55),
        width: w * 0.18,
        height: h * 0.3,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.35),
    );
  }

  @override
  bool shouldRepaint(covariant _WaterDropPainter old) => old.color != color;
}

/// 液态玻璃悬浮底部标签栏：带滑动水滴指示器与点按水波。
class LiquidTabBar extends StatefulWidget {
  final int index;
  final List<LiquidTabItem> items;
  final ValueChanged<int> onChanged;

  const LiquidTabBar({
    super.key,
    required this.index,
    required this.items,
    required this.onChanged,
  });

  @override
  State<LiquidTabBar> createState() => _LiquidTabBarState();
}

class LiquidTabItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;
  const LiquidTabItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}

class _LiquidTabBarState extends State<LiquidTabBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _indicator = AnimationController(
    vsync: this,
    duration: IosMotion.tab,
    value: 1,
  );
  double _from = 0;
  double _to = 0;
  Offset? _rippleOrigin;

  @override
  void initState() {
    super.initState();
    _to = widget.index.toDouble();
    _from = _to;
  }

  @override
  void didUpdateWidget(covariant LiquidTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      _from = _to;
      _to = widget.index.toDouble();
      _indicator
        ..reset()
        ..forward();
    }
  }

  @override
  void dispose() {
    _indicator.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotionOf(context);
    final solid = IosGlassScope.reduced(context);
    final blurSigma = reduce || solid ? 0.0 : 28.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemWidth = constraints.maxWidth / widget.items.length;
        return ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
            child: Container(
              height: 64,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: solid ? 0.98 : 0.78),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.9),
                  width: 1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x26000000),
                    blurRadius: 28,
                    offset: Offset(0, 12),
                    spreadRadius: -6,
                  ),
                ],
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // 滑动的水滴选中胶囊
                  AnimatedBuilder(
                    animation: _indicator,
                    builder: (context, _) {
                      final t = reduce
                          ? 1.0
                          : const SpringCurve(stiffness: 380, damping: 22)
                              .transform(_indicator.value);
                      final left =
                          (_from + (_to - _from) * t) * itemWidth;
                      // 移动过程中的液态拉伸：距目标越远，横向越宽、高度越低
                      final stretch =
                          math.sin((1 - t).clamp(0.0, 1.0) * math.pi) *
                              (_from != _to ? 1 : 0);
                      final w = itemWidth * (0.62 + stretch * 0.14);
                      return Positioned(
                        left: left + (itemWidth - w) / 2,
                        top: 8 - stretch * 2,
                        child: Container(
                          width: w,
                          height: 48 + stretch * 3,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Palette.primary.withValues(alpha: 0.20),
                                Palette.primary.withValues(alpha: 0.12),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: Palette.primary.withValues(alpha: 0.18),
                            ),
                          ),
                          child: const SizedBox.shrink(),
                        ),
                      );
                    },
                  ),
                  if (_rippleOrigin != null)
                    Positioned.fill(
                      child: DropletRipple(
                        origin: _rippleOrigin,
                        color: Palette.primary,
                        maxRadius: itemWidth * 0.72,
                        onCompleted: () {
                          if (mounted) setState(() => _rippleOrigin = null);
                        },
                      ),
                    ),
                  Row(
                    children: [
                      for (var i = 0; i < widget.items.length; i++)
                        Expanded(child: _tab(i, itemWidth)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _tab(int i, double itemWidth) {
    final item = widget.items[i];
    final active = widget.index == i;
    return Semantics(
      button: true,
      selected: active,
      label: item.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) {
          setState(() => _rippleOrigin = d.localPosition + Offset(i * itemWidth, 0));
        },
        onTap: () {
          if (i == widget.index) return;
          iosHaptic(context);
          widget.onChanged(i);
        },
        child: SizedBox(
          height: 64,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: active ? 1.0 : 0.0),
            duration: IosDurations.quick,
            curve: IosMotion.bouncy,
            builder: (context, t, _) {
              final color = Color.lerp(
                Palette.secondaryLabel,
                Palette.primary,
                t.clamp(0.0, 1.0),
              )!;
              return Transform.scale(
                scale: 1 + t * 0.06,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      active ? item.activeIcon : item.icon,
                      color: color,
                      size: 24,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: color,
                        letterSpacing: 0.1,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
