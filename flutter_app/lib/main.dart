import 'package:flutter/material.dart';

import 'src/state/app_state.dart';
import 'src/ui/app_shell.dart';
import 'src/ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
      home: AppShell(state: state),
    );
  }
}
