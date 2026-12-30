import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';
import '../ui/amap_settings_page.dart';
import '../ui/prism_glyphs.dart';
import '../ui/prism_kit.dart';
import 'native_bridge.dart';

/// 高德 Key / 隐私授权写入失败时抛出，`message` 可直接展示给用户。
class AmapSettingsException implements Exception {
  final String message;
  const AmapSettingsException(this.message);

  @override
  String toString() => message;
}

class AmapSettings extends ChangeNotifier {
  Map<String, dynamic> config = {};
  bool satellite = false;
  int revision = 0;
  bool _disposed = false;

  /// 本机地图配置读取失败时保存提示文案；读取成功或重试成功后清空。
  String? loadError;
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
      if (result is Map) {
        config = Map<String, dynamic>.from(result);
        loadError = null;
      } else if (result != null) {
        // 原生返回非 Map（例如旧版本或桌面占位）时保持现有配置，仅提示不可用。
        loadError = '未能读取本机地图配置，请重试';
      }
      try {
        satellite =
            (await SharedPreferences.getInstance()).getBool('amap.satellite') ??
            false;
      } catch (_) {}
      _notify();
    } catch (_) {
      if (_disposed) return;
      loadError = '未能读取本机地图配置，请重试';
      _notify();
    }
  }

  Future<void> setConsent(bool agreed) async {
    dynamic result;
    try {
      result = await NativeBridge.call('amapSetConsent', agreed);
    } on PlatformException catch (e) {
      throw AmapSettingsException(e.message ?? '操作失败，请重试');
    } on MissingPluginException {
      throw const AmapSettingsException('当前版本不支持地图设置，请更新应用后重试');
    }
    if (_disposed) return;
    if (result is Map) {
      config = Map<String, dynamic>.from(result);
    } else if (result == true) {
      config = {...config, 'consent': agreed};
    } else {
      throw const AmapSettingsException('操作失败，请重试');
    }
    revision++;
    _notify();
    if (consent != agreed) {
      throw AmapSettingsException(agreed ? '同意隐私说明失败，请重试' : '撤回隐私同意失败，请重试');
    }
  }

  Future<void> setKey(String key) async {
    dynamic result;
    try {
      result = await NativeBridge.call('amapSetKey', key);
    } on PlatformException catch (e) {
      throw AmapSettingsException(e.message ?? '保存失败，请重试');
    } on MissingPluginException {
      throw const AmapSettingsException('当前版本不支持地图设置，请更新应用后重试');
    }
    if (_disposed) return;
    if (result is! Map) {
      throw const AmapSettingsException('保存失败：未收到本机配置，请重试');
    }
    final next = Map<String, dynamic>.from(result);
    config = next;
    revision++;
    _notify();
    if (key.isNotEmpty && next['hasKey'] != true) {
      throw const AmapSettingsException('高德 Key 保存失败，请重试');
    }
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
      if (call.method == 'error') {
        final message = '${call.arguments ?? ''}'.trim();
        setState(() => _error = message.isEmpty ? '地图加载失败，请检查网络或高德 Key' : message);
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

/// 高德地图隐私同意流程（开始页地图占位、高德设置页、保存 Key 后共用同一套表单）。
/// 返回用户同意后本机是否已处于「已同意」状态；写入失败时给出横幅并返回 false。
Future<bool> requestMapConsent(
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
              TonalButton(
                label: '查看高德隐私政策',
                glyph: AppGlyphs.info,
                onPressed: () => NativeBridge.tryCall(
                  'openUrl',
                  'https://lbs.amap.com/pages/privacy/',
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
  if (agreed != true) return settings.consent;
  try {
    await settings.setConsent(true);
  } catch (e) {
    if (context.mounted) {
      showPrismBanner(context, '$e', level: BannerLevel.error);
    }
    return settings.consent;
  }
  return settings.consent;
}

/// 打开「高德地图设置」二级页面（Key 状态、包名 / SHA1、Key 录入与隐私授权）。
Future<void> showAmapSettings(
  BuildContext context,
  AmapSettings settings,
) async {
  await settings.refresh();
  if (!context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push<void>(
    CardPageRoute<void>(builder: (_) => AmapSettingsPage(settings: settings)),
  );
}
