import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ios_motion.dart';
import 'liquid_glass.dart';

export 'ios_motion.dart';
export 'liquid_glass.dart';
export 'ios_controls.dart';

/// iOS 系统浅色语义色板（参照 Apple Human Interface Guidelines 系统色）。
class Palette {
  // 兼容旧命名
  static const primary = Color(0xFF007AFF); // systemBlue
  static const ink = Color(0xFF1C1C1E); // label
  static const muted = Color(0xFF7A7A80); // secondaryLabel（略提高对比度）
  static const bg = Color(0xFFF2F2F7); // systemGroupedBackground
  static const error = Color(0xFFFF3B30); // systemRed
  static const ok = Color(0xFF34C759); // systemGreen

  // iOS 扩充色
  static const surface = Color(0xFFFFFFFF);
  static const secondaryLabel = Color(0xFF8E8E93);
  static const tertiaryLabel = Color(0xFFAEAEB2);
  static const fill = Color(0x1F767680); // tertiarySystemFill
  static const fillSecondary = Color(0x33767680);
  static const separator = Color(0x1F3C3C43); // opaqueSeparator ~12%
  static const groupedBg = Color(0xFFF2F2F7);
  static const orange = Color(0xFFFF9500);
  static const teal = Color(0xFF30B0C7);
  static const indigo = Color(0xFF5856D6);
  static const purple = Color(0xFFAF52DE);
  static const pink = Color(0xFFFF2D55);
  static const yellow = Color(0xFFFFCC00);
  static const gray = Color(0xFF8E8E93);
  static const gray2 = Color(0xFFAEAEB2);
  static const gray3 = Color(0xFFC7C7CC);
  static const gray4 = Color(0xFFD1D1D6);
  static const gray5 = Color(0xFFE5E5EA);
  static const gray6 = Color(0xFFF2F2F7);
}

/// iOS 字体层级（大标题、标题、正文、脚注、说明）。
class IosText {
  static const largeTitle = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.4,
    color: Palette.ink,
    height: 1.15,
  );
  static const title1 = TextStyle(
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: Palette.ink,
    height: 1.2,
  );
  static const title2 = TextStyle(
    fontSize: 22,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.2,
    color: Palette.ink,
    height: 1.22,
  );
  static const title3 = TextStyle(
    fontSize: 20,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.1,
    color: Palette.ink,
    height: 1.25,
  );
  static const headline = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w600,
    color: Palette.ink,
    height: 1.3,
  );
  static const body = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w400,
    color: Palette.ink,
    height: 1.35,
  );
  static const bodySmall = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
    color: Palette.ink,
    height: 1.35,
  );
  static const callout = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w400,
    color: Palette.ink,
    height: 1.35,
  );
  static const subhead = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w500,
    color: Palette.ink,
    height: 1.35,
  );
  static const footnote = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    color: Palette.muted,
    height: 1.35,
  );
  static const caption = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w400,
    color: Palette.muted,
    height: 1.35,
  );
  static const caption2 = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w500,
    color: Palette.secondaryLabel,
    height: 1.3,
  );
  static const sectionHeader = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: Palette.muted,
    letterSpacing: 0.2,
    height: 1.3,
  );
}

