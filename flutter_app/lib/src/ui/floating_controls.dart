import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'theme.dart';

/// 应用内悬浮控制气泡（与 Android 后台系统悬浮窗共用状态）。
/// 点按只在本机控制起点/路线/暂停/停止，不会跳转页面。
class InAppFloatingControls extends StatefulWidget {
  final AppState state;
  const InAppFloatingControls({super.key, required this.state});

  @override
  State<InAppFloatingControls> createState() => _InAppFloatingControlsState();
}

class _InAppFloatingControlsState extends State<InAppFloatingControls> {
  static const _bubble = 52.0;
  static const _expandedWidth = 196.0;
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
      final top = _top.clamp(
        16.0,
        (constraints.maxHeight - _bubble - 96).clamp(16.0, double.infinity),
      );
      final state = widget.state;
      final e = state.engine;
      final primaryIcon = state.waitingRouteStart
          ? CupertinoIcons.map
          : e.running
          ? (e.userPaused ? CupertinoIcons.play_fill : CupertinoIcons.pause_fill)
          : CupertinoIcons.location_fill;
      final primaryTip = state.waitingRouteStart
          ? '开始路线'
          : e.running
          ? (e.userPaused ? '继续模拟' : '暂停模拟')
          : '模拟起点';
      return Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedPositioned(
            duration: IosDurations.quick,
            curve: IosMotion.snappy,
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
                  (constraints.maxWidth - _bubble).clamp(0.0, double.infinity),
                );
                _top = (_top + details.delta.dy).clamp(
                  16.0,
                  (constraints.maxHeight - _bubble - 96).clamp(
                    16.0,
                    double.infinity,
                  ),
                );
              }),
              onPanEnd: (_) => _snapAndHide(constraints),
              child: LiquidGlassSurface(
                radius: 26,
                blur: 8,
                padding: const EdgeInsets.all(3),
                child: Row(
                  children: [
                    _pinButton(constraints),
                    if (isOpen) ...[
                      _actionButton(
                        primaryIcon,
                        primaryTip,
                        _primaryAction,
                        color: state.waitingRouteStart
                            ? Palette.ok
                            : Palette.primary,
                      ),
                      if (e.running)
                        _actionButton(
                          CupertinoIcons.stop_fill,
                          '停止模拟',
                          () {
                            iosHaptic(context);
                            state.stopSimulation();
                            _scheduleHide();
                          },
                          color: Palette.error,
                        ),
                      _actionButton(
                        CupertinoIcons.xmark,
                        '关闭悬浮窗',
                        () {
                          iosHaptic(context);
                          state.callNative('toggleOverlay');
                        },
                        color: Palette.muted,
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

  Widget _pinButton(BoxConstraints constraints) => CupertinoButton(
    padding: EdgeInsets.zero,
    minimumSize: const Size(44, 44),
    borderRadius: BorderRadius.circular(22),
    color: widget.state.engine.running ? Palette.ok : Palette.primary,
    onPressed: () {
      iosHaptic(context);
      _hideTimer?.cancel();
      setState(() {
        _tucked = false;
        _expanded = !_expanded;
        final width = _expanded ? _expandedWidth : _bubble;
        _left = _nearLeft ? 8 : constraints.maxWidth - width - 8;
      });
      if (_expanded) _scheduleHide();
    },
    child: Icon(
      CupertinoIcons.location_fill,
      color: Colors.white,
      size: 22,
    ),
  );

  Widget _actionButton(
    IconData icon,
    String tooltip,
    VoidCallback onTap, {
    required Color color,
  }) => Expanded(
    child: Tooltip(
      message: tooltip,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(34, 44),
        onPressed: onTap,
        child: Icon(icon, size: 19, color: color),
      ),
    ),
  );

  Future<void> _primaryAction() async {
    iosHaptic(context, selection: false);
    await widget.state.handleOverlayPrimaryAction();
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
