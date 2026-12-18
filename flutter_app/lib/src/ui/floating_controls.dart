import 'dart:async';

import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'theme.dart';

class InAppFloatingControls extends StatefulWidget {
  final AppState state;
  const InAppFloatingControls({super.key, required this.state});

  @override
  State<InAppFloatingControls> createState() => _InAppFloatingControlsState();
}

class _InAppFloatingControlsState extends State<InAppFloatingControls> {
  static const _bubble = 54.0;
  static const _expandedWidth = 194.0;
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
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final maxLeft =
          (constraints.maxWidth -
                  (_expanded && !_tucked ? _expandedWidth : _bubble))
              .clamp(0.0, double.infinity);
      final initialLeft = _left ?? (constraints.maxWidth - _bubble - 16);
      final left = _tucked
          ? (_nearLeft ? -_bubble / 2 : constraints.maxWidth - _bubble / 2)
          : initialLeft.clamp(0.0, maxLeft);
      final top = _top.clamp(
        16.0,
        (constraints.maxHeight - _bubble).clamp(16.0, double.infinity),
      );

      return Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedPositioned(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            left: left,
            top: top,
            width: _expanded && !_tucked ? _expandedWidth : _bubble,
            height: _bubble,
            child: GestureDetector(
              onPanStart: (_) => _hideTimer?.cancel(),
              onPanUpdate: (details) => setState(() {
                _tucked = false;
                final currentLeft =
                    _left ?? (constraints.maxWidth - _bubble - 16);
                _left = (currentLeft + details.delta.dx).clamp(
                  0.0,
                  constraints.maxWidth - _bubble,
                );
                _top = (_top + details.delta.dy).clamp(
                  16.0,
                  constraints.maxHeight - _bubble,
                );
              }),
              onPanEnd: (_) => _snapAndHide(constraints),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .94),
                  borderRadius: BorderRadius.circular(30),
                  border: Border.all(color: Colors.white),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x30243F63),
                      blurRadius: 20,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    _pinButton(constraints),
                    if (_expanded && !_tucked) ...[
                      _actionButton(
                        widget.state.engine.running &&
                                !widget.state.engine.fixedMode
                            ? (widget.state.engine.userPaused
                                  ? Icons.play_arrow_rounded
                                  : Icons.pause_rounded)
                            : widget.state.engine.running
                            ? Icons.route_rounded
                            : Icons.location_searching_rounded,
                        widget.state.engine.running &&
                                !widget.state.engine.fixedMode
                            ? (widget.state.engine.userPaused ? '继续' : '暂停')
                            : widget.state.engine.running
                            ? '开始路线'
                            : '模拟起点',
                        _primaryAction,
                        primary: true,
                      ),
                      if (widget.state.engine.running)
                        _actionButton(
                          Icons.stop_rounded,
                          '停止模拟',
                          widget.state.stopSimulation,
                          danger: true,
                        ),
                      _actionButton(
                        Icons.close_rounded,
                        '关闭悬浮窗',
                        () => widget.state.callNative('toggleOverlay'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  Widget _pinButton(BoxConstraints constraints) => Material(
    color: Palette.primary,
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: () {
        _hideTimer?.cancel();
        setState(() {
          _tucked = false;
          _expanded = !_expanded;
          final width = _expanded ? _expandedWidth : _bubble;
          _left = _nearLeft ? 0 : constraints.maxWidth - width;
        });
        if (_expanded) _scheduleHide();
      },
      child: const SizedBox(
        width: 46,
        height: 46,
        child: Icon(Icons.place_rounded, color: Colors.white, size: 25),
      ),
    ),
  );

  Widget _actionButton(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    bool primary = false,
    bool danger = false,
  }) => Expanded(
    child: Tooltip(
      message: tooltip,
      child: IconButton(
        visualDensity: VisualDensity.compact,
        onPressed: onTap,
        icon: Icon(
          icon,
          size: 21,
          color: danger
              ? Palette.error
              : primary
              ? Palette.primary
              : Palette.ink,
        ),
      ),
    ),
  );

  Future<void> _primaryAction() async {
    final state = widget.state;
    final engine = state.engine;
    if (engine.running && !engine.fixedMode) {
      state.pauseOrResume();
    } else if (engine.running) {
      await state.startRouteAfterPointSimulation();
    } else {
      await state.startPointSimulation();
    }
  }

  void _snapAndHide(BoxConstraints constraints) {
    final currentLeft = _left ?? (constraints.maxWidth - _bubble - 16);
    _nearLeft = currentLeft + _bubble / 2 < constraints.maxWidth / 2;
    setState(() {
      _tucked = false;
      _left = _nearLeft
          ? 0
          : constraints.maxWidth - (_expanded ? _expandedWidth : _bubble);
    });
    _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(milliseconds: 1800), () {
      if (!mounted) return;
      setState(() {
        _expanded = false;
        _tucked = true;
        _left = _nearLeft ? -_bubble / 2 : null;
      });
    });
  }
}
