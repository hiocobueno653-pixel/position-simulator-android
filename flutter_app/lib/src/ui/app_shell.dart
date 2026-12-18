import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'floating_controls.dart';
import 'history_page.dart';
import 'home_page.dart';
import 'routes_page.dart';
import 'settings_page.dart';
import 'theme.dart';

class AppShell extends StatefulWidget {
  final AppState state;
  const AppShell({super.key, required this.state});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int index = 0;
  final LayerBackdrop _backdrop = LayerBackdrop(preferPictureReplay: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _backdrop.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.state.refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final padding = MediaQuery.paddingOf(context);
    return AnimatedBuilder(
      animation: s,
      builder: (context, _) {
        final pages = [
          HomePage(state: s),
          RoutesPage(state: s),
          HistoryPage(state: s),
          SettingsPage(state: s),
        ];
        return IosGlassScope(
          reduceTransparency: s.reduceTransparency,
          hapticFeedback: s.hapticFeedback,
          child: Scaffold(
            backgroundColor: Palette.bg,
            body: Stack(
              clipBehavior: Clip.none,
              children: [
                // 被液态玻璃折射的页面内容：必须位于 BackdropLayer 内。
                Positioned.fill(
                  child: BackdropLayer(
                    backdrop: _backdrop,
                    child: MediaQuery.removePadding(
                      context: context,
                      removeBottom: true,
                      child: IndexedStack(index: index, children: pages),
                    ),
                  ),
                ),
                if (s.overlayVisible) InAppFloatingControls(state: s),
                // 真正的液态玻璃悬浮标签栏（着色器折射 + 可拖动选中胶囊）。
                Positioned(
                  left: 18,
                  right: 18,
                  bottom: 10 + padding.bottom,
                  child: LiquidTabBar(
                    backdrop: _backdrop,
                    index: index,
                    onChanged: (i) {
                      if (i == index) return;
                      setState(() => index = i);
                    },
                    items: const [
                      LiquidTabItem(
                        icon: CupertinoIcons.house,
                        activeIcon: CupertinoIcons.house_fill,
                        label: '首页',
                      ),
                      LiquidTabItem(
                        icon: CupertinoIcons.map,
                        activeIcon: CupertinoIcons.map_fill,
                        label: '路线',
                      ),
                      LiquidTabItem(
                        icon: CupertinoIcons.clock,
                        activeIcon: CupertinoIcons.clock_fill,
                        label: '记录',
                      ),
                      LiquidTabItem(
                        icon: CupertinoIcons.gear,
                        activeIcon: CupertinoIcons.gear_solid,
                        label: '设置',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
