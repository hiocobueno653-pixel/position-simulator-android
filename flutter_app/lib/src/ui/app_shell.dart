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

class _AppShellState extends State<AppShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) widget.state.refreshStatus();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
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
          extendBody: true,
          body: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                IndexedStack(index: index, children: pages),
                if (s.overlayVisible) InAppFloatingControls(state: s),
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
              child: LiquidTabBar(
                index: index,
                onChanged: (i) {
                  if (i == index) return;
                  setState(() => index = i);
                },
                items: const [
                  LiquidTabItem(
                    icon: Icons.house_outlined,
                    activeIcon: Icons.house_rounded,
                    label: '首页',
                  ),
                  LiquidTabItem(
                    icon: Icons.alt_route_outlined,
                    activeIcon: Icons.alt_route_rounded,
                    label: '路线',
                  ),
                  LiquidTabItem(
                    icon: Icons.schedule_outlined,
                    activeIcon: Icons.schedule_rounded,
                    label: '记录',
                  ),
                  LiquidTabItem(
                    icon: Icons.settings_outlined,
                    activeIcon: Icons.settings_rounded,
                    label: '设置',
                  ),
                ],
              ),
            ),
          ),
        ),
        );
      },
    );
  }
}
