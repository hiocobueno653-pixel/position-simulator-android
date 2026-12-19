import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'prism_glyphs.dart';

/// 预设主题种子色（驱动 `prism_ui` 四套 HCT 动态色彩风格与原生 `GlyphBadge` 色板）。
const List<({String name, int color})> kPrismSeedColors = [
  (name: '晴空蓝', color: 0xFF007AFF),
  (name: '深海靛', color: 0xFF5856D6),
  (name: '翡翠青', color: 0xFF0EA5A4),
  (name: '森林绿', color: 0xFF34C759),
  (name: '琥珀橙', color: 0xFFFF9500),
  (name: '珊瑚红', color: 0xFFFF3B30),
  (name: '玫瑰粉', color: 0xFFFF2D55),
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
  bool pureBlack = false,
}) {
  final scheme = ColorScheme.fromSeed(
    seedColor: seedColor,
    brightness: brightness,
    style: style,
  );
  return ThemeData(colorScheme: pureBlack ? scheme.toPureBlack(true) : scheme);
}

/// `prism_ui` 原生空状态插画集合（驱动 `NullStatus` 的变形几何底形、描边填充与轨道装饰动效）。
class AppIllustration implements Illustration {
  const AppIllustration._(this.glyph, {this.isError = false});

  static const route = AppIllustration._(AppGlyphs.routePath);
  static const history = AppIllustration._(AppGlyphs.historyClock);
  static const nfc = AppIllustration._(AppGlyphs.nfc);
  static const map = AppIllustration._(AppGlyphs.map);
  static const error = AppIllustration._(AppGlyphs.info, isError: true);

  @override
  final Glyph glyph;

  @override
  final bool isError;
}

/// 基于 `prism_ui` 原生 `EmptyIllustration` 的空状态卡片（避免在滚动页中嵌套内部滚动容器）。
class PrismEmptyCard extends StatelessWidget {
  final Illustration illustration;
  final String title;
  final String description;
  final Widget? action;
  final double dimension;

  const PrismEmptyCard({
    super.key,
    required this.illustration,
    required this.title,
    required this.description,
    this.action,
    this.dimension = 104,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Card(
      inert: true,
      radius: AppCorner.xl,
      padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 26),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            EmptyIllustration(type: illustration, dimension: dimension),
            const SizedBox(height: 12),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppTextStyle.headline
                  .of(context)
                  .copyWith(color: cs.onSurface),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: Text(
                description,
                textAlign: TextAlign.center,
                style: AppTextStyle.footnote
                    .of(context)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ),
            if (action != null) ...[const SizedBox(height: 16), action!],
          ],
        ),
      ),
    );
  }
}

/// 全局顶部 iOS 风格通知横幅（通过 `PrismApp` 内置 `BannerHost` 展示）。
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

/// 推送使用 `prism_ui` 标准卡片转场（带侧滑返回与背景缩放）的新页面。
Future<T?> pushPrismPage<T>(BuildContext context, Widget page) =>
    Navigator.of(context).push<T>(CardPageRoute<T>(builder: (_) => page));

/// 通用顶部悬浮 `ScaffoldBar` 构造器。
/// 使用 `prism_ui` 原生 `LiquidGlassGroup`、`TonalButtonTheme(glass: ...)`、`TonalButtonGroup`、
/// `genActions`、`appBarActionInset` 与可选 `LoadingBar`，与页面列表边距精确对齐。
ScaffoldBar buildPrismBar({
  required String title,
  Widget? leading,
  List<Widget> actions = const [],
  bool groupActions = false,
  bool rootPage = true,
  bool centerTitle = false,
  Color? backgroundColor,
  Listenable? listenable,
  ValueListenable<bool>? loading,
}) => ScaffoldBar(
  isCompact: false,
  listenable: listenable ?? const _StaticListenable(),
  loading: loading ?? const _StaticBoolListenable(false),
  backgroundColor: backgroundColor,
  builder: (context) {
    final glass = LiquidGlassScope.of(context);
    final cs = context.colorScheme;
    final compact = isCompactBar(context, ViewScope.isMobileOf(context));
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
    return LiquidGlassGroup(
      child: AppBar(
        leading: barLeading,
        title: Text(title),
        titleTextStyle: rootPage
            ? AppTextStyle.pageTitle
                  .of(context, emphasized: true)
                  .copyWith(color: cs.onSurface)
            : AppTextStyle.title3
                  .of(context, emphasized: true)
                  .copyWith(color: cs.onSurface),
        titleSpacing: leading == null ? appBarActionInset(context, compact) : 0,
        actions: barActions,
        centerTitle: centerTitle,
      ),
    );
  },
);

