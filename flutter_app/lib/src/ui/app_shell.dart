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

/// 响应式应用主壳：
/// - 手机端采用 `prism_ui` 真液态玻璃悬浮底栏 `NavigationDock`
/// - 宽屏／平板端自动切换为可折叠侧边栏 `NavigationSidebar`
class AppShell extends StatefulWidget {
  final AppState state;
  const AppShell({super.key, required this.state});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  int _index = 0;
  bool _sidebarExpanded = true;

  static const _destinations = [
    NavigationDockDestination(glyph: AppGlyphs.homePin, label: '首页'),
    NavigationDockDestination(glyph: AppGlyphs.routePath, label: '路线'),
    NavigationDockDestination(glyph: AppGlyphs.historyClock, label: '记录'),
    NavigationDockDestination(glyph: AppGlyphs.settingsSliders, label: '设置'),
  ];

  static const _sidebarDestinations = [
    SidebarDestination(glyph: AppGlyphs.homePin, label: '首页'),
    SidebarDestination(glyph: AppGlyphs.routePath, label: '路线'),
    SidebarDestination(glyph: AppGlyphs.historyClock, label: '记录'),
    SidebarDestination(glyph: AppGlyphs.settingsSliders, label: '设置'),
  ];

  void _selectTab(int next) {
    if (next == _index) return;
    triggerPrismHaptic(widget.state);
    setState(() => _index = next);
  }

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
    final isMobile = ViewScope.isMobileOf(context);
    final width = ViewScope.sizeOf(context).width;
    final pages = IndexedStack(
      index: _index,
      children: [
        PageActivityScope(
          isActive: _index == 0,
          child: HomePage(state: s),
        ),
        PageActivityScope(
          isActive: _index == 1,
          child: RoutesPage(state: s),
        ),
        PageActivityScope(
          isActive: _index == 2,
          child: HistoryPage(state: s),
        ),
        PageActivityScope(
          isActive: _index == 3,
          child: SettingsPage(state: s),
        ),
      ],
    );
    final overlay = AppStateListener(
      state: s,
      builder: (context) => s.overlayVisible
          ? InAppFloatingControls(state: s)
          : const SizedBox.shrink(),
    );

    if (!isMobile) {
      final canInlineExpand = width >= 840;
      return Surface(
        color: SurfaceLevel.page.colorOf(cs),
        child: Row(
          children: [
            NavigationSidebar(
              destinations: _sidebarDestinations,
              selectedIndex: _index,
              expanded: canInlineExpand && _sidebarExpanded,
              onSelected: _selectTab,
              onToggle: canInlineExpand
                  ? () => setState(() => _sidebarExpanded = !_sidebarExpanded)
                  : null,
            ),
            Expanded(
              child: BottomInsetScope(
                inset: 0,
                child: Stack(fit: StackFit.expand, children: [pages, overlay]),
              ),
            ),
          ],
        ),
      );
    }

    final dockInset = NavigationDock.insetOf(context);
    return Surface(
      color: SurfaceLevel.page.colorOf(cs),
      child: BottomInsetScope(
        inset: dockInset,
        child: Stack(
          fit: StackFit.expand,
          children: [
            pages,
            overlay,
            Align(
              alignment: Alignment.bottomCenter,
              child: NavigationDock(
                destinations: _destinations,
                selectedIndex: _index,
                onSelected: _selectTab,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
