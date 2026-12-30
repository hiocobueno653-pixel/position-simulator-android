import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

/// 路线页顶栏：在「标题 + 搜索/新建按钮」与「搜索输入胶囊 + 关闭按钮」之间做
/// iOS 风格形变过渡（全部基于 prism_ui 的组件与动效语义）：
///
/// - 标题淡出并轻微模糊、缩小；
/// - 搜索按钮所在的圆形膨胀为搜索胶囊，并继续向左展开到整行宽度，内容由模糊变清晰；
/// - 新建按钮淡出，关闭按钮以弹簧缩放从胶囊右侧长出，两者靠近时由 prism_ui 的
///   `GooSurface` / `GooPane` 粘连融合（液滴颈部），落位后分离成独立圆形按钮；
/// - 关闭时按同一时间轴反向播放并恢复标题与两个按钮。
class RoutesSearchBar extends StatefulWidget {
  const RoutesSearchBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.active,
    required this.onOpenSearch,
    required this.onCloseSearch,
    required this.searchAction,
    required this.addAction,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;

  /// 是否处于搜索态（true：搜索顶栏；false：普通顶栏）。
  final bool active;
  final VoidCallback onOpenSearch;
  final VoidCallback onCloseSearch;

  /// 普通态右上角的搜索按钮（已按顶栏主题包裹好的圆形按钮）。
  final Widget searchAction;

  /// 普通态右上角的「新建」按钮（已按顶栏主题包裹好的圆形按钮）。
  final Widget addAction;

  @override
  State<RoutesSearchBar> createState() => _RoutesSearchBarState();
}

