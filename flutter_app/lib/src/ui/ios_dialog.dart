import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'ios_controls.dart';
import 'theme.dart';

/// 原生 iOS 弹窗容器（showCupertinoDialog）。
Future<T?> showIosDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  return showCupertinoDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    builder: builder,
  );
}

/// 原生 iOS 弹窗（CupertinoAlertDialog）：标题 + 内容 + 底部按钮栏。
class IosDialog extends StatelessWidget {
  final String? title;
  final String? message;
  final Widget? content;
  final Widget? actions;
  const IosDialog({
    super.key,
    this.title,
    this.message,
    this.content,
    this.actions,
  });

  List<Widget> _actions(BuildContext context) {
    final a = actions;
    if (a == null) return const [];
    if (a is IosDialogButtons) {
      return [
        CupertinoDialogAction(
          isDestructiveAction: a.destructive && !a.destructiveOnConfirm,
          onPressed: a.onCancel,
          child: Text(a.cancelLabel),
        ),
        CupertinoDialogAction(
          isDefaultAction: true,
          isDestructiveAction: a.destructiveOnConfirm,
          onPressed: a.onConfirm,
          child: Text(a.confirmLabel),
        ),
      ];
    }
    if (a is IosDialogAction) {
      return [
        CupertinoDialogAction(
          isDefaultAction: a.bold,
          isDestructiveAction: a.destructive,
          onPressed: a.onTap,
          child: Text(a.label),
        ),
      ];
    }
    if (a is Row) {
      final list = <Widget>[];
      for (final child in a.children) {
        if (child is IosDialogAction) {
          list.add(
            CupertinoDialogAction(
              isDefaultAction: child.bold,
              isDestructiveAction: child.destructive,
              onPressed: child.onTap,
              child: Text(child.label),
            ),
          );
        }
      }
      if (list.isNotEmpty) return list;
    }
    return [a];
  }

  @override
  Widget build(BuildContext context) {
    final acts = _actions(context);
    final body = content == null
        ? null
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (message != null) ...[
                Text(message!, textAlign: TextAlign.center),
                const SizedBox(height: 10),
              ],
              content!,
            ],
          );
    return Material(
      type: MaterialType.transparency,
      child: CupertinoAlertDialog(
        title: title == null ? null : Text(title!),
        content: body ?? (message == null ? null : Text(message!)),
        actions: acts,
      ),
    );
  }
}

/// 弹窗底部双按钮行（取消 | 确认）。
class IosDialogButtons extends StatelessWidget {
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final bool destructive;

  /// 旧调用点用 `destructive: true` 表示确认按钮为红色（如“放弃修改”“清空”）。
  /// 兼容两种语义：若只给 destructive，则红色落在确认按钮上。
  final bool destructiveOnConfirm;

  const IosDialogButtons({
    super.key,
    this.cancelLabel = '取消',
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    this.destructive = false,
    this.destructiveOnConfirm = true,
  });

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// 弹窗底部单按钮（或自定义多个按钮）。
class IosDialogAction extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final bool bold;
  final bool destructive;
  const IosDialogAction({
    super.key,
    required this.label,
    required this.onTap,
    this.bold = false,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// iOS 风格确认弹窗。
Future<bool> showIosConfirm(
  BuildContext context, {
  required String title,
  String? message,
  String confirmLabel = '确定',
  String cancelLabel = '取消',
  bool destructive = false,
}) async {
  final result = await iosConfirm(
    context,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
    destructive: destructive,
  );
  return result;
}

/// 操作表项。
class IosSheetOption<T> {
  final String label;
  final T value;
  final bool destructive;
  final bool bold;
  const IosSheetOption(
    this.label, {
    required this.value,
    this.destructive = false,
    this.bold = false,
  });
}

/// 原生 iOS 操作表（CupertinoActionSheet）。
Future<T?> showIosActionSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<IosSheetOption<T>> items,
}) {
  return showCupertinoModalPopup<T>(
    context: context,
    builder: (ctx) => CupertinoActionSheet(
      title: title == null ? null : Text(title),
      message: message == null ? null : Text(message),
      actions: [
        for (final item in items)
          CupertinoActionSheetAction(
            isDestructiveAction: item.destructive,
            isDefaultAction: item.bold,
            onPressed: () => Navigator.of(ctx).pop(item.value),
            child: Text(item.label),
          ),
      ],
      cancelButton: CupertinoActionSheetAction(
        onPressed: () => Navigator.of(ctx).pop(),
        child: const Text('取消'),
      ),
    ),
  );
}

Future<T?> showIosSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<IosSheetOption<T>> items,
}) => showIosActionSheet<T>(
  context,
  title: title,
  message: message,
  items: items,
);