/// 紧凑表单抽屉（`showFormSheet` / `showSheet`）专用的顶部工具栏。
ScaffoldBar buildPrismSheetBar({
  required String title,
  Widget? leading,
  List<Widget> actions = const [],
  Listenable? listenable,
  ValueListenable<bool>? loading,
}) => ScaffoldBar(
  isCompact: true,
  listenable: listenable ?? const _StaticListenable(),
  loading: loading ?? const _StaticBoolListenable(false),
  builder: (context) {
    final cs = context.colorScheme;
    final barLeading = leading == null
        ? null
        : Center(
            child: TonalButtonTheme(
              size: TonalButtonSize.section,
              child: ElasticPress(child: leading),
            ),
          );
    final barActions = actions.isEmpty
        ? const <Widget>[]
        : genActions([
            for (final action in actions)
              TonalButtonTheme(
                size: TonalButtonSize.section,
                child: ElasticPress(child: action),
              ),
          ], edge: AppBarActionEdge.container);
    return AppBar(
      toolbarHeight: sheetToolbarHeight,
      leading: barLeading,
      title: Text(title),
      titleTextStyle: AppTextStyle.headline
          .of(context, emphasized: true)
          .copyWith(color: cs.onSurface),
      centerTitle: true,
      actions: barActions,
    );
  },
);

/// 供 `PrismScaffold.body` 使用的响应滚动容器。
/// 自动对齐 `ListInsets.of(context)`、悬浮顶栏与底部导航栏/侧边栏安全边距，宽屏居中限宽。
class PrismScrollBody extends StatelessWidget {
  final List<Widget> children;
  final bool startsWithSection;
  final bool includeDockInset;
  final ScrollController? controller;
  final double maxWidth;

  const PrismScrollBody({
    super.key,
    required this.children,
    this.startsWithSection = false,
    this.includeDockInset = true,
    this.controller,
    this.maxWidth = 720.0,
  });

  @override
  Widget build(BuildContext context) {
    final topPad = startsWithSection
        ? context.sectionsTopPadding
        : context.contentTopPadding;
    final sysBottom = MediaQuery.paddingOf(context).bottom;
    final dockInset = includeDockInset ? BottomInsetScope.of(context) : 0.0;
    final bottomPad = math.max(dockInset, sysBottom) + 22.0;
    final width = MediaQuery.sizeOf(context).width;
    final listMargin = context.listInsets.margin;
    final horizontal = width > maxWidth + listMargin * 2
        ? (width - maxWidth) / 2
        : listMargin;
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

/// 只在页面处于当前路由且所在标签页激活时监听 AppState，防止后台页面因高频模拟 tick 无谓重建。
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

/// 兼容 `generateSection` / `generateGroup` 分组圆角与像素对齐分割线的卡片容器。
/// 用于分组内的自定义内容块、开关行和只读状态行，左右内边距严格跟随 `ListInsets.of(context)`。
class PrismGroupedCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final bool inert;
  final bool isSelected;
  final VoidCallback? onPressed;
  final double? separatorStartIndent;

  const PrismGroupedCard({
    super.key,
    required this.child,
    this.padding,
    this.inert = true,
    this.isSelected = false,
    this.onPressed,
    this.separatorStartIndent,
  });

  @override
  Widget build(BuildContext context) {
    final position = ItemPositionProvider.of(context)?.position;
    final radius = position == null ? AppRadius.xl : listItemRadiusOf(position);
    final insets = context.listInsets;
    final showSeparator =
        position != null &&
        position != ItemPosition.end &&
        position != ItemPosition.startAndEnd;
    final resolvedPadding = padding?.resolve(Directionality.of(context));
    final card = Card(
      inert: inert && onPressed == null,
      isSelected: isSelected,
      onPressed: onPressed,
      shape: AppShape.of(radius),
      padding: resolvedPadding,
      child: SizedBox(width: double.infinity, child: child),
    );
    if (!showSeparator) return card;
    return CustomPaint(
      foregroundPainter: _AlignedSeparatorPainter(
        color: Divider.colorOf(context),
        startIndent: separatorStartIndent ?? insets.leading,
        endIndent: insets.leading,
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
      ),
      child: card,
    );
  }
}

class _AlignedSeparatorPainter extends CustomPainter {
  final Color color;
  final double startIndent;
  final double endIndent;
  final double devicePixelRatio;

