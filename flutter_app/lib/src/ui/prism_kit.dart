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

/// 内容较多的表单抽屉：允许展开到约 92% 屏高，避免默认停在半屏导致内容显示不全。
Future<T?> showTallFormSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  List<double> detents = const [0.92],
}) => showFormSheet<T>(
  context: context,
  props: SheetProps(detents: detents),
  builder: builder,
);

/// 表单抽屉内容顶部内边距：紧凑抽屉的顶栏浮在内容之上，至少要留出工具栏高度，
/// 否则第一行文字会被标题栏遮住。
double sheetBodyTopPadding(BuildContext context) =>
    math.max(context.sectionsTopPadding, sheetToolbarHeight + 12);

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

/// 页面内容与顶部悬浮栏之间的额外留白（在 prism_ui 默认间距之上再留出呼吸感）。
const double scrollTopGap = 14.0;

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
    final topPad =
        (startsWithSection
            ? context.sectionsTopPadding
            : context.contentTopPadding) +
        scrollTopGap;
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

/// 带弹性按压手感的主操作按钮：启用液态玻璃时为着色玻璃材质（Liquid Glass），
/// 关闭玻璃时退回实心按钮并带柔和投影；支持语义色与内置加载指示器。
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
    final glass = LiquidGlassScope.of(context);
    final enabled = !loading && onPressed != null;
    final textStyle = AppTextStyle.headline
        .of(context, emphasized: true)
        .copyWith(color: enabled ? fg : cs.onSurface.opacity38);
    final labelWidget = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (loading) ...[
          ActivityIndicator(size: 16, color: cs.onSurface.opacity38),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              '启动中…',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textStyle,
            ),
          ),
        ] else ...[
          if (glyph != null) ...[
            GlyphIcon(glyph!, size: 19, fill: 1, color: textStyle.color),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              softWrap: false,
              style: textStyle,
            ),
          ),
        ],
      ],
    );
    final shadow = BoxShadow(
      color: bg.withValues(alpha: enabled ? 0.30 : 0.0),
      blurRadius: 16,
      offset: const Offset(0, 6),
    );
    if (glass) {
      return ElasticPress(
        enabled: enabled,
        child: PressRegion(
          shape: AppShape.full,
          onTap: enabled ? onPressed : null,
          child: LiquidGlass(
            style: LiquidGlassStyle.tinted(
              cs,
              enabled ? bg : cs.onSurface.opacity12,
            ),
            borderRadius: BorderRadius.circular(height / 2),
            shadows: [shadow],
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(child: labelWidget),
              ),
            ),
          ),
        ),
      );
    }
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
    return DecoratedBox(
      decoration: ShapeDecoration(shape: AppShape.full, shadows: [shadow]),
      child: ElasticPress(
        enabled: enabled,
        child: FilledButton(
          onPressed: enabled ? onPressed : null,
          style: style,
          child: labelWidget,
        ),
      ),
    );
  }
}

/// 液态玻璃卡片：启用玻璃时为 `LiquidGlass` 玻璃面板，关闭时退回普通 `Card`。
class PrismGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final double radius;

  const PrismGlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = AppCorner.xl,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final inner = Padding(padding: padding, child: child);
    if (!glass) {
      return Card(
        inert: true,
        radius: radius,
        padding: padding,
        child: SizedBox(width: double.infinity, child: child),
      );
    }
    return LiquidGlass(
      style: LiquidGlassStyle.regular(cs),
      borderRadius: BorderRadius.circular(radius),
      shadows: [
        BoxShadow(
          color: cs.shadow.withValues(alpha: 0.10),
          blurRadius: 22,
          offset: const Offset(0, 8),
        ),
      ],
      child: SizedBox(width: double.infinity, child: inner),
    );
  }
}

