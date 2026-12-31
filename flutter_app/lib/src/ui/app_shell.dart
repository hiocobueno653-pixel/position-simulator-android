import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'console_page.dart';
import 'nfc_page.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'routes_page.dart';
import 'settings_page.dart';

/// 响应式应用主壳：
/// - 手机端默认采用 `prism_ui` 真液态玻璃悬浮底栏 `NavigationDock`，可在外观设置中切换为固定 `NavigationBar`
/// - 宽屏／平板端自动切换为可折叠侧边栏 `NavigationSidebar`
/// - 一级页切换支持「淡入 / 滑动」两种选项卡动画
class AppShell extends StatefulWidget {
  final AppState state;
  const AppShell({super.key, required this.state});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int _index = 0;
  int _direction = 1;
  bool _sidebarExpanded = true;
  bool? _lastFixedNav;
  int? _lastTabTransition;
  late final AnimationController _tabMotion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
    value: 1,
  );

  static const _labels = ['开始', 'NFC', '路线', '设置'];
  static const _glyphs = [
    AppGlyphs.homePin,
    AppGlyphs.nfc,
    AppGlyphs.routePath,
    AppGlyphs.settingsSliders,
  ];

  static const _destinations = [
    NavigationDockDestination(glyph: AppGlyphs.homePin, label: '开始'),
    NavigationDockDestination(glyph: AppGlyphs.nfc, label: 'NFC'),
    NavigationDockDestination(glyph: AppGlyphs.routePath, label: '路线'),
    NavigationDockDestination(glyph: AppGlyphs.settingsSliders, label: '设置'),
  ];

  static const _sidebarDestinations = [
    SidebarDestination(glyph: AppGlyphs.homePin, label: '开始'),
    SidebarDestination(glyph: AppGlyphs.nfc, label: 'NFC'),
    SidebarDestination(glyph: AppGlyphs.routePath, label: '路线'),
    SidebarDestination(glyph: AppGlyphs.settingsSliders, label: '设置'),
  ];

  void _selectTab(int next) {
    if (next == _index) return;
    triggerPrismHaptic(widget.state.hapticFeedback);
    setState(() {
      _direction = next > _index ? 1 : -1;
      _index = next;
    });
    // 切页动画（淡入 / 滑动）；系统关闭动画时不播放。
    if (!context.disableAnimations) _tabMotion.forward(from: 0);
  }

  void _onState() {
    final s = widget.state;
    if (s.fixedNavBar != _lastFixedNav ||
        s.tabTransitionIndex != _lastTabTransition) {
      _lastFixedNav = s.fixedNavBar;
      _lastTabTransition = s.tabTransitionIndex;
      if (mounted) setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lastFixedNav = widget.state.fixedNavBar;
    _lastTabTransition = widget.state.tabTransitionIndex;
    widget.state.addListener(_onState);
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    WidgetsBinding.instance.removeObserver(this);
    _tabMotion.dispose();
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
    final sliding = s.tabTransitionIndex == 1;
    final opacity = _tabMotion.drive(
      Tween(
        begin: sliding ? 0.55 : 0.25,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeOut)),
    );
    final offset = _tabMotion.drive(
      Tween(
        begin: sliding ? Offset(0.09 * _direction, 0) : Offset.zero,
        end: Offset.zero,
      ).chain(CurveTween(curve: Curves.easeOutCubic)),
    );
    final pages = FadeTransition(
      opacity: opacity,
      child: SlideTransition(
        position: offset,
        child: IndexedStack(
          index: _index,
          children: [
            // 非当前标签页停止动画 ticker：运行脉冲/读卡指示等不会在后台标签继续 60fps 调度。
            TickerMode(
              enabled: _index == 0,
              child: PageActivityScope(
                isActive: _index == 0,
                child: ConsolePage(state: s, onSelectTab: _selectTab),
              ),
            ),
            TickerMode(
              enabled: _index == 1,
              child: PageActivityScope(
                isActive: _index == 1,
                child: NfcPage(state: s),
              ),
            ),
            TickerMode(
              enabled: _index == 2,
              child: PageActivityScope(
                isActive: _index == 2,
                child: RoutesPage(state: s),
              ),
            ),
            TickerMode(
              enabled: _index == 3,
              child: PageActivityScope(
                isActive: _index == 3,
                child: SettingsPage(state: s),
              ),
            ),
          ],
        ),
      ),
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
                child: Stack(fit: StackFit.expand, children: [pages]),
              ),
            ),
          ],
        ),
      );
    }

    if (s.fixedNavBar) {
      // 固定底栏：不悬浮，使用 prism_ui NavigationBar 贴在屏幕底部。
      final bar = NavigationBar(
        destinations: [
          for (var i = 0; i < _labels.length; i++)
            NavigationDestination(
              icon: GlyphIcon(_glyphs[i], size: 22, fill: 1),
              label: _labels[i],
            ),
        ],
        selectedIndex: _index,
        onDestinationSelected: _selectTab,
      );
      return Surface(
        color: SurfaceLevel.page.colorOf(cs),
        child: BottomInsetScope(
          // NavigationBar 内含 SafeArea（80dp + 系统底部手势/导航栏 inset），底栏占位需包含后者。
          inset: 80.0 + MediaQuery.paddingOf(context).bottom,
          child: Stack(
            fit: StackFit.expand,
            children: [
              pages,
              Align(alignment: Alignment.bottomCenter, child: bar),
            ],
          ),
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
