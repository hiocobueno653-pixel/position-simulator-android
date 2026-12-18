import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'theme.dart';

/// iOS 原生开关（CupertinoSwitch）。
class IosSwitch extends StatelessWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  const IosSwitch({super.key, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return CupertinoSwitch(
      value: value,
      activeTrackColor: Palette.ok,
      inactiveTrackColor: Palette.gray4,
      onChanged: enabled
          ? (v) {
              iosHaptic(context);
              onChanged!(v);
            }
          : null,
    );
  }
}

/// iOS 原生分段控件（CupertinoSlidingSegmentedControl，带滑块动画）。
class IosSegmentedControl<T extends Object> extends StatelessWidget {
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
    final map = <T, Widget>{
      for (var i = 0; i < values.length; i++)
        values[i]: Text(
          labels[i],
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
        ),
    };
    final group = map.containsKey(selected) ? selected : values.first;
    return CupertinoSlidingSegmentedControl<T>(
      groupValue: group,
      children: map,
      backgroundColor: Palette.fill,
      thumbColor: Colors.white,
      padding: const EdgeInsets.all(2),
      onValueChanged: (v) {
        if (v == null || v == selected) return;
        iosHaptic(context);
        onChanged(v);
      },
    );
  }
}

/// iOS 原生分组列表容器（CupertinoListSection.insetGrouped）。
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
    this.radius = 12,
  });

  @override
  Widget build(BuildContext context) {
    return CupertinoListSection.insetGrouped(
      margin: margin,
      backgroundColor: Colors.transparent,
      decoration: BoxDecoration(
        color: Palette.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Palette.separator, width: 0.5),
      ),
      header: header == null
          ? null
          : Text(header!, style: IosText.sectionHeader),
      footer: footer == null
          ? null
          : Text(footer!, style: IosText.footnote),
      children: children,
    );
  }
}

/// iOS 设置风格列表行（基于原生 CupertinoListTile.notched）。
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
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    Widget? trailingWidget = trailing;
    if (value != null && trailing == null) {
      trailingWidget = Text(
        value!,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: IosText.bodySmall.copyWith(
          color: valueColor ?? Palette.muted,
        ),
      );
    } else if (value != null) {
      trailingWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              value!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: IosText.bodySmall.copyWith(
                color: valueColor ?? Palette.muted,
              ),
            ),
          ),
          const SizedBox(width: 6),
          trailing!,
        ],
      );
    }
    if (showChevron) {
      trailingWidget = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (trailingWidget != null) ...[
            trailingWidget,
            const SizedBox(width: 4),
          ],
          const CupertinoListTileChevron(),
        ],
      );
    }
    final tile = CupertinoListTile.notched(
      title: Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w500,
          color: Palette.ink,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle!,
              style: IosText.footnote.copyWith(
                color: subtitleColor ?? Palette.muted,
              ),
            ),
      leading: leading,
      trailing: trailingWidget,
      onTap: onTap,
      padding: padding == EdgeInsets.zero ? null : padding,
      backgroundColor: Palette.surface,
    );
    return tile;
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

/// 原生 iOS 提示弹窗（CupertinoAlertDialog）。
Future<T?> iosAlert<T>(
  BuildContext context, {
  required String title,
  String? message,
  Widget? content,
  List<IosAlertAction<T>> actions = const [],
  bool destructive = false,
}) {
  return showCupertinoDialog<T>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => CupertinoAlertDialog(
      title: Text(title),
      content: message == null && content == null
          ? null
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (message != null) Text(message),
                if (message != null && content != null) const SizedBox(height: 10),
                ?content,
              ],
            ),
      actions: [
        for (final act in actions)
          CupertinoDialogAction(
            isDefaultAction: act.bold,
            isDestructiveAction: act.destructive || destructive,
            onPressed: () => Navigator.of(ctx).pop(act.value),
            child: Text(act.label),
          ),
      ],
    ),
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

/// 原生 iOS 操作表（CupertinoActionSheet）。
Future<T?> iosActionSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<IosSheetAction<T>> actions,
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: title == null ? null : Text(title),
      message: message == null ? null : Text(message),
      actions: [
        for (final a in actions)
          CupertinoActionSheetAction(
            isDestructiveAction: a.destructive,
            isDefaultAction: a.bold,
            onPressed: () => Navigator.of(ctx).pop(a.value),
            child: Text(a.label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.of(ctx).pop(),
        child: const Text('取消'),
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
  final result = await iosAlert<String>(
    context,
    title: title,
    message: message,
    content: CupertinoTextField(
      controller: controller,
      placeholder: hint,
      obscureText: obscure,
      keyboardType: keyboardType,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Palette.separator, width: 0.5),
      ),
    ),
    actions: [
      const IosAlertAction<String>('取消'),
      IosAlertAction<String>(confirmLabel, bold: true),
    ],
  );
  return result;
}
