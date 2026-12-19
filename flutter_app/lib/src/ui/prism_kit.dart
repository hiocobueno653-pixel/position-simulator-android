import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';

const double kSegmentedOverhang = 10.0;

enum PrismGlyphTone { connection, data, settings, system }

extension AppStatusColors on ColorScheme {
  Color get okFill => brightness == Brightness.dark
      ? const Color(0xFF30D158)
      : const Color(0xFF34C759);
  Color get onOkFill => Colors.white;
  Color get warnFill => brightness == Brightness.dark
      ? const Color(0xFFFF9F0A)
      : const Color(0xFFFF9500);
  Color get systemFill => brightness == Brightness.dark
      ? const Color(0xFF5E5CE6)
      : const Color(0xFF5856D6);
  Color get onDangerFill => Colors.white;
}

bool _isMonochromeColor(Color color) {
  final r = (color.r * 255).round();
  final g = (color.g * 255).round();
  final b = (color.b * 255).round();
  return (r - g).abs() <= 4 && (g - b).abs() <= 4 && (r - b).abs() <= 4;
}

/// 仿 iOS 设置页圆角底板图标徽章，自动适配 `prism_ui` 动态配色与明暗模式。
class PrismGlyphBadge extends StatelessWidget {
  final Glyph glyph;
  final PrismGlyphTone tone;
  const PrismGlyphBadge({super.key, required this.glyph, required this.tone});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final mono = _isMonochromeColor(cs.primary);
    final (Color plate, Color ink) = mono
        ? switch (tone) {
            PrismGlyphTone.connection => (cs.primary, cs.onPrimary),
            _ => (cs.surfaceContainerHighest, cs.onSurface),
          }
        : switch (tone) {
            PrismGlyphTone.connection => (cs.primary, cs.onPrimary),
            PrismGlyphTone.data => (cs.okFill, cs.onOkFill),
            PrismGlyphTone.settings => (cs.warnFill, Colors.white),
            PrismGlyphTone.system => (cs.systemFill, Colors.white),
          };
    return DecoratedBox(
      decoration: ShapeDecoration(color: plate, shape: AppShape.sm),
      child: SizedBox.square(
        dimension: 30,
        child: Center(child: GlyphIcon(glyph, size: 17, color: ink, fill: 1)),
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

String themeModeLabel(int index) => switch (index) {
  1 => '浅色',
  2 => '深色',
  _ => '跟随系统',
};

String colorStyleLabel(int index) => switch (index) {
  1 => '浸染',
  2 => '柔和',
  3 => '纯净',
  _ => '鲜明',
};

String seedColorLabel(int colorValue) => kPrismSeedColors
    .firstWhere(
      (p) => p.color == colorValue,
      orElse: () => kPrismSeedColors.first,
    )
    .name;

ThemeData buildPrismTheme({
  required Color seedColor,
  required Brightness brightness,
  required ColorStyle style,
}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: brightness,
    style: style,
  );
  return ThemeData(colorScheme: scheme, elevatedColorScheme: scheme.elevated);
}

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
/// 自动使用 `prism_ui` 的 `TonalButtonTheme(glass: ...)`、`TonalButtonGroup`、`genActions`
/// 与 `AppTextStyle.pageTitle`，确保顶栏按钮呈现原生液态玻璃胶囊并带有规范边距。
ScaffoldBar buildPrismBar({
  required String title,
  Widget? leading,
  List<Widget> actions = const [],
  bool groupActions = false,
  bool rootPage = true,
  bool centerTitle = false,
  Color? backgroundColor,
}) => ScaffoldBar(
  isCompact: false,
  listenable: const _StaticListenable(),
  loading: const _StaticBoolListenable(false),
  backgroundColor: backgroundColor,
  builder: (context) {
    final glass = LiquidGlassScope.of(context);
    final cs = context.colorScheme;
    final barLeading = leading == null
        ? null
        : Center(
            child: TonalButtonTheme(
              glass: glass,
              size: TonalButtonSize.bar,
              child: ElasticPress(child: leading),
            ),
          );
    final List<Widget> barActions;
    if (actions.isEmpty) {
      barActions = const [];
    } else if (groupActions && actions.length > 1) {
      barActions = genActions([
        TonalButtonTheme(
          glass: glass,
          size: TonalButtonSize.bar,
          child: TonalButtonGroup(size: TonalButtonSize.bar, children: actions),
        ),
      ], edge: AppBarActionEdge.container);
    } else {
      barActions = genActions([
        for (final action in actions)
          TonalButtonTheme(
            glass: glass,
            size: TonalButtonSize.bar,
            child: ElasticPress(child: action),
          ),
      ], edge: AppBarActionEdge.container);
    }
    return AppBar(
      leading: barLeading,
      title: Text(title),
      titleTextStyle: rootPage
          ? AppTextStyle.pageTitle
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurface)
          : AppTextStyle.title3
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurface),
      titleSpacing: leading == null ? 16 : 0,
      actions: barActions,
      centerTitle: centerTitle,
    );
  },
);

