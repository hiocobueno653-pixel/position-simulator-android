import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// iOS 风格开关（CupertinoSwitch + 轻微按压反馈）。
class IosSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  const IosSwitch({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Transform.scale(
      scale: 0.82,
      child: CupertinoSwitch(
        value: value,
        activeTrackColor: Palette.ok,
        inactiveTrackColor: Palette.gray4,
        onChanged: enabled
            ? (v) {
                iosHaptic(context);
                onChanged!(v);
              }
            : null,
      ),
    );
  }
}

/// iOS 分段控件（滑块式选择，带弹簧动画）。
class IosSegmentedControl<T> extends StatelessWidget {
  final List<T> values;
  final List<String> labels;
  final T selected;
  final ValueChanged<T> onChanged;

  const IosSegmentedControl({
    super.key,
    required this.values,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final index = values.indexOf(selected).clamp(0, values.length - 1);
    return Container(
      height: 40,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Palette.fill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth / values.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: IosDurations.quick,
                curve: IosMotion.snappy,
                left: w * index,
                top: 0,
                bottom: 0,
                width: w,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x1F000000),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                      BoxShadow(
                        color: Color(0x0A000000),
                        blurRadius: 1,
                        offset: Offset(0, 1),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < values.length; i++)
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: values[i] == selected
                            ? null
                            : () {
                                iosHaptic(context);
                                onChanged(values[i]);
                              },
                        child: Center(
                          child: AnimatedDefaultTextStyle(
                            duration: IosDurations.instant,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: i == index
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: i == index
                                  ? Palette.ink
                                  : Palette.secondaryLabel,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Text(
                                labels[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// iOS 分组列表容器：白底圆角 16、细分隔线、可选 footer。
class IosGroupedSection extends StatelessWidget {
  final List<Widget> children;
  final String? header;
  final String? footer;
  final EdgeInsetsGeometry margin;
  final double radius;

  const IosGroupedSection({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.margin = const EdgeInsets.symmetric(horizontal: 16),
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i != children.length - 1) {
        rows.add(const Padding(
          padding: EdgeInsets.only(left: 16),
          child: Divider(height: 0.5, thickness: 0.5, color: Palette.separator),
        ));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 18, 32, 7),
            child: Text(header!, style: IosText.sectionHeader),
          ),
        Container(
          margin: margin,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(radius),
            boxShadow: const [
              BoxShadow(
                color: Color(0x0A000000),
                blurRadius: 12,
                offset: Offset(0, 2),
              ),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(children: rows),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(32, 7, 32, 4),
            child: Text(footer!, style: IosText.footnote),
          ),
      ],
    );
  }
}

/// iOS 设置风格列表行（图标色块 + 标题 + 副标题 + 尾部内容 + 展开箭头）。
class IosListRow extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? valueColor;
  final Color? subtitleColor;
  final bool showChevron;
  final EdgeInsetsGeometry padding;

  const IosListRow({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.value,
    this.trailing,
    this.onTap,
    this.valueColor,
    this.subtitleColor,
    this.showChevron = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
  });

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: padding,
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(title, style: IosText.headline),
                if (subtitle != null) ...[
                  const SizedBox(height: 1),
                  Text(
                    subtitle!,
                    style: IosText.footnote.copyWith(
                      color: subtitleColor ?? Palette.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (value != null)
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                value!,
                style: IosText.bodySmall.copyWith(
                  color: valueColor ?? Palette.muted,
                ),
              ),
            ),
          if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          if (showChevron)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: Icon(
                CupertinoIcons.chevron_right,
                size: 17,
                color: Palette.tertiaryLabel,
              ),
            ),
        ],
      ),
    );
    if (onTap == null) return row;
    return LiquidPressable(
      onTap: onTap,
      radius: 0,
      pressedScale: 0.985,
      splashes: true,
      child: row,
    );
  }
}

/// iOS 设置图标彩色圆角方块。
class IosIconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const IosIconBadge({
    super.key,
    required this.icon,
    this.color = Palette.primary,
    this.size = 30,
  });

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size * 0.25),
        ),
        child: Icon(icon, color: Colors.white, size: size * 0.62),
      );
}

