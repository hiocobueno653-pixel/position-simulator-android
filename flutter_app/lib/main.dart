import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import 'src/state/app_state.dart';
import 'src/ui/app_shell.dart';
import 'src/ui/prism_kit.dart';
import 'src/ui/prism_l10n.dart';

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
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final seed = Color(state.seedColorValue);
        final style = colorStyleOfIndex(state.colorStyleIndex);
        return PrismApp(
          title: '位置模拟',
          debugShowCheckedModeBanner: false,
          theme: buildPrismTheme(
            seedColor: seed,
            brightness: Brightness.light,
            style: style,
          ),
          darkTheme: buildPrismTheme(
            seedColor: seed,
            brightness: Brightness.dark,
            style: style,
          ),
          themeMode: themeModeOfIndex(state.themeModeIndex),
          liquidGlass: state.reduceTransparency
              ? null
              : LiquidGlassQuality.standard,
          bannerTopInset: bannerBarClearance,
          localizationsDelegates: const [AppUiLocalizations.delegate],
          supportedLocales: const [Locale('zh', 'CN'), Locale('en', 'US')],
          builder: (context, child) {
            final size = MediaQuery.sizeOf(context);
            return ViewScope(
              size: size,
              isMobile: size.width < 600,
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: AppShell(state: state),
        );
      },
    );
  }
}
