import 'dart:math' as math;

import 'package:fluid_glass/fluid_glass.dart';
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

/// Liquid Glass 材质表面（fluid_glass 着色器折射/模糊；无 Impeller 时自动回退到高斯模糊）。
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
    this.blur = 8,
    this.tint,
    this.padding = const EdgeInsets.all(16),
    this.elevated = true,
    this.borderOpacity = 0.85,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotionOf(context);
    final solid = IosGlassScope.reduced(context);
    if (reduce || solid) {
      return Container(
        padding: padding,
        decoration: BoxDecoration(
          color: tint ?? Colors.white.withValues(alpha: 0.98),
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Palette.separator, width: 0.5),
        ),
        child: child,
      );
    }
    return LiquidPanel(
      backdrop: nativeBackdrop,
      shape: RoundedRectangle(radius),
      surfaceColor: tint ?? Colors.white.withValues(alpha: 0.55),
      blurRadius: blur,
      refractionHeight: 14,
      refractionAmount: 18,
      showShadow: elevated,
      showHighlight: true,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// 带原生触感与按压回弹的可点击区域。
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
    duration: const Duration(milliseconds: 160),
    reverseDuration: const Duration(milliseconds: 260),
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _setPressed(true) : null,
      onTapUp: enabled ? (_) => _setPressed(false) : null,
      onTapCancel: enabled ? () => _setPressed(false) : null,
      onTap: enabled
          ? () {
              iosHaptic(context, selection: widget.feedback != null);
              widget.onTap?.call();
            }
          : null,
      onLongPress: widget.onLongPress,
      child: ClipRRect(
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
        builder: (context, _) => CustomPaint(
          painter: _DropletRipplePainter(
            progress: _controller.value,
            origin: widget.origin ?? Offset.zero,
            color: widget.color,
            maxRadius: widget.maxRadius,
            waves: widget.waves,
          ),
          size: Size.infinite,
        ),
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
    for (var i = 0; i < waves; i++) {
      final delay = i * 0.14;
      final t = ((progress - delay) / (1 - delay)).clamp(0.0, 1.0);
      if (t <= 0) continue;
      final radius =
          CurveTween(curve: const SpringCurve(stiffness: 240, damping: 16))
                  .transform(t) *
              (maxRadius * (1 - i * 0.18));
      final opacity = (1 - t) * (0.42 - i * 0.1);
      if (opacity <= 0) continue;
      final wobble = math.sin(t * math.pi * 3 + i) * 0.035 * (1 - t);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * (1 - t * 0.5)
        ..color = color.withValues(alpha: opacity);
      canvas.drawOval(
        Rect.fromCenter(
          center: origin,
          width: radius * 2 * (1 + wobble),
          height: radius * 2 * (1 - wobble),
        ),
        paint,
      );
    }
    final fillT = (progress * 2.2).clamp(0.0, 1.0);
    final fillOpacity = (1 - fillT) * 0.18;
    if (fillOpacity > 0) {
      final grad = RadialGradient(
        colors: [
          color.withValues(alpha: fillOpacity),
          color.withValues(alpha: 0),
        ],
      );
      final r =
          maxRadius * 0.7 * CurveTween(curve: Curves.easeOut).transform(fillT);
      canvas.drawCircle(
        origin,
        r,
        Paint()
          ..shader = grad.createShader(
            Rect.fromCircle(center: origin, radius: r),
          ),
      );
      canvas.drawCircle(
        origin + Offset(0, -r * 0.15),
        r * 0.42,
        Paint()..color = Colors.white.withValues(alpha: fillOpacity * 1.4),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DropletRipplePainter old) =>
      old.progress != progress ||
      old.origin != origin ||
      old.color != color ||
      old.maxRadius != maxRadius ||
      old.waves != waves;
}

/// 水滴形指示器。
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
    path.moveTo(w / 2, 0);
    path.cubicTo(w * 0.78, h * 0.28, w * 0.96, h * 0.46, w * 0.96, h * 0.64);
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

/// 真正的液态玻璃底部标签栏：基于 fluid_glass `LiquidBottomTabs`，
/// 通过着色器对页面内容做折射、放大与色散，选中胶囊可拖动并在按压时膨胀。
class LiquidTabBar extends StatelessWidget {
  final int index;
  final List<LiquidTabItem> items;
  final ValueChanged<int> onChanged;
  final LayerBackdrop? backdrop;

  const LiquidTabBar({
    super.key,
    required this.index,
    required this.items,
    required this.onChanged,
    this.backdrop,
  });

  @override
  Widget build(BuildContext context) {
    final reduce = reduceMotionOf(context);
    final solid = IosGlassScope.reduced(context);
    final bd = backdrop ?? LayerBackdrop();
    final isLight = Theme.of(context).brightness == Brightness.light;
    final contentColor = isLight ? Palette.ink : Colors.white;
    return LiquidGlassTheme(
      colors: LiquidGlassColors.forBrightness(Theme.of(context).brightness)
          .copyWith(
            accent: Palette.primary,
            toggleAccent: Palette.ok,
            container: solid
                ? Colors.white.withValues(alpha: 0.98)
                : Palette.surface.withValues(alpha: 0.55),
            content: contentColor,
          ),
      child: GlassQualityScope(
        quality: (solid || reduce) ? GlassQuality.plain : GlassQuality.liquid,
        child: LiquidBottomTabs(
          selectedTabIndex: index,
          onTabSelected: (i) {
            if (i == index) return;
            iosHaptic(context);
            onChanged(i);
          },
          backdrop: bd,
          tabsCount: items.length,
          isInteractive: !reduce,
          height: 64,
          children: [
            for (var i = 0; i < items.length; i++)
              LiquidBottomTab(
                onPressed: () {
                  if (i == index) return;
                  iosHaptic(context);
                  onChanged(i);
                },
                children: [
                  Icon(
                    index == i ? items[i].activeIcon : items[i].icon,
                    size: 23,
                    color: index == i ? Palette.primary : contentColor,
                  ),
                  Text(
                    items[i].label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight:
                          index == i ? FontWeight.w600 : FontWeight.w500,
                      color: index == i ? Palette.primary : contentColor,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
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
