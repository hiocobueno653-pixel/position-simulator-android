import 'package:flutter/material.dart';

import 'theme.dart';

/// iOS 风格自定义弹窗容器（Cupertino 圆角 + 弹簧入场）。
Future<T?> showIosDialog<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: '关闭',
    barrierColor: Colors.black.withValues(alpha: 0.28),
    transitionDuration: IosMotion.dialog,
    pageBuilder: (ctx, a1, a2) => Center(
      child: Material(
        color: Colors.transparent,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Container(
              color: const Color(0xFFF9F9F9),
              child: builder(ctx),
            ),
          ),
        ),
      ),
    ),
    transitionBuilder: (ctx, animation, secondary, child) {
      if (reduceMotionOf(ctx)) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: const SpringCurve(stiffness: 440, damping: 30),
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

/// iOS 风格弹窗：标题 + 消息/自定义内容 + 底部按钮栏。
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

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (title != null || message != null || content != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Text(
                  title!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: Palette.ink,
                  ),
                ),
              if (message != null) ...[
                if (title != null) const SizedBox(height: 6),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: Palette.ink,
                    height: 1.4,
                  ),
                ),
              ],
              if (content != null) ...[
                if (title != null || message != null)
                  const SizedBox(height: 14),
                content!,
              ],
            ],
          ),
        ),
      if (actions != null)
        Container(
          height: 44,
          decoration: const BoxDecoration(
            border: Border(
              top: BorderSide(color: Palette.separator, width: 0.5),
            ),
          ),
          child: actions,
        ),
    ],
  );
}

/// 弹窗底部双按钮行（取消 | 确认）。
class IosDialogButtons extends StatelessWidget {
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final bool destructive;

  const IosDialogButtons({
    super.key,
    this.cancelLabel = '取消',
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    this.destructive = false,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: _button(cancelLabel, false, onCancel)),
      Container(width: 0.5, color: Palette.separator),
      Expanded(
        child: _button(confirmLabel, true, onConfirm, destructive: destructive),
      ),
    ],
  );

  Widget _button(
    String label,
    bool bold,
    VoidCallback onTap, {
    bool destructive = false,
  }) => InkWell(
    onTap: onTap,
    child: Center(
      child: Text(
        label,
        style: TextStyle(
          fontSize: 17,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
          color: destructive ? Palette.error : Palette.primary,
        ),
      ),
    ),
  );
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
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Center(
      child: Text(
        label,
        style: TextStyle(
          fontSize: 17,
          fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
          color: destructive ? Palette.error : Palette.primary,
        ),
      ),
    ),
  );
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
  final result = await showIosDialog<bool>(
    context,
    builder: (ctx) => IosDialog(
      title: title,
      message: message,
      actions: IosDialogButtons(
        cancelLabel: cancelLabel,
        confirmLabel: confirmLabel,
        destructive: destructive,
        onCancel: () => Navigator.pop(ctx, false),
        onConfirm: () => Navigator.pop(ctx, true),
      ),
    ),
  );
  return result == true;
}

/// iOS 风格底部操作表。
Future<T?> showIosActionSheet<T>(
  BuildContext context, {
  String? title,
  String? message,
  required List<IosSheetOption<T>> items,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: Colors.black.withValues(alpha: 0.28),
    builder: (ctx) {
      final maxHeight = MediaQuery.sizeOf(ctx).height * 0.82;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Container(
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
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: Palette.ink,
                                    ),
                                  ),
                                if (message != null) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    message,
                                    textAlign: TextAlign.center,
                                    style: IosText.footnote,
                                  ),
                                ],
                              ],
                            ),
                          ),
                        Flexible(
                          child: SingleChildScrollView(
                            physics: const BouncingScrollPhysics(),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (final item in items) ...[
                                  const Divider(height: 0.5, thickness: 0.5),
                                  InkWell(
                                    onTap: () =>
                                        Navigator.pop(ctx, item.value),
                                    child: SizedBox(
                                      height: 54,
                                      child: Center(
                                        child: Text(
                                          item.label,
                                          style: TextStyle(
                                            fontSize: 17.5,
                                            fontWeight: item.bold
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            color: item.destructive
                                                ? Palette.error
                                                : Palette.primary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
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
                    onTap: () => Navigator.pop(ctx),
                    child: const SizedBox(
                      height: 54,
                      child: Center(
                        child: Text(
                          '取消',
                          style: TextStyle(
                            fontSize: 17.5,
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
    },
  );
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