/// 独立玻璃行卡片：与 `PrismGlassCard` 同一材质，用于不在分组列表中的单行入口，
/// 避免独立 `PrismRowCard` 出现方角 / 扁平背景与周围材质割裂。
class PrismGlassRow extends StatelessWidget {
  final Glyph glyph;
  final GlyphTone tone;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget? trailing;
  final bool showChevron;
  final VoidCallback? onTap;

  const PrismGlassRow({
    super.key,
    required this.glyph,
    required this.tone,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.trailing,
    this.showChevron = true,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final content = Row(
      children: [
        GlyphBadge(glyph: glyph, tone: tone),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.headline
                    .of(context)
                    .copyWith(color: cs.onSurface),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTextStyle.caption1
                      .of(context)
                      .copyWith(color: subtitleColor ?? cs.onSurfaceVariant),
                ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
        if (showChevron) ...[
          const SizedBox(width: 4),
          GlyphIcon(
            Glyphs.chevronForward,
            size: 16,
            color: cs.onSurfaceVariant.opacity60,
          ),
        ],
      ],
    );
    final card = PrismGlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: content,
    );
    if (onTap == null) return card;
    return ElasticPress(
      child: PressRegion(
        shape: AppShape.of(BorderRadius.circular(AppCorner.xl)),
        onTap: onTap,
        child: card,
      ),
    );
  }
}

/// 锚定菜单项：用于 [PrismMenuAnchor] 的紧凑下拉 / 更多菜单。
class PrismMenuEntry {
  final String label;
  final Glyph? glyph;
  final bool danger;
  final bool? checked;
  final bool sectionStart;
  final VoidCallback? onPressed;

  const PrismMenuEntry({
    required this.label,
    this.glyph,
    this.danger = false,
    this.checked,
    this.sectionStart = false,
    this.onPressed,
  });
}

/// 以触发控件为锚点的弹出菜单。
///
/// 菜单通过 [CompositedTransformFollower] 跟随触发控件所在图层，紧贴控件下方展开
/// （下方空间不足时翻到控件正上方），不依赖 navigator / 页面坐标换算；页面滚动、
/// 转场动画或异形屏位移时位置依然准确。
class PrismMenuAnchor extends StatefulWidget {
  final Widget Function(BuildContext context, VoidCallback open) targetBuilder;
  final List<PrismMenuEntry> Function(BuildContext context) menuBuilder;

  /// 为 true 时菜单右边缘与触发控件右边缘对齐（下拉选择行 / 右上角 ⋯ 菜单），
  /// 否则左边缘对齐。
  final bool alignEnd;

  const PrismMenuAnchor({
    super.key,
    required this.targetBuilder,
    required this.menuBuilder,
    this.alignEnd = true,
  });

  @override
  State<PrismMenuAnchor> createState() => _PrismMenuAnchorState();
}

class _PrismMenuAnchorState extends State<PrismMenuAnchor> {
  final LayerLink _link = LayerLink();
  final GlobalKey _targetKey = GlobalKey();
  final GlobalKey<_PrismMenuOverlayState> _overlayKey = GlobalKey();
  OverlayEntry? _entry;
  ScrollPosition? _scroll;
  LocalHistoryEntry? _historyEntry;
  bool _removingHistory = false;