/// iOS 风格提示弹窗（替代 AlertDialog），带缩放弹簧入场。
Future<T?> iosAlert<T>(
  BuildContext context, {
  required String title,
  String? message,
  Widget? content,
  List<IosAlertAction<T>> actions = const [],
  bool destructive = false,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭',
    barrierColor: Colors.black.withValues(alpha: 0.28),
    transitionDuration: IosMotion.dialog,
    pageBuilder: (ctx, a1, a2) {
      final buttons = <Widget>[];
      for (var i = 0; i < actions.length; i++) {
        final act = actions[i];
        buttons.add(Expanded(
          child: _AlertButton(
            label: act.label,
            bold: act.bold,
            destructive: act.destructive,
            onTap: () {
              iosHaptic(ctx);
              Navigator.of(ctx).pop(act.value);
            },
          ),
        ));
        if (i != actions.length - 1) {
          buttons.add(Container(width: 0.5, color: Palette.separator, height: 44));
        }
      }
      return Center(
        child: Material(
          color: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(18),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
                child: Container(
                  color: const Color(0xF2F9F9F9),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: Palette.ink,
                              ),
                            ),
                            if (message != null) ...[
                              const SizedBox(height: 6),
                              Text(
                                message,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  color: Palette.ink,
                                  height: 1.4,
                                ),
                              ),
                            ],
                            if (content != null) ...[
                              const SizedBox(height: 14),
                              content,
                            ],
                          ],
                        ),
                      ),
                      if (actions.isNotEmpty)
                        Container(
                          height: 44,
                          decoration: const BoxDecoration(
                            border: Border(
                              top: BorderSide(color: Palette.separator, width: 0.5),
                            ),
                          ),
                          child: Row(children: buttons),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
    transitionBuilder: (ctx, animation, secondary, child) {
      if (reduceMotionOf(ctx)) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: const SpringCurve(stiffness: 420, damping: 30),
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.08, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class IosAlertAction<T> {
  final String label;
  final T? value;
  final bool bold;
  final bool destructive;
  const IosAlertAction(
    this.label, {
    this.value,
    this.bold = false,
    this.destructive = false,
  });
}

class _AlertButton extends StatelessWidget {
  final String label;
  final bool bold;
  final bool destructive;
  final VoidCallback onTap;
  const _AlertButton({
    required this.label,
    required this.bold,
    required this.destructive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontSize: 17,
            color: destructive ? Palette.error : Palette.primary,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

/// iOS 风格操作表（底部弹出，圆角卡片 + 取消按钮）。
Future<T?> iosActionSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<IosSheetAction<T>> actions,
}) {
  return showModalBottomSheet<T>(
    context: context,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              decoration: BoxDecoration(
                color: const Color(0xF2F9F9F9),
                borderRadius: BorderRadius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (title != null || message != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                      child: Column(
                        children: [
                          if (title != null)
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Palette.muted,
                              ),
                            ),
                          if (message != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              message,
                              textAlign: TextAlign.center,
                              style: IosText.footnote,
                            ),
                          ],
                        ],
                      ),
                    ),
                  for (final a in actions) ...[
                    const Divider(height: 0.5, thickness: 0.5),
                    InkWell(
                      onTap: () {
                        iosHaptic(ctx);
                        Navigator.of(ctx).pop(a.value);
                      },
                      child: SizedBox(
                        height: 56,
                        child: Center(
                          child: Text(
                            a.label,
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: a.bold ? FontWeight.w600 : FontWeight.w400,
                              color: a.destructive ? Palette.error : Palette.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: InkWell(
                borderRadius: BorderRadius.circular(16),
                onTap: () => Navigator.of(ctx).pop(),
                child: const SizedBox(
                  height: 56,
                  child: Center(
                    child: Text(
                      '取消',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Palette.primary,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class IosSheetAction<T> {
  final String label;
  final T value;
  final bool destructive;
  final bool bold;
  const IosSheetAction(
    this.label, {
    required this.value,
    this.destructive = false,
    this.bold = false,
  });
}

/// iOS 风格确认框快捷方法。
Future<bool> iosConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = '确定',
  String cancelLabel = '取消',
  bool destructive = false,
}) async {
  final result = await iosAlert<bool>(
    context,
    title: title,
    message: message,
    actions: [
      IosAlertAction<bool>(cancelLabel, value: false),
      IosAlertAction<bool>(
        confirmLabel,
        value: true,
        bold: true,
        destructive: destructive,
      ),
    ],
  );
  return result == true;
}

/// iOS 风格单行输入确认框。
Future<String?> iosPrompt(
  BuildContext context, {
  required String title,
  String? message,
  required TextEditingController controller,
  String hint = '',
  String confirmLabel = '保存',
  bool obscure = false,
  TextInputType? keyboardType,
}) async {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭',
    barrierColor: Colors.black.withValues(alpha: 0.28),
    transitionDuration: IosMotion.dialog,
    pageBuilder: (ctx, a1, a2) => Center(
      child: Material(
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Container(
              color: const Color(0xFFF9F9F9),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w600,
                            color: Palette.ink,
                          ),
                        ),
                        if (message != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            message,
                            textAlign: TextAlign.center,
                            style: IosText.footnote,
                          ),
                        ],
                        const SizedBox(height: 14),
                        CupertinoTextField(
                          controller: controller,
                          placeholder: hint,
                          obscureText: obscure,
                          keyboardType: keyboardType,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 11,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: Palette.separator,
                              width: 0.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    height: 44,
                    decoration: const BoxDecoration(
                      border: Border(
                        top: BorderSide(color: Palette.separator, width: 0.5),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: _AlertButton(
                            label: '取消',
                            bold: false,
                            destructive: false,
                            onTap: () => Navigator.of(ctx).pop(),
                          ),
                        ),
                        Container(
                          width: 0.5,
                          color: Palette.separator,
                          height: 44,
                        ),
                        Expanded(
                          child: _AlertButton(
                            label: confirmLabel,
                            bold: true,
                            destructive: false,
                            onTap: () =>
                                Navigator.of(ctx).pop(controller.text.trim()),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, animation, secondary, child) {
      if (reduceMotionOf(ctx)) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: const SpringCurve(stiffness: 420, damping: 30),
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.08, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}
