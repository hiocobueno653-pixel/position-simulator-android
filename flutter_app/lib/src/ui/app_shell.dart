import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'floating_controls.dart';
import 'history_page.dart';
import 'home_page.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'routes_page.dart';
import 'settings_page.dart';

/// 应用主壳：承载 4 个主页面 + `prism_ui` 真液态玻璃 `NavigationDock` + 应用内悬浮球。
class AppShell extends StatefulWidget {
  final AppState state;
  const AppShell({super.key, required this.state});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = 0;

  static const _destinations = [
    NavigationDockDestination(glyph: AppGlyphs.homePin, label: '首页'),
    NavigationDockDestination(glyph: AppGlyphs.routePath, label: '路线'),
    NavigationDockDestination(glyph: AppGlyphs.historyClock, label: '记录'),
    NavigationDockDestination(glyph: AppGlyphs.settingsSliders, label: '设置'),
  ];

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
    if (state == AppLifecycleState.resumed) {
      widget.state.refreshStatus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final cs = context.colorScheme;
    final dockInset = NavigationDock.insetOf(context);
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        return Surface(
          color: SurfaceLevel.page.colorOf(cs),
          child: BottomInsetScope(
            inset: dockInset + 12,
            child: Stack(
              fit: StackFit.expand,
              children: [
                IndexedStack(
                  index: _index,
                  children: [
                    HomePage(state: s),
                    RoutesPage(state: s),
                    HistoryPage(state: s),
                    SettingsPage(state: s),
                  ],
                ),
                if (s.overlayVisible) InAppFloatingControls(state: s),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: NavigationDock(
                    destinations: _destinations,
                    selectedIndex: _index,
                    onSelected: (next) {
                      if (next == _index) return;
                      triggerPrismHaptic(s);
                      setState(() => _index = next);
                    },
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
