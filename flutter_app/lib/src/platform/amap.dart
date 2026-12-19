import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';
import '../ui/prism_glyphs.dart';
import '../ui/prism_kit.dart';
import 'native_bridge.dart';

class AmapSettings extends ChangeNotifier {
  Map<String, dynamic> config = {};
  bool satellite = false;
  int revision = 0;
  bool _disposed = false;
  bool get consent => config['consent'] == true;
  bool get hasKey => config['hasKey'] == true;
  String get keyHint => '${config['keyHint'] ?? ''}';
  bool get ready => consent && hasKey;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    try {
      final result = await NativeBridge.call('amapConfig');
      if (_disposed) return;
      if (result is Map) config = Map<String, dynamic>.from(result);
      satellite =
          (await SharedPreferences.getInstance()).getBool('amap.satellite') ??
          false;
      _notify();
    } catch (_) {
      /* Native maps are only available on Android. */
    }
  }

  Future<void> setConsent(bool agreed) async {
    final result = await NativeBridge.call('amapSetConsent', agreed);
    if (_disposed) return;
    if (result is Map) config = Map<String, dynamic>.from(result);
    revision++;
    _notify();
  }

  Future<void> setKey(String key) async {
    final result = await NativeBridge.call('amapSetKey', key);
    if (_disposed) return;
    if (result is Map) config = Map<String, dynamic>.from(result);
    revision++;
    _notify();
  }

  void setSatellite(bool value) {
    if (satellite == value) return;
    satellite = value;
    SharedPreferences.getInstance().then(
      (p) => p.setBool('amap.satellite', value),
    );
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class AmapController {
  MethodChannel? _channel;
  Future<void> fit() async => _channel?.invokeMethod('fit');
  Future<void> center(Coord point) async =>
      _channel?.invokeMethod('center', _coord(point));
  Future<void> zoom(double delta) async =>
      _channel?.invokeMethod('zoom', delta);
}

Map<String, double> _coord(Coord point) => {'lat': point.lat, 'lng': point.lng};

class AmapView extends StatefulWidget {
  final AmapSettings settings;
  final AmapController? controller;
  final List<Coord> points;
  final Coord? position, center;
  final bool editable, closed;
  final double controlsTopInset;
  final bool rounded;
  final ValueChanged<Coord>? onTap, onLongPress, onCamera;
  final void Function(int, Coord)? onMove;
  final ValueChanged<int>? onPoint;
  final void Function(String, Coord)? onPoi;
  const AmapView({
    super.key,
    required this.settings,
    this.controller,
    this.points = const [],
    this.position,
    this.center,
    this.editable = false,
    this.closed = true,
    this.controlsTopInset = 10.0,
    this.rounded = true,
    this.onTap,
    this.onLongPress,
    this.onCamera,
    this.onMove,
    this.onPoint,
    this.onPoi,
  });
  @override
  State<AmapView> createState() => _AmapViewState();
}

class _AmapViewState extends State<AmapView> {
  MethodChannel? _channel;
  String? _error;
  late bool _lastSatellite = widget.settings.satellite;

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_onSettingsChanged);
  }

  void _onSettingsChanged() {
    if (_lastSatellite != widget.settings.satellite) {
      _lastSatellite = widget.settings.satellite;
      if (widget.settings.ready) _update();
    }
  }

  Map<String, Object?> _data() => {
    'points': widget.points.map(_coord).toList(),
    'position': widget.position == null ? null : _coord(widget.position!),
    'editable': widget.editable,
    'closed': widget.closed,
    'satellite': widget.settings.satellite,
    'center': widget.center == null ? null : _coord(widget.center!),
    'fit': widget.center == null,
  };

  @override
  void didUpdateWidget(covariant AmapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) {
      oldWidget.settings.removeListener(_onSettingsChanged);
      widget.settings.addListener(_onSettingsChanged);
      _lastSatellite = widget.settings.satellite;
      if (widget.settings.ready) _update();
    }
    if (oldWidget.controller != widget.controller) {
      if (oldWidget.controller?._channel == _channel) {
        oldWidget.controller?._channel = null;
      }
      widget.controller?._channel = _channel;
    }
    if (!listEquals(oldWidget.points, widget.points) ||
        oldWidget.position != widget.position ||
        oldWidget.closed != widget.closed ||
        oldWidget.editable != widget.editable) {
      _update();
    }
    if (oldWidget.center != widget.center && widget.center != null) {
      _channel?.invokeMethod('center', _coord(widget.center!));
    }
    if (widget.center == null &&
        !widget.editable &&
        (oldWidget.center != null ||
            !listEquals(oldWidget.points, widget.points)) &&
        widget.points.isNotEmpty) {
      _channel?.invokeMethod('fit');
    }
  }

  Future<void> _update() async {
    try {
      await _channel?.invokeMethod('update', _data());
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on MissingPluginException {
      // Ignore in widget tests without an Android PlatformView host.
    }
  }

  void _created(int id) {
    _channel?.setMethodCallHandler(null);
    final channel = MethodChannel('position_simulator/amap/$id');
    _channel = channel;
    widget.controller?._channel = channel;
    channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'loaded') {
        setState(() => _error = null);
        return;
      }
      final data = call.arguments is Map ? call.arguments as Map : const {};
      if (call.method == 'point') {
        widget.onPoint?.call((data['index'] as num).toInt());
        return;
      }
      if (data['lat'] is! num || data['lng'] is! num) return;
      final p = Coord(
        (data['lat'] as num).toDouble(),
        (data['lng'] as num).toDouble(),
      );
      switch (call.method) {
        case 'tap':
          widget.onTap?.call(p);
        case 'longPress':
          widget.onLongPress?.call(p);
        case 'camera':
          widget.onCamera?.call(p);
        case 'move':
          widget.onMove?.call((data['index'] as num).toInt(), p);
        case 'poi':
          widget.onPoi?.call('${data['name'] ?? '地图地点'}', p);
      }
    });
    _update();
  }

  @override
  void dispose() {
    widget.settings.removeListener(_onSettingsChanged);
    _channel?.setMethodCallHandler(null);
    if (widget.controller?._channel == _channel) {
      widget.controller?._channel = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final settings = widget.settings;
        if (!settings.ready) {
          return Surface(
            color: SurfaceLevel.card.colorOf(cs),
            shape: widget.rounded ? AppShape.xl : AppShape.none,
            child: SurfaceScope(
              level: SurfaceLevel.card,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const GlyphBadge(
                        glyph: AppGlyphs.map,
                        tone: GlyphTone.connection,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        settings.consent ? '请填写高德地图 Key' : '启用高德真实地图',
                        style: AppTextStyle.headline
                            .of(context)
                            .copyWith(color: cs.onSurface),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        settings.consent
                            ? '本应用不内置 Key，请填写你自己的高德 Android SDK Key'
                            : '标准地图、卫星影像与地点搜索',
                        textAlign: TextAlign.center,
                        style: AppTextStyle.footnote
                            .of(context)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                      const SizedBox(height: 14),
                      ElasticPress(
                        child: TonalButton(
                          label: settings.consent ? '填写高德 Key' : '阅读说明并启用',
                          glyph: AppGlyphs.map,
                          onPressed: () => settings.consent
                              ? showAmapSettings(context, settings)
                              : requestMapConsent(context, settings),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }

        Widget mapToggle = SizedBox(
          width: 124,
          child: PrismGlassPill(
            padding: const EdgeInsets.all(2),
            child: SegmentedControl<bool>(
              segments: const [(false, '标准'), (true, '卫星')],
              value: settings.satellite,
              onChanged: settings.setSatellite,
            ),
          ),
        );

        Widget settingsBtn = PrismGlassPill(
          padding: EdgeInsets.zero,
          onTap: () => showAmapSettings(context, settings),
          child: SizedBox.square(
            dimension: 38,
            child: Center(
              child: GlyphIcon(AppGlyphs.gear, size: 18, color: cs.onSurface),
            ),
          ),
        );

        final mapStack = Stack(
          children: [
            Positioned.fill(
              child: AndroidView(
                key: ValueKey(settings.revision),
                viewType: 'position_simulator/amap',
                creationParams: _data(),
                creationParamsCodec: const StandardMessageCodec(),
                onPlatformViewCreated: _created,
                gestureRecognizers: {
                  Factory<OneSequenceGestureRecognizer>(
                    () => EagerGestureRecognizer(),
                  ),
                },
              ),
            ),
            Positioned(
              top: widget.controlsTopInset,
              left: 12,
              right: 12,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [settingsBtn, mapToggle],
              ),
            ),
            if (_error != null)
              Positioned(
                bottom: 36,
                left: 10,
                right: 10,
                child: Surface(
                  color: cs.errorContainer,
                  shape: AppShape.md,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    child: Text(
                      _error!,
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onErrorContainer),
                    ),
                  ),
                ),
              ),
          ],
        );
        return Semantics(
          container: true,
          label: '高德真实地图',
          child: widget.rounded
              ? ClipRSuperellipse(borderRadius: AppRadius.xl, child: mapStack)
              : mapStack,
        );
      },
    );
  }
}

