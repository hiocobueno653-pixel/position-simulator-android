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

class PositionSimulatorApp extends StatefulWidget {
  final AppState state;
  const PositionSimulatorApp({super.key, required this.state});

  @override
  State<PositionSimulatorApp> createState() => _PositionSimulatorAppState();
}

class _PositionSimulatorAppState extends State<PositionSimulatorApp> {
  AppState get state => widget.state;
  late String _themeSignature;
  String? _paletteSignature;
  ThemeData? _lightTheme;
  ThemeData? _darkTheme;

  String get _themeSignatureOfState =>
      '${state.seedColorValue}/${state.colorStyleIndex}/${state.themeModeIndex}/'
      '${state.reduceTransparency}/${state.pureBlackDark}/${state.ultraGlass}/'
      '${state.textScaleMode}/${state.textScaleValue.toStringAsFixed(2)}';

  /// 颜色相关字段签名：只有配色/纯黑模式变化才重新生成两套 HCT ThemeData；
  /// 文本缩放、玻璃档位等变化复用同一个 ThemeData 实例，避免整屏截图交叉淡入与重复着色计算。
  String get _paletteSignatureOfState =>
      '${state.seedColorValue}/${state.colorStyleIndex}/${state.pureBlackDark}';

  ThemeData _themeOf({required bool dark}) {
    final palette = _paletteSignatureOfState;
    if (palette != _paletteSignature ||
        _lightTheme == null ||
        _darkTheme == null) {
      _paletteSignature = palette;
      final seed = Color(state.seedColorValue);
      final style = colorStyleOfIndex(state.colorStyleIndex);
      _lightTheme = buildPrismTheme(
        seedColor: seed,
        brightness: Brightness.light,
        style: style,
      );
      _darkTheme = buildPrismTheme(
        seedColor: seed,
        brightness: Brightness.dark,
        style: style,
        pureBlack: state.pureBlackDark,
      );
    }
    return dark ? _darkTheme! : _lightTheme!;
  }

  @override
  void initState() {
    super.initState();
    _themeSignature = _themeSignatureOfState;
    state.addListener(_onState);
  }

  @override
  void didUpdateWidget(covariant PositionSimulatorApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_onState);
      widget.state.addListener(_onState);
      _themeSignature = _themeSignatureOfState;
    }
  }

  @override
  void dispose() {
    state.removeListener(_onState);
    super.dispose();
  }

  /// 主题相关的 4 个字段变化时才重建根组件；高频的模拟 tick 不再重建整棵树。
  void _onState() {
    final next = _themeSignatureOfState;
    if (next == _themeSignature) return;
    _themeSignature = next;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return PrismApp(
      title: 'WaySpace',
      debugShowCheckedModeBanner: false,
      theme: _themeOf(dark: false),
      darkTheme: _themeOf(dark: true),
      themeMode: themeModeOfIndex(state.themeModeIndex),
      textScale: state.textScaleMode == 1 ? state.textScaleValue : null,
      liquidGlass: state.reduceTransparency
          ? null
          : (state.ultraGlass
                ? LiquidGlassQuality.ultra
                : LiquidGlassQuality.standard),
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
  }
}