/// iOS 风格页面转场：右侧推入 + 轻微视差 + 系统级弹性曲线。
class IosPageRoute<T> extends PageRouteBuilder<T> {
  IosPageRoute({
    required WidgetBuilder builder,
    super.settings,
    bool fullscreenDialog = false,
  }) : super(
         transitionDuration: const Duration(milliseconds: 420),
         reverseTransitionDuration: const Duration(milliseconds: 360),
         pageBuilder: (ctx, animation, secondaryAnimation) => builder(ctx),
         transitionsBuilder: (ctx, animation, secondaryAnimation, child) {
           if (reduceMotionOf(ctx)) return child;
           final primary = CurvedAnimation(
             parent: animation,
             curve: const SpringCurve(stiffness: 340, damping: 34),
             reverseCurve: const SpringCurve(stiffness: 360, damping: 40),
           );
           final scale = Tween<double>(
             begin: fullscreenDialog ? 0.92 : 1,
             end: 1,
           ).animate(primary);
           final fade = Tween<double>(
             begin: fullscreenDialog ? 0 : 0.6,
             end: 1,
           ).animate(primary);
           final slide = Tween<Offset>(
             begin: fullscreenDialog
                 ? const Offset(0, 0.08)
                 : const Offset(0.12, 0),
             end: Offset.zero,
           ).animate(primary);
           final outgoing = Tween<double>(begin: 1, end: 0.94)
               .animate(CurvedAnimation(
                 parent: secondaryAnimation,
                 curve: Curves.easeOutCubic,
               ));
           return FadeTransition(
             opacity: fade,
             child: SlideTransition(
               position: slide,
               child: ScaleTransition(
                 scale: scale,
                 child: AnimatedBuilder(
                   animation: outgoing,
                   builder: (context, _) => Transform.scale(
                     scale: outgoing.value,
                     alignment: Alignment.centerLeft,
                     child: child,
                   ),
                 ),
               ),
             ),
           );
         },
       );
}

/// 统一的 iOS 页面跳转入口（替代 MaterialPageRoute 以获得一致转场）。
Future<T?> iosPush<T>(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context).push<T>(IosPageRoute<T>(builder: builder));

ThemeData buildTheme() {
  final scheme = const ColorScheme.light(
    primary: Palette.primary,
    onPrimary: Colors.white,
    secondary: Palette.indigo,
    onSecondary: Colors.white,
    surface: Colors.white,
    onSurface: Palette.ink,
    error: Palette.error,
    onError: Colors.white,
    outline: Palette.separator,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.bg,
    canvasColor: Palette.bg,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
    hoverColor: Colors.transparent,
    splashColor: Colors.transparent,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.linux: CupertinoPageTransitionsBuilder(),
        TargetPlatform.windows: CupertinoPageTransitionsBuilder(),
      },
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: Palette.ink,
      displayColor: Palette.ink,
      fontFamilyFallback: const ['sans-serif', 'Noto Sans CJK SC'],
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      foregroundColor: Palette.ink,
      centerTitle: true,
      titleTextStyle: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: Palette.ink,
        letterSpacing: -0.2,
      ),
      iconTheme: IconThemeData(color: Palette.primary, size: 24),
      actionsIconTheme: IconThemeData(color: Palette.primary, size: 24),
      systemOverlayStyle: SystemUiOverlayStyle.dark,
    ),
    dividerTheme: const DividerThemeData(
      color: Palette.separator,
      thickness: 0.5,
      space: 0.5,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      hintStyle: IosText.bodySmall.copyWith(color: Palette.tertiaryLabel),
      labelStyle: IosText.bodySmall.copyWith(color: Palette.muted),
      floatingLabelStyle: IosText.caption.copyWith(color: Palette.primary),
      errorStyle: IosText.caption.copyWith(color: Palette.error),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Palette.separator, width: 0.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Palette.separator, width: 0.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Palette.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Palette.error, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Palette.error, width: 1.6),
      ),
    ),
    sliderTheme: SliderThemeData(
      trackHeight: 4,
      activeTrackColor: Palette.primary,
      inactiveTrackColor: Palette.gray5,
      thumbColor: Colors.white,
      overlayColor: Palette.primary.withValues(alpha: 0.12),
      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 13, elevation: 3),
      overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
      trackShape: const RoundedRectSliderTrackShape(),
      showValueIndicator: ShowValueIndicator.never,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => Colors.white,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Palette.ok : Palette.gray4,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: const Color(0xE61C1C1E),
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 15),
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(20, 0, 20, 96),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: const Color(0xFFF7F7FA),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: IosText.headline,
      contentTextStyle: IosText.bodySmall.copyWith(color: Palette.ink),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Color(0xFFF7F7FA),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      showDragHandle: false,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Palette.primary,
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Palette.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: IosText.bodySmall,
    ),
    cupertinoOverrideTheme: const CupertinoThemeData(
      primaryColor: Palette.primary,
      scaffoldBackgroundColor: Palette.bg,
      barBackgroundColor: Color(0xCCF9F9F9),
      textTheme: CupertinoTextThemeData(
        textStyle: TextStyle(color: Palette.ink),
      ),
    ),
  );
}

