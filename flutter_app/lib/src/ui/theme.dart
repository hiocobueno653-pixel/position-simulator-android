import 'dart:ui';

import 'package:flutter/material.dart';

class Palette {
  static const primary = Color(0xFF0878F9);
  static const cyan = Color(0xFF20BFD3);
  static const ink = Color(0xFF101828);
  static const muted = Color(0xFF66758A);
  static const bg = Color(0xFFF1F5FA);
  static const line = Color(0xFFE4EAF2);
  static const error = Color(0xFFD93025);
  static const ok = Color(0xFF16834B);
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: Palette.primary,
    brightness: Brightness.light,
    surface: Colors.white,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.bg,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      foregroundColor: Palette.ink,
      centerTitle: false,
    ),
    dividerColor: Palette.line,
    splashFactory: InkSparkle.splashFactory,
    textTheme: const TextTheme(
      displaySmall: TextStyle(
        color: Palette.ink,
        fontSize: 32,
        height: 1.1,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.8,
      ),
      headlineSmall: TextStyle(
        color: Palette.ink,
        fontSize: 23,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
      ),
      titleMedium: TextStyle(
        color: Palette.ink,
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: TextStyle(color: Palette.ink, fontSize: 14, height: 1.35),
      bodySmall: TextStyle(color: Palette.muted, fontSize: 12, height: 1.35),
    ),
  );
}

class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: [
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFF8FAFE), Palette.bg, Color(0xFFEAF1FA)],
              stops: [0, .52, 1],
            ),
          ),
        ),
        Positioned(
          top: -130,
          right: -110,
          child: Container(
            width: 300,
            height: 300,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [Color(0x2E82B8FF), Color(0x0082B8FF)],
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 80,
          left: -170,
          child: Container(
            width: 340,
            height: 340,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [Color(0x2220BFD3), Color(0x0020BFD3)],
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            gradient: color == null
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xF7FFFFFF), Color(0xEFFFFFFF)],
                  )
                : null,
            color: color,
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: Colors.white.withValues(alpha: 0.92)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x120B315E),
                blurRadius: 24,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}

class PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final IconData? icon;
  final bool danger;

  const PillButton({
    super.key,
    required this.label,
    this.onTap,
    this.primary = false,
    this.icon,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = primary
        ? Palette.primary
        : (danger ? Palette.error : Colors.white);
    final fg = (primary || danger) ? Colors.white : Palette.ink;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) Icon(icon, size: 18, color: fg),
        if (icon != null) const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            color: fg,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
    return SizedBox(
      height: 48,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }
}

class SectionTitle extends StatelessWidget {
  final String text;
  const SectionTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 13,
        color: Palette.muted,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

Widget row2(Widget a, Widget b, {double gap = 10}) => Row(
  children: [
    Expanded(child: a),
    SizedBox(width: gap),
    Expanded(child: b),
  ],
);