  void _open() {
    if (_entry != null || !mounted) return;
    final overlay = Overlay.of(context);
    final box = _targetKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize || !box.attached) return;
    final target = box.localToGlobal(Offset.zero) & box.size;
    final media = MediaQuery.of(context);
    final entries = widget.menuBuilder(context);
    if (entries.isEmpty) return;
    final sections = entries.where((e) => e.sectionStart).length;
    final rowExtent = MediaQuery.textScalerOf(
      context,
    ).scale(AppTextStyle.subheadline.leading);
    final estimate = entries.length * (rowExtent + 24) + 16 + sections * 17;
    final spaceBelow = math.max(
      0.0,
      media.size.height - media.padding.bottom - target.bottom,
    );
    final spaceAbove = math.max(0.0, target.top - media.padding.top);
    final flip =
        spaceBelow < estimate + 22 && spaceAbove > spaceBelow;
    final width = (media.size.width * 0.5).clamp(176.0, 232.0);
    // 水平方向保证菜单不越出屏幕左右 16dp 安全边距。
    const edgeMargin = 16.0;
    final desiredLeft = widget.alignEnd ? target.right - width : target.left;
    final clampedLeft = desiredLeft.clamp(
      edgeMargin,
      math.max(edgeMargin, media.size.width - edgeMargin - width),
    );
    final dx = clampedLeft - desiredLeft;
    final entry = OverlayEntry(
      builder: (_) => _PrismMenuOverlay(
        key: _overlayKey,
        link: _link,
        entries: entries,
        width: width,
        alignEnd: widget.alignEnd,
        flip: flip,
        dx: dx,
        spaceBelow: spaceBelow,
        spaceAbove: spaceAbove,
        onClosed: _handleClosed,
      ),
    );
    _entry = entry;
    overlay.insert(entry);
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable != null) {
      _scroll = scrollable.position;
      _scroll?.addListener(_handleScroll);
    }
    // 注册本地历史条目：菜单展开期间按系统返回键先收起菜单，不直接退出当前页面。
    final route = ModalRoute.of(context);
    if (route != null) {
      final history = LocalHistoryEntry(onRemove: _handleHistoryRemoved);
      _historyEntry = history;
      route.addLocalHistoryEntry(history);
    }
  }

  void _handleHistoryRemoved() {
    _historyEntry = null;
    if (_removingHistory) return;
    _close();
  }

  void _handleScroll() => _close();

  void _handleClosed(VoidCallback? action) {
    if (!mounted) return;
    _disposeEntry();
    action?.call();
  }

  void _disposeEntry({bool removeHistory = true}) {
    _scroll?.removeListener(_handleScroll);
    _scroll = null;
    final entry = _entry;
    _entry = null;
    entry?.remove();
    final history = _historyEntry;
    _historyEntry = null;
    if (removeHistory && history != null) {
      _removingHistory = true;
      try {
        history.remove();
      } finally {
        _removingHistory = false;
      }
    }
  }

  void _close() {
    if (_entry == null) return;
    final state = _overlayKey.currentState;
    if (state != null && state.mounted) {
      state.dismiss();
    } else {
      _disposeEntry();
    }
  }

  @override
  void dispose() {
    _disposeEntry(removeHistory: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: KeyedSubtree(
        key: _targetKey,
        child: widget.targetBuilder(context, _open),
      ),
    );
  }
}

class _PrismMenuOverlay extends StatefulWidget {
  final LayerLink link;
  final List<PrismMenuEntry> entries;
  final double width;
  final bool alignEnd;
  final bool flip;
  final double dx;
  final double spaceBelow;
  final double spaceAbove;
  final ValueChanged<VoidCallback?> onClosed;

  const _PrismMenuOverlay({
    super.key,
    required this.link,
    required this.entries,
    required this.width,
    required this.alignEnd,
    required this.flip,
    required this.dx,
    required this.spaceBelow,
    required this.spaceAbove,
    required this.onClosed,
  });

  @override
  State<_PrismMenuOverlay> createState() => _PrismMenuOverlayState();
}

