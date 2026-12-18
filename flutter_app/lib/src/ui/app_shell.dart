import 'package:flutter/material.dart';

import '../state/app_state.dart';
import 'history_page.dart';
import 'home_page.dart';
import 'routes_page.dart';
import 'settings_page.dart';
import 'floating_controls.dart';
import 'theme.dart';

class AppShell extends StatefulWidget {
  final AppState state;
  const AppShell({super.key, required this.state});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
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
        return Scaffold(
          extendBody: true,
          backgroundColor: Colors.transparent,
          body: SafeArea(
            bottom: false,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const Positioned.fill(child: AppBackdrop()),
                IndexedStack(index: index, children: pages),
                if (s.overlayVisible)
                  Positioned.fill(child: InAppFloatingControls(state: s)),
              ],
            ),
          ),
          bottomNavigationBar: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Container(
                height: 68,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.84),
                  borderRadius: BorderRadius.circular(30),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x1B18334F),
                      blurRadius: 24,
                      offset: Offset(0, 10),
                    ),
                  ],
                  border: Border.all(
                    color: Colors.white.withValues(alpha: .95),
                  ),
                ),
                child: Row(
                  children: [
                    _item(0, Icons.home_rounded, '首页'),
                    _item(1, Icons.route_rounded, '路线'),
                    _item(2, Icons.history_rounded, '记录'),
                    _item(3, Icons.tune_rounded, '设置'),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _item(int i, IconData icon, String label) {
    final active = index == i;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => setState(() => index = i),
        child: Semantics(
          button: true,
          selected: active,
          label: label,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
            decoration: BoxDecoration(
              color: active ? const Color(0xFFEAF3FF) : Colors.transparent,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AnimatedScale(
                  scale: active ? 1.06 : 1,
                  duration: const Duration(milliseconds: 240),
                  curve: Curves.easeOutBack,
                  child: Icon(
                    icon,
                    color: active ? Palette.primary : Palette.muted,
                    size: 23,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 11,
                    color: active ? Palette.primary : Palette.muted,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
