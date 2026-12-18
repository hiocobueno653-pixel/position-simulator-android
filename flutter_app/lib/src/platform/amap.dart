import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';
import '../ui/ios_dialog.dart';
import '../ui/theme.dart';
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
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.settings,
    builder: (context, _) {
      final settings = widget.settings;
      if (!settings.ready) {
        return Container(
          color: const Color(0xFFF0F4FA),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.map_outlined,
                size: 32,
                color: Palette.primary,
              ),
              const SizedBox(height: 8),
              Text(
                settings.consent ? '请填写高德地图 Key' : '启用高德真实地图',
                style: IosText.headline.copyWith(fontSize: 16),
              ),
              const SizedBox(height: 6),
              Text(
                settings.consent
                    ? '本应用不内置 Key，请填写你自己的高德 Android SDK Key'
                    : '标准地图、卫星影像与地点搜索',
                textAlign: TextAlign.center,
                style: IosText.footnote,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => settings.consent
                    ? showAmapSettings(context, settings)
                    : requestMapConsent(context, settings),
                child: Text(settings.consent ? '填写高德 Key' : '阅读说明并启用'),
              ),
            ],
          ),
        );
      }
      return Semantics(
        container: true,
        label: '高德真实地图',
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: Stack(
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
                top: 10,
                right: 10,
                child: Material(
                  color: Colors.white.withValues(alpha: .95),
                  borderRadius: BorderRadius.circular(22),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                          onPressed: () => settings.setSatellite(false),
                          child: Text(
                            '标准',
                            style: TextStyle(
                              fontWeight: settings.satellite
                                  ? FontWeight.w400
                                  : FontWeight.w800,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => settings.setSatellite(true),
                          child: Text(
                            '卫星',
                            style: TextStyle(
                              fontWeight: settings.satellite
                                  ? FontWeight.w800
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 8,
                left: 8,
                child: Material(
                  color: Colors.white.withValues(alpha: .95),
                  shape: const CircleBorder(),
                  child: IconButton(
                    tooltip: '高德地图设置',
                    onPressed: () => showAmapSettings(context, settings),
                    icon: const Icon(Icons.tune, size: 20),
                  ),
                ),
              ),
              if (_error != null)
                Positioned(
                  bottom: 35,
                  left: 8,
                  right: 8,
                  child: Material(color: Colors.white, child: Text(_error!)),
                ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> requestMapConsent(
  BuildContext context,
  AmapSettings settings,
) async {
  final agreed = await showIosDialog<bool>(
    context,
    builder: (ctx) => IosDialog(
      title: '使用高德地图',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SingleChildScrollView(
            child: Text(
              '标准／卫星地图和地点搜索由北京高德图强科技有限公司的高德地图 SDK 提供。使用时会向高德传输浏览区域、搜索词、IP 地址及 SDK 所需的设备／系统信息。\n\n本应用不内置高德 Key，同意后请自行填写你的高德 Android SDK Key；路线、运行记录和标签内容保存在本机。不同意仍可使用坐标和已有路线模拟。',
              style: TextStyle(fontSize: 13.5, color: Palette.ink, height: 1.45),
            ),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => NativeBridge.call(
                'openUrl',
                'https://lbs.amap.com/pages/privacy/',
              ),
              child: const Text('查看高德隐私政策'),
            ),
          ),
        ],
      ),
      actions: IosDialogButtons(
        cancelLabel: '暂不使用',
        confirmLabel: '同意并继续',
        onCancel: () => Navigator.pop(ctx, false),
        onConfirm: () => Navigator.pop(ctx, true),
      ),
    ),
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
  await showIosDialog<void>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => IosDialog(
        title: '高德地图设置',
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Palette.separator, width: 0.5),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      settings.hasKey
                          ? '本机 Key：已配置${settings.keyHint.isEmpty ? '' : '（${settings.keyHint}）'}'
                          : '本机 Key：未配置（需自行填写）',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: settings.hasKey ? Palette.ok : Palette.orange,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '包名：$pkg\nSHA1：$sha1',
                      style: IosText.caption.copyWith(fontSize: 11.5),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: key,
                obscureText: obscure,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: '高德 Android SDK Key（32 位）',
                  hintText: '粘贴你的 32 位 Key',
                  errorText: error,
                  suffixIcon: IconButton(
                    tooltip: obscure ? '显示 Key' : '隐藏 Key',
                    icon: Icon(
                      obscure
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                      size: 19,
                    ),
                    onPressed: () => setS(() => obscure = !obscure),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '本应用不内置 Key，仅保存在本机。请在高德开放平台创建 Android 平台 Key 并绑定上方包名与 SHA1。',
                style: IosText.caption,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: '包名：$pkg\nSHA1：$sha1'),
                      );
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(
                          const SnackBar(content: Text('已复制包名与 SHA1')),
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
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      child: const Text(
                        '清除 Key',
                        style: TextStyle(color: Palette.error),
                      ),
                    ),
                  TextButton(
                    onPressed: () async {
                      await settings.setConsent(!settings.consent);
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text(settings.consent ? '撤回隐私同意' : '同意隐私说明'),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: IosDialogButtons(
          cancelLabel: '关闭',
          confirmLabel: '保存 Key',
          onCancel: () => Navigator.pop(ctx),
          onConfirm: () async {
            final trimmed = key.text.trim();
            if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(trimmed)) {
              setS(() => error = '请输入有效的 32 位高德 Android SDK Key');
              return;
            }
            await settings.setKey(trimmed);
            if (ctx.mounted) Navigator.pop(ctx);
          },
        ),
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) => key.dispose());
}