class _RoutesSearchBarState extends State<RoutesSearchBar>
    with SingleTickerProviderStateMixin {
  static final _openCurve = SpringCurve(
    SpringDescription.withDurationAndBounce(
      duration: const Duration(milliseconds: 520),
      bounce: 0.1,
    ),
    seconds: 0.6,
  );
  static final _closeCurve = Curves.easeInOutCubic;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
    value: widget.active ? 1 : 0,
  );

  @override
  void didUpdateWidget(covariant RoutesSearchBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    _controller.animateTo(
      widget.active ? 1 : 0,
      curve: widget.active ? _openCurve : _closeCurve,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final compact = isCompactBar(context, ViewScope.isMobileOf(context));
    final inset = appBarActionInset(context, compact);
    final actionGap = AppBarActionEdge.container.gap;
    final reduceMotion = context.disableAnimations;
    const button = 44.0; // TonalButtonSize.bar.button
    const restGap = 10.0; // 落位后胶囊与关闭按钮的间距（大于 GooSurface 融合阈值 8）

    return SizedBox(
      height: pageToolbarHeight,
      width: double.infinity,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final raw = reduceMotion
              ? (widget.active ? 1.0 : 0.0)
              : _controller.value;
          final t = raw.clamp(0.0, 1.0);
          return LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              const barHeight = pageToolbarHeight;
              final top = (barHeight - button) / 2;

              // 各阶段进度
              final titleFade = Curves.easeOut.transform(
                (t / 0.3).clamp(0.0, 1.0),
              );
              final actionsFade = Curves.easeOut.transform(
                (t / 0.24).clamp(0.0, 1.0),
              );
              final expand = Curves.easeOutCubic.transform(
                ((t - 0.04) / 0.78).clamp(0.0, 1.0),
              );
              final growRaw = Curves.easeOutBack.transform(
                ((t - 0.1) / 0.62).clamp(0.0, 1.0),
              );
              final grow = growRaw.clamp(0.0, 1.0);
              final closeScale = growRaw.clamp(0.0, 1.06);
              final contentFade = Curves.easeOutCubic.transform(
                ((t - 0.2) / 0.5).clamp(0.0, 1.0),
              );

              // 搜索胶囊：从搜索按钮的位置膨胀并自右向左展开
              final searchSlotRight = width - inset - button - actionGap;
              final finalPillRight = width - inset - button - restGap;
              final maxPill = math.max(
                button,
                width - inset * 2 - button - restGap,
              );
              final pillRight = lerpDouble(
                searchSlotRight,
                finalPillRight,
                expand,
              )!;
              final pillWidth = lerpDouble(button, maxPill, expand)!;
              final pillLeft = pillRight - pillWidth;

              // 关闭按钮：从新建按钮位置（右侧边缘）以弹簧缩放长出；
              // 生长过程中略向左靠拢胶囊，使两者经 GooSurface 粘连，落位后分离。
              final finalCloseCx = width - inset - button / 2;
              final closeSize = button * closeScale;
              final closeCx = finalCloseCx - 30.0 * (1 - grow);
              final closeLeft = closeCx - closeSize / 2;
              final closeTop = top + (button - closeSize) / 2;

              final showNormal = t < 0.999;
              final showSearch = t > 0;

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (showNormal) ...[
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(start: inset),
                        child: IgnorePointer(
                          ignoring: t > 0.001,
                          child: Opacity(
                            opacity: 1 - titleFade,
                            child: ImageFiltered(
                              enabled: titleFade > 0.02,
                              imageFilter: ImageFilter.blur(
                                sigmaX: 7 * titleFade,
                                sigmaY: 7 * titleFade,
                              ),
                              child: Transform.scale(
                                scale: 1 - 0.05 * titleFade,
                                alignment: AlignmentDirectional.centerStart,
                                child: Transform.translate(
                                  offset: Offset(-8 * titleFade, 0),
                                  child: Text(
                                    '路线',
                                    maxLines: 1,
                                    style: AppTextStyle.pageTitle
                                        .of(context, emphasized: true)
                                        .copyWith(color: cs.onSurface),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(end: inset),
                        child: IgnorePointer(
                          ignoring: t > 0.001,
                          child: Opacity(
                            opacity: 1 - actionsFade,
                            child: ImageFiltered(
                              enabled: actionsFade > 0.02,
                              imageFilter: ImageFilter.blur(
                                sigmaX: 6 * actionsFade,
                                sigmaY: 6 * actionsFade,
                              ),
                              child: Transform.scale(
                                scale: 1 - 0.08 * actionsFade,
                                alignment: AlignmentDirectional.centerEnd,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    widget.searchAction,
                                    SizedBox(width: actionGap),
                                    widget.addAction,
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (showSearch)
                    Positioned.fill(
                      child: IgnorePointer(
                        ignoring: !widget.active || t < 0.985,
                        child: Opacity(
                          opacity: Curves.easeOut.transform(
                            (t / 0.12).clamp(0.0, 1.0),
                          ),
                          child: GooSurface(
                            glass: glass ? LiquidGlassStyle.regular(cs) : null,
                            color: context.raisedSurfaceLevel.colorOf(cs),
                            shadows: glass
                                ? const []
                                : [
                                    BoxShadow(
                                      color: cs.shadow.withValues(alpha: 0.10),
                                      blurRadius: 16,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                            child: Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Positioned(
                                  left: pillLeft,
                                  top: top,
                                  width: pillWidth,
                                  height: button,
                                  child: GooPane(
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(
                                        button / 2,
                                      ),
                                      child: OverflowBox(
                                        alignment:
                                            AlignmentDirectional.centerStart,
                                        minWidth: maxPill,
                                        maxWidth: maxPill,
                                        child: SizedBox(
                                          width: maxPill,
                                          height: button,
                                          child: _searchField(
                                            context,
                                            contentFade,
                                            button,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                if (closeSize > 1)
                                  Positioned(
                                    left: closeLeft,
                                    top: closeTop,
                                    width: closeSize,
                                    height: closeSize,
                                    child: ElasticPress(
                                      enabled: widget.active && t > 0.985,
                                      child: GooPane(
                                        child: _closeButton(context, button),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _searchField(BuildContext context, double opacity, double height) {
    final sigma = (1 - opacity) * 9;
    return IgnorePointer(
      ignoring: !widget.active || opacity < 0.999,
      child: Opacity(
        opacity: opacity,
        child: ImageFiltered(
          enabled: sigma > 0.05,
          imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: Transform.scale(
            scale: 0.94 + 0.06 * opacity,
            alignment: AlignmentDirectional.centerStart,
            child: SearchField(
              controller: widget.controller,
              focusNode: widget.focusNode,
              autofocus: true,
              height: height,
              hintText: '搜索路线名称或备注',
              onChanged: widget.onChanged,
              // 按下键盘搜索键时收起软键盘，保留已输入的过滤结果。
              onSubmitted: () => widget.focusNode.unfocus(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _closeButton(BuildContext context, double fullSize) {
    final cs = context.colorScheme;
    final visual = FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(
        width: fullSize,
        height: fullSize,
        child: Center(
          child: GlyphIcon(
            Glyphs.close,
            size: 19,
            fill: 1,
            color: cs.onSurface,
          ),
        ),
      ),
    );
    return Tooltip(
      message: '关闭搜索',
      child: PressRegion(
        shape: AppShape.full,
        onTap: widget.active ? widget.onCloseSearch : null,
        child: visual,
      ),
    );
  }
}