Future<void> requestMapConsent(
  BuildContext context,
  AmapSettings settings,
) async {
  final agreed = await showFormSheet<bool>(
    context: context,
    builder: (ctx) {
      final cs = ctx.colorScheme;
      return PrismScaffold(
        bar: buildPrismSheetBar(
          title: '使用高德地图',
          actions: [prismCloseButton(ctx)],
        ),
        body: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            ctx.listInsets.margin,
            ctx.listInsets.margin,
            ctx.listInsets.margin,
            MediaQuery.paddingOf(ctx).bottom + 24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              Card(
                inert: true,
                radius: AppCorner.xl,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 10,
                  children: [
                    Row(
                      children: [
                        const GlyphBadge(
                          glyph: AppGlyphs.map,
                          tone: GlyphTone.connection,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            '地图服务与隐私说明',
                            style: AppTextStyle.headline.of(ctx),
                          ),
                        ),
                      ],
                    ),
                    Text(
                      '标准／卫星地图、地点搜索与离线地图由高德地图 SDK 提供。启用后会向高德传输地图浏览区域、搜索词、IP 地址及 SDK 所需的设备／系统信息。',
                      style: AppTextStyle.subheadline
                          .of(ctx)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    Text(
                      '本应用不内置高德 Key，同意后需在本机填写自己申请且绑定包名与 SHA1 的 32 位 Android SDK Key。路线和运行记录仅保存在本机。',
                      style: AppTextStyle.footnote
                          .of(ctx)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              ElasticPress(
                child: TonalButton(
                  label: '查看高德隐私政策',
                  glyph: AppGlyphs.info,
                  onPressed: () => NativeBridge.call(
                    'openUrl',
                    'https://lbs.amap.com/pages/privacy/',
                  ),
                ),
              ),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: PrismActionButton(
                      label: '暂不使用',
                      height: 48,
                      backgroundColor: cs.surfaceContainerHigh,
                      foregroundColor: cs.onSurface,
                      onPressed: () => Navigator.of(ctx).pop(false),
                    ),
                  ),
                  Expanded(
                    flex: 2,
                    child: PrismActionButton(
                      label: '同意并继续',
                      height: 48,
                      glyph: AppGlyphs.map,
                      onPressed: () => Navigator.of(ctx).pop(true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
  if (agreed == true) await settings.setConsent(true);
}

Future<void> showAmapSettings(
  BuildContext context,
  AmapSettings settings,
) async {
  await settings.refresh();
  if (!context.mounted) return;
  final key = TextEditingController();
  String? error;
  var obscure = true;
  final pkg = '${settings.config['package'] ?? ''}';
  final sha1 = '${settings.config['sha1'] ?? ''}';
  await showFloatingDialog<void>(
    context: context,
    child: StatefulBuilder(
      builder: (ctx, setS) {
        final cs = ctx.colorScheme;
        return AlertDialog(
          title: '高德地图设置',
          hasFields: true,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('关闭'),
            ),
            TextButton(
              onPressed: () async {
                final trimmed = key.text.trim();
                if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(trimmed)) {
                  setS(() => error = '请输入有效的 32 位高德 Android SDK Key');
                  return;
                }
                await settings.setKey(trimmed);
                if (ctx.mounted) Navigator.of(ctx).pop();
              },
              child: const Text('保存 Key'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Surface(
                color: ctx.raisedSurfaceLevel.colorOf(cs),
                shape: AppShape.md,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        settings.hasKey
                            ? '本机 Key：已配置${settings.keyHint.isEmpty ? '' : '（${settings.keyHint}）'}'
                            : '本机 Key：未配置（需自行填写）',
                        style: AppTextStyle.footnote
                            .of(ctx, emphasized: true)
                            .copyWith(
                              color: settings.hasKey ? cs.success : cs.warning,
                            ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '包名：$pkg\nSHA1：$sha1',
                        style: AppTextStyle.caption1
                            .of(ctx)
                            .copyWith(color: cs.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: key,
                obscureText: obscure,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  hintText: '高德 Android SDK Key（32 位）',
                  errorText: error,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 2,
                children: [
                  TextButton(
                    onPressed: () => setS(() => obscure = !obscure),
                    child: Text(obscure ? '显示 Key' : '隐藏 Key'),
                  ),
                  TextButton(
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: '包名：$pkg\nSHA1：$sha1'),
                      );
                      showPrismBanner(
                        ctx,
                        '已复制包名与 SHA1',
                        level: BannerLevel.success,
                      );
                    },
                    child: const Text('复制包名/SHA1'),
                  ),
                  TextButton(
                    onPressed: () => NativeBridge.call(
                      'openUrl',
                      'https://lbs.amap.com/api/android-sdk/guide/create-project/get-key/',
                    ),
                    child: const Text('申请指南'),
                  ),
                  if (settings.hasKey)
                    TextButton(
                      onPressed: () async {
                        await settings.setKey('');
                        if (ctx.mounted) Navigator.of(ctx).pop();
                      },
                      style: ButtonStyle(
                        foregroundColor: WidgetStatePropertyAll(cs.destructive),
                      ),
                      child: const Text('清除 Key'),
                    ),
                  TextButton(
                    onPressed: () async {
                      await settings.setConsent(!settings.consent);
                      if (ctx.mounted) Navigator.of(ctx).pop();
                    },
                    child: Text(settings.consent ? '撤回隐私同意' : '同意隐私说明'),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '本应用不内置 Key，仅保存在本机。请在高德开放平台创建 Android 平台 Key 并绑定上方包名与 SHA1。',
                style: AppTextStyle.caption1
                    .of(ctx)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ),
        );
      },
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => key.dispose());
}
