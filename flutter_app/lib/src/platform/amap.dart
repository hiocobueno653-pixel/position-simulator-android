import 'dart:async';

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

/// 地图视图的实际加载状态：与「已同意隐私」「已配置 Key」两个配置状态严格区分。
enum AmapMapStatus { idle, loading, loaded, error }

class AmapSettings extends ChangeNotifier {
  Map<String, dynamic> config = {};
  bool satellite = false;
  int revision = 0;
  bool _disposed = false;

  /// 本机地图配置读取失败时保存提示文案；读取成功或重试成功后清空。
  String? loadError;

  /// 实际地图视图最近一次报告的加载状态与错误原因。
  AmapMapStatus mapStatus = AmapMapStatus.idle;
  String? mapError;

  bool get consent => config['consent'] == true;
  bool get hasKey => config['hasKey'] == true;
  String get keyHint => '${config['keyHint'] ?? ''}';

  /// 配置层面可用：已同意隐私说明且已配置 Key（不代表地图已成功加载）。
  bool get ready => consent && hasKey;

  /// 地图实际可浏览：配置可用且最新地图视图已成功加载。
  bool get mapLoaded => ready && mapStatus == AmapMapStatus.loaded;

  void reportMapStatus(AmapMapStatus status, {String? error}) {
    if (_disposed) return;
    final nextError = status == AmapMapStatus.error ? (error ?? '') : null;
    if (mapStatus == status && mapError == nextError) return;
    mapStatus = status;
    mapError = nextError;
    _notify();
  }

  /// 给界面展示的单一状态文案，覆盖未授权、缺 Key、加载中、加载成功与失败。
  String get stateLabel {
    if (!consent) return '未同意隐私说明';
    if (!hasKey) return '未配置 Key';
    switch (mapStatus) {
      case AmapMapStatus.loaded:
        return '地图可用';
      case AmapMapStatus.error:
        final detail = mapError?.trim() ?? '';
        return detail.isEmpty ? '地图加载失败，请重试' : '地图加载失败：$detail';
      case AmapMapStatus.loading:
        return '正在加载地图…';
      case AmapMapStatus.idle:
        return '已配置 · 等待进入地图';
    }
  }

