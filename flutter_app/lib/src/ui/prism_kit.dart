import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';

const double kSegmentedOverhang = 10.0;

enum PrismGlyphTone { connection, data, settings, system }

extension AppStatusColors on ColorScheme {
  Color get okFill =>
      brightness == Brightness.dark ? const Color(0xFF30D158) : const Color(0xFF34C759);
  Color get onOkFill => Colors.white;
  Color get warnFill =>
      brightness == Brightness.dark ? const Color(0xFFFF9F0A) : const Color(0xFFFF9500);
  Color get onDangerFill => Colors.white;
}

/// 仿 iOS 设置页圆角底板图标徽章，自动适配 `prism_ui` 动态配色与明暗模式。
class PrismGlyphBadge extends StatelessWidget {
  final Glyph glyph;
  final PrismGlyphTone tone;
  const PrismGlyphBadge({super.key, required this.glyph, required this.tone});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final (Color plate, Color ink) = switch (tone) {
      PrismGlyphTone.connection => (cs.primary, cs.onPrimary),
      PrismGlyphTone.data => (cs.okFill, cs.onOkFill),
      PrismGlyphTone.settings => (cs.warnFill, Colors.white),
      PrismGlyphTone.system => (cs.secondary, cs.onPrimary),
    };
    return DecoratedBox(
      decoration: ShapeDecoration(color: plate, shape: AppShape.sm),
      child: SizedBox.square(
        dimension: 30,
        child: Center(
          child: GlyphIcon(glyph, size: 17, color: ink, fill: 1),
        ),
      ),
    );
  }
}

/// 预设主题种子色（供设置页快速切换，实时驱动 `prism_ui` 四套 HCT 动态色彩风格）。
const List<({String name, int color})> kPrismSeedColors = [
  (name: '晴空蓝', color: 0xFF007AFF),
  (name: '深海靛', color: 0xFF5856D6),
  (name: '翡翠青', color: 0xFF0EA5A4),
  (name: '森林绿', color: 0xFF34C759),
  (name: '琥珀橙', color: 0xFFFF9500),
  (name: '星云紫', color: 0xFFAF52DE),
];

ThemeMode themeModeOfIndex(int index) => switch (index) {
  1 => ThemeMode.light,
  2 => ThemeMode.dark,
  _ => ThemeMode.system,
};

ColorStyle colorStyleOfIndex(int index) => switch (index) {
  1 => ColorStyle.tinted,
  2 => ColorStyle.soft,
  3 => ColorStyle.monochrome,
  _ => ColorStyle.vivid,
};

ThemeData buildPrismTheme({
  required Color seedColor,
  required Brightness brightness,
  required ColorStyle style,
}) => ThemeData(
  colorScheme: ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: brightness,
    style: style,
  ),
);

/// 全局顶部 iOS 风格通知横幅（替代 Material SnackBar）。
void showPrismBanner(
  BuildContext context,
  String text, {
  BannerLevel level = BannerLevel.info,
}) {
  if (text.isEmpty) return;
  BannerHost.maybeOf(context)?.show(text, level: level);
}

void triggerPrismHaptic(AppState state, {bool selection = true}) {
  if (!state.hapticFeedback) return;
  if (selection) {
    HapticFeedback.selectionClick();
  } else {
    HapticFeedback.lightImpact();
  }
}

/// 推送使用 `prism_ui` 标准卡片转场（带侧滑返回）的新页面。
Future<T?> pushPrismPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(CardPageRoute<T>(builder: (_) => page));

/// 通用顶部静态 `ScaffoldBar` 构造器。
ScaffoldBar buildPrismBar({
  required String title,
  Widget? leading,
  List<Widget> actions = const [],
  bool centerTitle = false,
  Color? backgroundColor,
}) => ScaffoldBar(
  isCompact: false,
  listenable: const _StaticListenable(),
  loading: const _StaticBoolListenable(false),
  backgroundColor: backgroundColor,
  builder: (_) => AppBar(
    leading: leading,
    title: Text(title),
    actions: actions,
    centerTitle: centerTitle,
  ),
);

/// 导航栏返回按钮。
Widget prismBackButton(BuildContext context) => AppBarActionButton(
  data: IconButtonData(
    glyph: Glyphs.chevronBack,
    tooltip: '返回',
    onPressed: () => Navigator.of(context).maybePop(),
  ),
);

class _StaticListenable extends Listenable {
  const _StaticListenable();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

class _StaticBoolListenable extends ValueListenable<bool> {
  const _StaticBoolListenable(this.value);

  @override
  final bool value;

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}

/// 带呼吸脉冲光环的运行状态圆点。
class PrismStatusDot extends StatefulWidget {
  final Color color;
  final bool active;
  const PrismStatusDot({super.key, required this.color, required this.active});

