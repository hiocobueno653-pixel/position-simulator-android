import 'package:flutter/foundation.dart' show Factory, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/models.dart';
import '../platform/amap.dart';
import 'amap_consent.dart';
import 'amap_settings_page.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 原生高德地图视图的轻量控制句柄（适配、居中、缩放）。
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

/// 高德地图 Widget：嵌入 Android PlatformView，承载路线点、定位点与点选交互。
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