/// 供 `PrismScaffold.body` 使用的标准滚动容器：
/// 在 `PrismScaffold` 子树内读取 `contentTopPadding` / `sectionsTopPadding` 与 `BottomInsetScope`，
/// 避免内容与悬浮顶栏或底部液态玻璃导航栏重叠，并在宽屏设备自动居中。
class PrismScrollBody extends StatelessWidget {
  final List<Widget> children;
  final bool startsWithSection;
  final bool includeDockInset;
  final ScrollController? controller;

  const PrismScrollBody({
    super.key,
    required this.children,
    this.startsWithSection = false,
    this.includeDockInset = true,
    this.controller,
  });

  @override
  Widget build(BuildContext context) {
    final topPad = startsWithSection
        ? context.sectionsTopPadding
        : context.contentTopPadding;
    final bottomPad = includeDockInset
        ? BottomInsetScope.of(context) + 20
        : MediaQuery.paddingOf(context).bottom + 24;
    final width = MediaQuery.sizeOf(context).width;
    final horizontal = width >= 720 ? (width - 680) / 2 : 16.0;
    return RepaintBoundary(
      child: CustomScrollView(
        controller: controller,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              horizontal,
              topPad,
              horizontal,
              bottomPad,
            ),
            sliver: SliverList.list(children: children),
          ),
        ],
      ),
    );
  }
}

/// 只在页面处于当前路由且所在标签页激活时监听 AppState。
/// 避免不可见页面被 `_tick` 的高频 `notifyListeners()` 反复重建，减少滚动残影与卡顿。
class AppStateListener extends StatelessWidget {
  final AppState state;
  final WidgetBuilder builder;

  const AppStateListener({
    super.key,
    required this.state,
    required this.builder,
  });

  @override
  Widget build(BuildContext context) {
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    final active = PageActivityScope.isActiveOf(context) && current;
    if (!active) return builder(context);
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) => builder(context),
    );
  }
}

/// 兼容 `generateSection` / `generateGroup` 分组圆角与细分割线的自定义卡片容器。
/// 当位于分组内部时自动采用首尾 `AppCorner.xl`、中间直角的超椭圆连接，并在非末项绘制像素对齐分割线。
class PrismGroupedCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets? padding;
  final bool inert;
  final bool isSelected;
  final VoidCallback? onPressed;
  final double separatorIndent;

  const PrismGroupedCard({
    super.key,
    required this.child,
    this.padding,
    this.inert = true,
    this.isSelected = false,
    this.onPressed,
    this.separatorIndent = 16.0,
  });

  @override
  Widget build(BuildContext context) {
    final position = ItemPositionProvider.of(context)?.position;
    final radius = position == null ? AppRadius.xl : listItemRadiusOf(position);
    final showSeparator =
        position != null &&
        position != ItemPosition.end &&
        position != ItemPosition.startAndEnd;
    final card = Card(
      inert: inert && onPressed == null,
      isSelected: isSelected,
      onPressed: onPressed,
      shape: AppShape.of(radius),
      padding: padding,
      child: SizedBox(width: double.infinity, child: child),
    );
    if (!showSeparator) return card;
    return CustomPaint(
      foregroundPainter: _GroupSeparatorPainter(
        color: Divider.colorOf(context),
        startIndent: separatorIndent,
        endIndent: 14.0,
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      ),
      child: card,
    );
  }
}