/// iOS 风格 Liquid Glass 卡片：真实模糊 + 高光描边 + 柔和投影。
class GlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Color? color;
  final bool glass;
  final VoidCallback? onTap;

  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 22,
    this.color,
    this.glass = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final content = LiquidGlassSurface(
      radius: radius,
      tint: color,
      blur: glass ? 22 : 0,
      padding: padding,
      child: child,
    );
    if (onTap == null) return content;
    return LiquidPressable(
      onTap: onTap,
      radius: radius,
      child: content,
    );
  }
}

/// iOS 风格胶囊按钮。
/// - `primary`: 系统蓝填充按钮
/// - `danger`: 红色填充按钮
/// - 默认：浅色玻璃/白色按钮
class PillButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final IconData? icon;
  final bool danger;
  final double? height;
  final EdgeInsetsGeometry? padding;
  final bool expand;

  const PillButton({
    super.key,
    required this.label,
    this.onTap,
    this.primary = false,
    this.icon,
    this.danger = false,
    this.height,
    this.padding,
    this.expand = false,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    final filled = primary || danger;
    final bg = primary
        ? Palette.primary
        : (danger ? Palette.error : Colors.white);
    final fg = filled ? Colors.white : (danger ? Palette.error : Palette.ink);
    final child = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) Icon(icon, size: 18, color: fg),
        if (icon != null) const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: 16,
              fontWeight: filled ? FontWeight.w600 : FontWeight.w500,
              letterSpacing: -0.1,
            ),
          ),
        ),
      ],
    );
    final button = LiquidPressable(
      onTap: onTap,
      radius: 15,
      splashes: filled,
      child: AnimatedContainer(
        duration: IosDurations.quick,
        curve: IosMotion.standard,
        height: height ?? 50,
        padding: padding ?? const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: disabled
              ? (filled ? bg.withValues(alpha: 0.35) : Colors.white.withValues(alpha: 0.55))
              : bg,
          borderRadius: BorderRadius.circular(15),
          border: filled
              ? null
              : Border.all(color: Colors.white.withValues(alpha: 0.9), width: 0.8),
          boxShadow: disabled
              ? null
              : [
                  if (filled)
                    BoxShadow(
                      color: bg.withValues(alpha: 0.28),
                      blurRadius: 14,
                      offset: const Offset(0, 6),
                    )
                  else
                    const BoxShadow(
                      color: Color(0x12000000),
                      blurRadius: 10,
                      offset: Offset(0, 3),
                    ),
                ],
        ),
        child: Center(child: child),
      ),
    );
    if (expand) return SizedBox(width: double.infinity, child: button);
    return button;
  }
}

/// iOS 分组列表小节标题。
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 20, 16, trailing == null ? 8 : 6),
    child: Row(
      children: [
        Expanded(child: Text(text, style: IosText.sectionHeader)),
        ?trailing,
      ],
    ),
  );
}

/// 两列等宽布局（保留原有工具函数 API）。
Widget row2(Widget a, Widget b, {double gap = 10}) => Row(
  crossAxisAlignment: CrossAxisAlignment.center,
  children: [
    Expanded(child: a),
    SizedBox(width: gap),
    Expanded(child: b),
  ],
);

/// 页面标题头（iOS 大标题 + 副标题 + 可选右侧操作）。
class IosPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  const IosPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(16, 8, 8, actions.isEmpty ? 6 : 0),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: IosText.largeTitle),
              if (subtitle != null) ...[
                const SizedBox(height: 2),
                Text(subtitle!, style: IosText.footnote),
              ],
            ],
          ),
        ),
        ...actions,
      ],
    ),
  );
}