  @override
  State<PrismStatusDot> createState() => _PrismStatusDotState();
}

class _PrismStatusDotState extends State<PrismStatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void initState() {
    super.initState();
    if (widget.active) _controller.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant PrismStatusDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_controller.isAnimating) {
      _controller.repeat(reverse: true);
    } else if (!widget.active && _controller.isAnimating) {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (_, _) {
        final t = reduce ? 0.0 : _controller.value;
        return SizedBox(
          width: 24,
          height: 24,
          child: Stack(
            alignment: Alignment.center,
            children: [
              if (widget.active)
                Container(
                  width: 14 + 10 * t,
                  height: 14 + 10 * t,
                  decoration: BoxDecoration(
                    color: widget.color.withValues(alpha: 0.22 * (1 - t)),
                    shape: BoxShape.circle,
                  ),
                ),
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: widget.color,
                  shape: BoxShape.circle,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// 带弹性按压手感的实心主操作按钮（支持自定义状态色如绿色/红色/主色）。
class PrismActionButton extends StatelessWidget {
  final String label;
  final Glyph? glyph;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final bool loading;
  final VoidCallback? onPressed;

  const PrismActionButton({
    super.key,
    required this.label,
    this.glyph,
    this.backgroundColor,
    this.foregroundColor,
    this.loading = false,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final bg = backgroundColor ?? cs.primary;
    final fg = foregroundColor ?? cs.onPrimary;
    final style = ButtonStyle(
      minimumSize: const Size(0, 50),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? cs.onSurface.opacity12
            : bg,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? cs.onSurface.opacity38
            : fg,
      ),
      shape: AppShape.full,
      textStyle: AppTextStyle.headline.of(context, emphasized: true),
    );
    return ElasticPress(
      enabled: !loading && onPressed != null,
      child: loading
          ? FilledButton(
              onPressed: null,
              style: style,
              child: const Text('启动中…'),
            )
          : glyph == null
          ? FilledButton(
              onPressed: onPressed,
              style: style,
              child: Text(label),
            )
          : FilledButton.icon(
              onPressed: onPressed,
              style: style,
              icon: GlyphIcon(glyph!, size: 19, fill: 1),
              label: Text(label),
            ),
    );
  }
}

/// 等宽数值指标块（用于首页实时面板与历史统计卡片）。
class PrismMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  const PrismMetricTile({
    super.key,
    required this.label,
    required this.value,
    this.unit = '',
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  style: AppTextStyle.title1
                      .of(context, emphasized: true)
                      .copyWith(
                        fontSize: 24,
                        color: cs.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ),
              if (unit.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 3),
                  child: Text(
                    unit,
                    style: AppTextStyle.caption1
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 单行带右侧文字值或箭头的 `prism_ui` 分组列表项。
class PrismRowCard extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final String? valueText;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onPressed;

  const PrismRowCard({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.valueText,
    this.trailing,
    this.showChevron = false,
    this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    Widget? right = trailing;
    if (right == null && (valueText != null || showChevron)) {
      right = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (valueText != null)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                valueText!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          if (showChevron) ...[
            if (valueText != null) const SizedBox(width: 4),
            GlyphIcon(
              Glyphs.chevronForward,
              size: 16,
              color: cs.onSurfaceVariant.opacity60,
            ),
          ],
        ],
      );
    }
    return Card(
      inert: onPressed == null,
      onPressed: onPressed,
      child: ListRow(
        leading: leading,
        title: Text(title),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle!,
                style: subtitleColor == null
                    ? null
                    : TextStyle(color: subtitleColor),
              ),
        trailing: right,
      ),
    );
  }
}

/// 数值输入弹窗（原生 `prism_ui` Liquid Glass AlertDialog + 文本校验）。
Future<double?> showPrismNumberDialog(
  BuildContext context, {
  required String title,
  required double current,
  required double min,
  required double max,
}) async {
  final controller = TextEditingController(text: current.toString());
  String? error;
  final result = await showFloatingDialog<double>(
    context: context,
    child: StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: title,
        hasFields: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              final v = double.tryParse(controller.text.trim());
              if (v != null && v.isFinite && v >= min && v <= max) {
                Navigator.of(ctx).pop(v);
              } else {
                setS(() => error = '请输入 $min ～ $max 之间的有效数值');
              }
            },
            child: const Text('保存'),
          ),
        ],
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '有效范围：$min ～ $max',
              style: AppTextStyle.footnote
                  .of(ctx)
                  .copyWith(color: ctx.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              decoration: InputDecoration(
                hintText: title,
                errorText: error,
              ),
            ),
          ],
        ),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  return result;
}

/// 文本输入弹窗（用于重命名、编辑备注等）。
Future<String?> showPrismTextDialog(
  BuildContext context, {
  required String title,
  required String initial,
  required String hint,
  String confirmLabel = '保存',
  bool allowEmpty = false,
}) async {
  final controller = TextEditingController(text: initial);
  String? error;
  final result = await showFloatingDialog<String>(
    context: context,
    child: StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: title,
        hasFields: true,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              final text = controller.text.trim();
              if (!allowEmpty && text.isEmpty) {
                setS(() => error = '内容不能为空');
                return;
              }
              Navigator.of(ctx).pop(text);
            },
            child: Text(confirmLabel),
          ),
        ],
        child: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(hintText: hint, errorText: error),
        ),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => controller.dispose());
  return result;
}

/// 确认弹窗（支持危险操作红色按钮）。
Future<bool> showPrismConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确认',
  String cancelLabel = '取消',
  bool destructive = false,
}) async {
  final ok = await showFloatingDialog<bool>(
    context: context,
    child: AlertDialog(
      title: title,
      destructive: destructive,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
      child: Text(message),
    ),
  );
  return ok == true;
}
