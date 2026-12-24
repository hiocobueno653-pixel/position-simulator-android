import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 应用内液态玻璃悬浮控制球（基于 `prism_ui` `LiquidGlass` + `ElasticPress`）。
/// 前台显示于 `AppShell` 顶层，退到后台由原生 `OverlayControlService` 无缝接管；点按均不跳转页面。
class InAppFloatingControls extends StatefulWidget {
  final AppState state;
  const InAppFloatingControls({super.key, required this.state});

  @override
  State<InAppFloatingControls> createState() => _InAppFloatingControlsState();
}

class _InAppFloatingControlsState extends State<InAppFloatingControls> {
  static const _bubble = 56.0;
  static const _expandedWidth = 204.0;
  double? _left;
  double _top = 180;
  bool _expanded = false;
  bool _tucked = false;
  bool _nearLeft = false;
  Timer? _hideTimer;

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final glass = LiquidGlassScope.of(context);
    final bottomReserve = BottomInsetScope.of(context) + 18;
    final minTop = MediaQuery.paddingOf(context).top + 12;
    return LayoutBuilder(
      builder: (context, constraints) {
        final isOpen = _expanded && !_tucked;
        final width = isOpen ? _expandedWidth : _bubble;
        final maxLeft = (constraints.maxWidth - width).clamp(
          0.0,
          double.infinity,
        );
        final initialLeft = _left ?? (constraints.maxWidth - _bubble - 14);
        final left = _tucked
            ? (_nearLeft ? -_bubble / 2 : constraints.maxWidth - _bubble / 2)
            : initialLeft.clamp(0.0, maxLeft);
        final maxTop = (constraints.maxHeight - _bubble - bottomReserve).clamp(
          minTop,
          double.infinity,
        );
        final top = _top.clamp(minTop, maxTop);

        final s = widget.state;
        final e = s.engine;
        final primaryGlyph = s.waitingRouteStart
            ? AppGlyphs.play
            : e.running
            ? (e.userPaused ? AppGlyphs.play : AppGlyphs.pause)
            : AppGlyphs.crosshair;
        final primaryTip = s.waitingRouteStart
            ? '开始路线'
            : e.running
            ? (e.userPaused ? '继续模拟' : '暂停模拟')
            : (s.hasMovableRoute ? '模拟起点' : '开始模拟');

        final row = Row(
          children: [
            _pinHandle(constraints, cs),
            if (isOpen) ...[
              _iconAction(
                glyph: primaryGlyph,
                tooltip: primaryTip,
                color: s.waitingRouteStart ? cs.successFill : cs.primary,
                onTap: _primaryAction,
              ),
              if (e.running)
                _iconAction(
                  glyph: AppGlyphs.stop,
                  tooltip: '停止模拟',
                  color: cs.destructive,
                  onTap: () {
                    triggerPrismHaptic(s, selection: false);
                    s.stopSimulation();
                    _scheduleHide();
                  },
                ),
              _iconAction(
                glyph: Glyphs.close,
                tooltip: '关闭悬浮窗',
                color: cs.onSurfaceVariant,
                onTap: () {
                  triggerPrismHaptic(s);
                  s.callNative('toggleOverlay');
                },
              ),
            ],
          ],
        );

        final innerRow = ClipRect(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            child: SizedBox(
              width: (isOpen ? _expandedWidth : _bubble) - 12,
              child: row,
            ),
          ),
        );
        final panel = glass
            ? LiquidGlass(
                style: LiquidGlassStyle.regular(cs),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: innerRow,
                ),
              )
            : DecoratedBox(
                decoration: ShapeDecoration(
                  color: SurfaceLevel.floatingOf(cs).colorOf(cs),
                  shape: AppShape.full,
                  shadows: [
                    BoxShadow(
                      color: cs.shadow.withValues(alpha: 0.14),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6),
                  child: innerRow,
                ),
              );

        return Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 240),
              curve: Easing.emphasizedDecelerate,
              left: left,
              top: top,
              width: width,
              height: _bubble,
              child: GestureDetector(
                onPanStart: (_) => _hideTimer?.cancel(),
                onPanUpdate: (details) => setState(() {
                  _tucked = false;
                  final currentLeft =
                      _left ?? (constraints.maxWidth - _bubble - 14);
                  _left = (currentLeft + details.delta.dx).clamp(
                    0.0,
                    (constraints.maxWidth - _bubble).clamp(
                      0.0,
                      double.infinity,
                    ),
                  );
                  _top = (_top + details.delta.dy).clamp(minTop, maxTop);
                }),
                onPanEnd: (_) => _snapAndHide(constraints),
                child: panel,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _pinHandle(BoxConstraints constraints, ColorScheme cs) {
    final running = widget.state.engine.running;
    return ElasticPress(
      child: PressRegion(
        onTap: () {
          triggerPrismHaptic(widget.state);
          _hideTimer?.cancel();
          setState(() {
            _tucked = false;
            _expanded = !_expanded;
            final width = _expanded ? _expandedWidth : _bubble;
            _left = _nearLeft ? 8 : constraints.maxWidth - width - 8;
          });
          if (_expanded) _scheduleHide();
        },
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: running ? cs.successFill : cs.primary,
            shape: AppShape.full,
          ),
          child: SizedBox.square(
            dimension: 44,
            child: Center(
              child: GlyphIcon(
                AppGlyphs.homePin,
                size: 22,
                fill: 1,
                color: running ? cs.onSuccessFill : cs.onPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _iconAction({
    required Glyph glyph,
    required String tooltip,
    required Color color,
    required VoidCallback onTap,
  }) => Expanded(
    child: Tooltip(
      message: tooltip,
      child: ElasticPress(
        child: PressRegion(
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Center(
              child: GlyphIcon(glyph, size: 20, fill: 1, color: color),
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> _primaryAction() async {
    triggerPrismHaptic(widget.state, selection: false);
    final ok = await widget.state.handleOverlayPrimaryAction();
    if (!ok && mounted) {
      final text = widget.state.message;
      if (text != null && text.isNotEmpty) {
        showPrismBanner(context, text, level: BannerLevel.warning);
      }
    }
    _scheduleHide();
  }

  void _snapAndHide(BoxConstraints constraints) {
    final currentLeft = _left ?? (constraints.maxWidth - _bubble - 14);
    _nearLeft = currentLeft + _bubble / 2 < constraints.maxWidth / 2;
    setState(() {
      _tucked = false;
      _left = _nearLeft
          ? 8
          : constraints.maxWidth - (_expanded ? _expandedWidth : _bubble) - 8;
    });
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 2200), () {
      if (!mounted) return;
      setState(() {
        _expanded = false;
        _tucked = true;
        _left = _nearLeft ? -_bubble / 2 : null;
      });
    });
  }
}