  void _resetMapStatus() {
    mapStatus = AmapMapStatus.idle;
    mapError = null;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> refresh() async {
    try {
      final result = await NativeBridge.call(
        'amapConfig',
        null,
        const Duration(seconds: 5),
      );
      if (_disposed) return;
      if (result is Map) {
        config = Map<String, dynamic>.from(result);
        loadError = null;
        if (!ready) _resetMapStatus();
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
      result = await NativeBridge.call(
        'amapSetConsent',
        agreed,
        const Duration(seconds: 6),
      );
    } on PlatformException catch (e) {
      throw AmapSettingsException(e.message ?? '操作失败，请重试');
    } on MissingPluginException {
      throw const AmapSettingsException('当前版本不支持地图设置，请更新应用后重试');
    } on TimeoutException {
      throw const AmapSettingsException('操作超时，请重试');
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
    if (!ready) _resetMapStatus();
    _notify();
    if (consent != agreed) {
      throw AmapSettingsException(agreed ? '同意隐私说明失败，请重试' : '撤回隐私同意失败，请重试');
    }
  }

  Future<void> setKey(String key) async {
    dynamic result;
    try {
      result = await NativeBridge.call(
        'amapSetKey',
        key,
        const Duration(seconds: 6),
      );
    } on PlatformException catch (e) {
      throw AmapSettingsException(e.message ?? '保存失败，请重试');
    } on MissingPluginException {
      throw const AmapSettingsException('当前版本不支持地图设置，请更新应用后重试');
    } on TimeoutException {
      throw const AmapSettingsException('保存超时，请重试');
    }
    if (_disposed) return;
    if (result is! Map) {
      throw const AmapSettingsException('保存失败：未收到本机配置，请重试');
    }
    final next = Map<String, dynamic>.from(result);
    config = next;
    revision++;
    if (!ready) _resetMapStatus();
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

  Future<void> _invoke(String method, [dynamic arguments]) async {
    final channel = _channel;
    if (channel == null) return;
    try {
      await channel
          .invokeMethod(method, arguments)
          .timeout(const Duration(seconds: 3));
    } catch (_) {
      // 地图视图已销毁或原生暂不可用时忽略，由下一次 update / 重建恢复。
    }
  }

  Future<void> fit() => _invoke('fit');
  Future<void> center(Coord point) => _invoke('center', _coord(point));
  Future<void> zoom(double delta) => _invoke('zoom', delta);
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
  int _attempt = 0; // 加载失败后的重试计数：变化时重建原生地图视图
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

  static String get _defaultMapError => '地图加载失败，请检查网络、高德 Key 或设备兼容性';

  /// [includePoints] 为 false 时只更新定位点/相机等轻量字段：
  /// 模拟运行期间每秒都会刷新位置，避免重复下发整条路线并让原生端重建折线与标记。
  Map<String, Object?> _data({bool includePoints = true}) => {
    if (includePoints) 'points': widget.points.map(_coord).toList(),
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
    final geometryChanged =
        !listEquals(oldWidget.points, widget.points) ||
        oldWidget.closed != widget.closed ||
        oldWidget.editable != widget.editable;
    final positionChanged = oldWidget.position != widget.position;
    if (geometryChanged) {
      _update();
    } else if (positionChanged) {
      _update(includePoints: false);
    }
    if (oldWidget.center != widget.center && widget.center != null) {
      _channel
          ?.invokeMethod('center', _coord(widget.center!))
          .catchError((_) {});
    }
    if (widget.center == null &&
        !widget.editable &&
        (oldWidget.center != null ||
            !listEquals(oldWidget.points, widget.points)) &&
        widget.points.isNotEmpty) {
      _channel?.invokeMethod('fit').catchError((_) {});
    }
  }

  Future<void> _update({bool includePoints = true}) async {
    final channel = _channel;
    if (channel == null) return;
    try {
      await channel.invokeMethod(
        'update',
        _data(includePoints: includePoints),
      );
    } on PlatformException catch (e) {
      _reportError(e.message ?? _defaultMapError);
    } on MissingPluginException {
      // Ignore in widget tests without an Android PlatformView host.
    }
  }

  void _reportError(String message) {
    if (!mounted) return; // 页面已销毁后的迟到错误不再污染全局地图状态
    final text = message.trim().isEmpty ? _defaultMapError : message.trim();
    setState(() => _error = text);
    widget.settings.reportMapStatus(AmapMapStatus.error, error: text);
  }

  /// 加载失败后重建原生视图重试；原生初始化失败时旧的 PlatformView 无法恢复，必须重新创建。
  void _retry() {
    if (!widget.settings.ready) return;
    widget.settings.reportMapStatus(AmapMapStatus.loading);
    setState(() {
      _error = null;
      _attempt++;
    });
  }

  void _created(int id) {
    _channel?.setMethodCallHandler(null);
    final channel = MethodChannel('position_simulator/amap/$id');
    _channel = channel;
    widget.controller?._channel = channel;
    widget.settings.reportMapStatus(AmapMapStatus.loading);
    channel.setMethodCallHandler((call) async {
      if (!mounted) return;
      if (call.method == 'loaded') {
        if (_error != null) setState(() => _error = null);
        widget.settings.reportMapStatus(AmapMapStatus.loaded);
        return;
      }
      if (call.method == 'error') {
        final message = '${call.arguments ?? ''}'.trim();
        _reportError(message.isEmpty ? _defaultMapError : message);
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
                key: ValueKey('${settings.revision}-$_attempt'),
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
                    padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _error!,
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onErrorContainer),
                          ),
                        ),
                        const SizedBox(width: 4),
                        TextButton(
                          onPressed: _retry,
                          style: ButtonStyle.from(
                            foregroundColor: cs.onErrorContainer,
                            textStyle: AppTextStyle.caption1.of(
                              context,
                              emphasized: true,
                            ),
                            minimumSize: const Size(0, 32),
                            tapTargetSize: TapTargetSize.shrinkWrap,
                            padding: const EdgeInsetsDirectional.fromSTEB(
                              8,
                              4,
                              8,
                              4,
                            ),
                          ),
                          child: const Text('重试'),
                        ),
                      ],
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