class _PrismMenuOverlayState extends State<_PrismMenuOverlay>
    with SingleTickerProviderStateMixin {
  static const _gap = 6.0;
  static const _margin = 16.0;

  final GlobalKey _panelKey = GlobalKey();
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..forward();
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );
  late bool _flip = widget.flip;
  bool _closing = false;
  bool _adjusted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _fitSpace());
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 首帧布局后按真实菜单高度复核：下方放不下时若上方空间更大则翻到上方，反之亦然。
  void _fitSpace() {
    if (!mounted || _adjusted || _closing) return;
    _adjusted = true;
    final box = _panelKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final height = box.size.height;
    final fitsBelow = widget.spaceBelow >= height + _gap + _margin;
    final wantFlip = !fitsBelow && widget.spaceAbove > widget.spaceBelow;
    if (wantFlip != _flip) {
      setState(() => _flip = wantFlip);
    }
  }

  void dismiss() {
    if (_closing) return;
    _closing = true;
    _controller.reverse().whenCompleteOrCancel(() {
      if (mounted) {
        widget.onClosed(null);
      }
    });
  }

  void _pick(PrismMenuEntry entry) {
    if (_closing) return;
    _closing = true;
    void finish() {
      if (mounted) {
        widget.onClosed(entry.onPressed);
      }
    }

    _controller.reverse().whenCompleteOrCancel(finish);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final menuStyle = glass ? LiquidGlassStyle.menu(cs) : null;
    // 下方展开：控件右下角对齐菜单右上角；翻到上方：控件右上角对齐菜单右下角。
    final followerAlignment = widget.alignEnd
        ? Alignment.topRight
        : Alignment.topLeft;
    final flipAlignment = widget.alignEnd
        ? Alignment.bottomRight
        : Alignment.bottomLeft;
    final targetAlignment = _flip
        ? (widget.alignEnd ? Alignment.topRight : Alignment.topLeft)
        : (widget.alignEnd ? Alignment.bottomRight : Alignment.bottomLeft);
    final availableHeight = math.max(
      120.0,
      (_flip ? widget.spaceAbove : widget.spaceBelow) - _gap - _margin,
    );
    final children = <Widget>[];
    for (final entry in widget.entries) {
      if (entry.sectionStart && children.isNotEmpty) {
        children.add(const Divider(height: 17, thickness: 1));
      }
      children.add(
        _PrismMenuRow(entry: entry, onTap: () => _pick(entry)),
      );
    }
    final panel = PopupMenuCard(
      grow: 1,
      origin: null,
      shadows: menuShadows(cs),
      fill: SurfaceLevel.floatingOf(cs).colorOf(cs),
      dim: const Color(0x00000000),
      glass: menuStyle,
      rim: menuStyle == null ? null : LiquidGlassRim.menu(cs),
      bare: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: availableHeight),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(8),
          physics: const ClampingScrollPhysics(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: dismiss,
          ),
        ),
        CompositedTransformFollower(
          link: widget.link,
          showWhenUnlinked: false,
          targetAnchor: targetAlignment,
          followerAnchor: _flip ? flipAlignment : followerAlignment,
          offset: Offset(widget.dx, _flip ? -_gap : _gap),
          child: FadeTransition(
            opacity: _curve,
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.92, end: 1).animate(_curve),
              alignment: _flip ? flipAlignment : followerAlignment,
              child: SizedBox(
                key: _panelKey,
                width: widget.width,
                child: panel,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PrismMenuRow extends StatefulWidget {
  final PrismMenuEntry entry;
  final VoidCallback onTap;

  const _PrismMenuRow({required this.entry, required this.onTap});

  @override
  State<_PrismMenuRow> createState() => _PrismMenuRowState();
}

class _PrismMenuRowState extends State<_PrismMenuRow> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (_pressed != value && mounted) {
      setState(() => _pressed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final entry = widget.entry;
    final enabled = entry.onPressed != null;
    final color = entry.danger ? cs.error : cs.onSurface;
    final foreground = enabled ? color : color.opacity30;
    final pressedColor = cs.brightness == Brightness.dark
        ? const Color(0x40CCCCCC)
        : const Color(0x66BCBCBC);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _setPressed(true),
      onTapUp: (_) => _setPressed(false),
      onTapCancel: () => _setPressed(false),
      onTap: enabled ? widget.onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: _pressed ? pressedColor : null,
          borderRadius: BorderRadius.circular(AppCorner.md),
        ),
        child: Row(
          children: [
            if (entry.glyph != null) ...[
              GlyphIcon(entry.glyph!, size: 20, color: foreground),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Text(
                entry.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyle.subheadline
                    .of(context)
                    .copyWith(color: foreground),
              ),
            ),
            if (entry.checked != null) ...[
              const SizedBox(width: 8),
              if (entry.checked!)
                GlyphIcon(Glyphs.check, size: 16, color: foreground)
              else
                const SizedBox(width: 16),
            ],
          ],
        ),
      ),
    );
  }
}