class _GroupSeparatorPainter extends CustomPainter {
  final Color color;
  final double startIndent;
  final double endIndent;
  final double devicePixelRatio;

  const _GroupSeparatorPainter({
    required this.color,
    required this.startIndent,
    required this.endIndent,
    required this.devicePixelRatio,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final thickness = devicePixelRatio > 0 ? 1.0 / devicePixelRatio : 0.5;
    final left = startIndent.clamp(0.0, size.width);
    final right = (size.width - endIndent).clamp(left, size.width);
    if (right <= left) return;
    canvas.drawRect(
      Rect.fromLTRB(left, size.height - thickness, right, size.height),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _GroupSeparatorPainter oldDelegate) =>
      color != oldDelegate.color ||
      startIndent != oldDelegate.startIndent ||
      endIndent != oldDelegate.endIndent ||
      devicePixelRatio != oldDelegate.devicePixelRatio;
}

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
      padding: const EdgeInsets.symmetric(horizontal: 14),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.disabled) ? cs.onSurface.opacity12 : bg,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) =>
            states.contains(WidgetState.disabled) ? cs.onSurface.opacity38 : fg,
      ),
      shape: AppShape.full,
      textStyle: AppTextStyle.headline.of(context, emphasized: true),
    );
    final labelWidget = Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      softWrap: false,
    );
    return ElasticPress(
      enabled: !loading && onPressed != null,
      child: loading
          ? FilledButton(
              onPressed: null,
              style: style,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ActivityIndicator(size: 16, color: cs.onSurface.opacity38),
                  const SizedBox(width: 8),
                  const Text(
                    '启动中…',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            )
          : glyph == null
          ? FilledButton(onPressed: onPressed, style: style, child: labelWidget)
          : FilledButton.icon(
              onPressed: onPressed,
              style: style,
              icon: GlyphIcon(glyph!, size: 19, fill: 1),
              label: labelWidget,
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
/// 可点击行使用原生 `DecorationListItem`（自带首尾超椭圆与按压隐藏分割线）；
/// 静态/开关行使用 `PrismGroupedCard` + `ListRow` 保持启用态文字对比度与一致分组外观。
class PrismRowCard extends StatelessWidget {
  final Widget? leading;
  final String title;
  final Color? titleColor;
  final String? subtitle;
  final Color? subtitleColor;
  final String? valueText;
  final Color? valueColor;
  final double valueMaxWidth;
  final Widget? trailing;
  final bool showChevron;
  final bool isSelected;
  final VoidCallback? onPressed;

  const PrismRowCard({
    super.key,
    this.leading,
    required this.title,
    this.titleColor,
    this.subtitle,
    this.subtitleColor,
    this.valueText,
    this.valueColor,
    this.valueMaxWidth = 196,
    this.trailing,
    this.showChevron = false,
    this.isSelected = false,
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
              constraints: BoxConstraints(maxWidth: valueMaxWidth),
              child: Text(
                valueText!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: valueColor ?? cs.onSurfaceVariant),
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
    final titleWidget = Text(
      title,
      style: titleColor == null ? null : TextStyle(color: titleColor),
    );
    final subtitleWidget = subtitle == null
        ? null
        : Text(
            subtitle!,
            style: subtitleColor == null
                ? null
                : TextStyle(color: subtitleColor),
          );
    if (onPressed != null) {
      return DecorationListItem(
        leading: leading,
        title: titleWidget,
        subtitle: subtitleWidget,
        trailing: right,
        isSelected: isSelected,
        onPressed: onPressed,
      );
    }
    return PrismGroupedCard(
      inert: true,
      isSelected: isSelected,
      separatorIndent: leading != null ? 62.0 : 16.0,
      child: ListRow(
        leading: leading,
        title: titleWidget,
        subtitle: subtitleWidget,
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
              decoration: InputDecoration(hintText: title, errorText: error),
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
