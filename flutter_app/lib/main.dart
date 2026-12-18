import 'package:fluid_glass/fluid_glass.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import 'src/state/app_state.dart';
import 'src/ui/app_shell.dart';
import 'src/ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // 预加载液态玻璃着色器（Impeller 不可用时 fluid_glass 会自动回退到模糊）。
  try {
    await FluidGlass.ensureInitialized();
  } catch (_) {
    // 初始化失败不影响其它功能，组件首次使用时仍会自行回退。
  }
  final state = AppState();
  await state.init();
  runApp(PositionSimulatorApp(state: state));
}

class PositionSimulatorApp extends StatelessWidget {
  final AppState state;
  const PositionSimulatorApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '位置模拟',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: (context, child) => CupertinoTheme(
        data: const CupertinoThemeData(
          primaryColor: Palette.primary,
          primaryContrastingColor: Colors.white,
          scaffoldBackgroundColor: Palette.bg,
          barBackgroundColor: Color(0xCCF9F9F9),
          brightness: Brightness.light,
          textTheme: CupertinoTextThemeData(
            primaryColor: Palette.primary,
            textStyle: TextStyle(color: Palette.ink, fontSize: 17),
            actionTextStyle: TextStyle(
              color: Palette.primary,
              fontSize: 17,
              fontWeight: FontWeight.w400,
            ),
          ),
        ),
        child: child ?? const SizedBox.shrink(),
      ),
      home: AppShell(state: state),
    );
  }
}