  const _AlignedSeparatorPainter({
    required this.color,
    required this.startIndent,
    required this.endIndent,
    required this.devicePixelRatio,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pixels = (devicePixelRatio * 0.75).round();
    final thickness =
        (pixels < 1 ? 1 : pixels) /
        (devicePixelRatio > 0 ? devicePixelRatio : 1.0);
    final left = startIndent.clamp(0.0, size.width);
    final right = (size.width - endIndent).clamp(left, size.width);
    if (right <= left) return;
    canvas.drawRect(
      Rect.fromLTRB(left, size.height - thickness, right, size.height),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(covariant _AlignedSeparatorPainter oldDelegate) =>
      color != oldDelegate.color ||
      startIndent != oldDelegate.startIndent ||
      endIndent != oldDelegate.endIndent ||
      devicePixelRatio != oldDelegate.devicePixelRatio;
}

/// 导航栏返回按钮。
Widget prismBackButton(BuildContext context, {VoidCallback? onPressed}) =>
    AppBarActionButton(
      data: IconButtonData(
        glyph: Glyphs.chevronBack,
        tooltip: '返回',
        onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
      ),
    );

/// 表单抽屉关闭按钮。
Widget prismCloseButton(BuildContext context, {VoidCallback? onPressed}) =>
    AppBarActionButton(
      data: IconButtonData(
        glyph: Glyphs.close,
        tooltip: '关闭',
        onPressed: onPressed ?? () => Navigator.of(context).maybePop(),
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

/// 带呼吸脉冲光环的实时运行状态指示点。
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
    final reduce = context.disableAnimations;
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
                    color: widget.color.withValues(alpha: 0.24 * (1 - t)),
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

/// 液态玻璃浮层胶囊（自动随 `LiquidGlassScope` 切换为真 GLSL 玻璃或高对比浮层表面）。
class PrismGlassPill extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final BorderRadius? borderRadius;

  const PrismGlassPill({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    this.borderRadius,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final radius = borderRadius ?? AppRadius.full;
    final inner = Padding(padding: padding, child: child);
    final body = glass
        ? LiquidGlass(
            style: LiquidGlassStyle.regular(cs),
            borderRadius: borderRadius,
            child: inner,
          )
        : Surface(
            color: SurfaceLevel.floatingOf(cs).colorOf(cs),
            shape: AppShape.of(radius),
            elevation: 2,
            shadowColor: cs.shadow,
            child: inner,
          );
    if (onTap == null) return body;
    return ElasticPress(
      child: PressRegion(shape: AppShape.of(radius), onTap: onTap, child: body),
    );
  }
}

/// 带弹性按压手感的实心主操作按钮（支持语义色与内置加载指示器）。
class PrismActionButton extends StatelessWidget {
  final String label;
  final Glyph? glyph;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final bool loading;
  final double height;
  final VoidCallback? onPressed;

  const PrismActionButton({
    super.key,
    required this.label,
    this.glyph,
    this.backgroundColor,
    this.foregroundColor,
    this.loading = false,
    this.height = 50,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final bg = backgroundColor ?? cs.primary;
    final fg = foregroundColor ?? cs.onPrimary;
    final style = ButtonStyle(
      minimumSize: Size(0, height),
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

/// 等宽数值指标托盘（将多个 `PrismMetricTile` 置于 `SurfaceLevel.block` 内嵌圆角托盘中）。
class PrismMetricTray extends StatelessWidget {
  final List<PrismMetricTile> tiles;
  const PrismMetricTray({super.key, required this.tiles});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final divColor = Divider.colorOf(context);
    return Surface(
      color: SurfaceLevel.block.colorOf(cs),
      shape: AppShape.lg,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: IntrinsicHeight(
          child: Row(
            children: [
              for (var i = 0; i < tiles.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: SizedBox(
                      width: 1,
                      child: ColoredBox(color: divColor),
                    ),
                  ),
                tiles[i],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 等宽数值指标块（用于首页实时面板、传感器与历史统计卡片）。
class PrismMetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final Color? valueColor;

  const PrismMetricTile({
    super.key,
    required this.label,
    required this.value,
    this.unit = '',
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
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
                  style: AppTextStyle.title2
                      .of(context, emphasized: true)
                      .copyWith(
                        color: valueColor ?? cs.onSurface,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                ),
              ),
              if (unit.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Text(
                    unit,
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 标准 `prism_ui` 分组列表项：
/// 可点击行直接使用原生 `DecorationListItem`（享受原生像素对齐分割线与按压隐藏效果）；
/// 静态／开关行使用 `PrismGroupedCard` + `ListRow`，与可点击行保持完全一致的 `ListInsets` 与标题缩进。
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
    final insets = context.listInsets;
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
                style: context.listValueStyle.copyWith(
                  color: valueColor ?? cs.onSurfaceVariant,
                ),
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
    final hasBadge = leading is GlyphBadge;
    final sepStart = leading == null
        ? insets.leading
        : insets.leading +
              (hasBadge
                  ? listBadgeSize + listBadgeTitleGap
                  : listLeadingSlotWidth + listLeadingTitleGap);
    return PrismGroupedCard(
      inert: true,
      isSelected: isSelected,
      separatorStartIndent: sepStart,
      child: ListRow(
        leading: leading,
        padding: EdgeInsetsDirectional.only(
          start: insets.leading,
          end: right == null ? insets.leading : insets.trailing,
        ),
        title: titleWidget,
        subtitle: subtitleWidget,
        trailing: right,
      ),
    );
  }
}

/// 数值输入弹窗（原生 `prism_ui` Liquid Glass AlertDialog + 校验）。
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