/// 内联下拉选择行（FlClash 风格 ⇅）：右侧显示当前值，点按在该行处弹出紧凑菜单，
/// 而不是打开整页抽屉。
class PrismPickRow extends StatelessWidget {
  final String title;
  final String value;
  final List<String> options;
  final int current;
  final ValueChanged<int> onPick;
  final Glyph? glyph;
  final GlyphTone tone;

  const PrismPickRow({
    super.key,
    required this.title,
    required this.value,
    required this.options,
    required this.current,
    required this.onPick,
    this.glyph,
    this.tone = GlyphTone.connection,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final trailing = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppTextStyle.subheadline
              .of(context)
              .copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(width: 4),
        GlyphIcon(
          Glyphs.sort,
          size: 15,
          color: cs.onSurfaceVariant.opacity60,
        ),
      ],
    );
    return PrismMenuAnchor(
      // 下拉菜单紧贴该行下方（空间不足时翻到上方）、右侧对齐，位置始终跟随该行。
      alignEnd: true,
      targetBuilder: (context, open) => PrismRowCard(
        leading: glyph == null ? null : GlyphBadge(glyph: glyph!, tone: tone),
        title: title,
        trailing: trailing,
        onPressed: open,
      ),
      menuBuilder: (context) => [
        for (var i = 0; i < options.length; i++)
          PrismMenuEntry(
            label: options[i],
            checked: i == current,
            onPressed: () => onPick(i),
          ),
      ],
    );
  }
}

/// 正方形／长方形功能卡片（用于两列并排的网格布局）。
/// 左上图标徽章，右上可选 trailing，底部标题与一行副标题。
class PrismTile extends StatelessWidget {
  final Glyph glyph;
  final GlyphTone tone;
  final String title;
  final String? subtitle;
  final Color? subtitleColor;
  final Widget? trailing;
  final VoidCallback? onTap;
  final double? height;
  final bool glass;

  const PrismTile({
    super.key,
    required this.glyph,
    required this.tone,
    required this.title,
    this.subtitle,
    this.subtitleColor,
    this.trailing,
    this.onTap,
    this.height,
    this.glass = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            GlyphBadge(glyph: glyph, tone: tone),
            const Spacer(),
            ?trailing,
          ],
        ),
        const SizedBox(height: 6),
        Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTextStyle.headline.of(context).copyWith(color: cs.onSurface),
        ),
        if (subtitle != null && subtitle!.isNotEmpty)
          Text(
            subtitle!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyle.caption1
                .of(context)
                .copyWith(color: subtitleColor ?? cs.onSurfaceVariant),
          ),
      ],
    );
    final padded = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
      child: content,
    );
    final body = height == null ? padded : SizedBox(height: height, child: padded);
    final card = glass
        ? PrismGlassCard(padding: EdgeInsets.zero, radius: AppCorner.lg, child: body)
        : Card(
            inert: true,
            radius: AppCorner.lg,
            padding: EdgeInsets.zero,
            child: body,
          );
    if (onTap == null) return card;
    return ElasticPress(
      child: PressRegion(
        shape: AppShape.of(BorderRadius.circular(AppCorner.lg)),
        onTap: onTap,
        child: card,
      ),
    );
  }
}

/// 两列并排网格：子项按行排列，宽度平分、间距一致。
class PrismTileGrid extends StatelessWidget {
  final List<Widget> children;
  final double spacing;
  final int columns;

  const PrismTileGrid({
    super.key,
    required this.children,
    this.spacing = 10,
    this.columns = 2,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            (constraints.maxWidth - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children)
              SizedBox(width: width, child: child),
          ],
        );
      },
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
