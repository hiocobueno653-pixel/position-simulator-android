import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models.dart';
import 'native_bridge.dart';

class AmapSettings extends ChangeNotifier {
  Map<String, dynamic> config = {};
  bool satellite = false;
  int revision = 0;
  bool get consent => config['consent'] == true;
  bool get hasKey => config['hasKey'] == true;
  bool get ready => consent && hasKey;
  Future<void> refresh() async {
    try {
      final result = await NativeBridge.call('amapConfig');
      if (result is Map) config = Map<String, dynamic>.from(result);
      satellite =
          (await SharedPreferences.getInstance()).getBool('amap.satellite') ??
          false;
      notifyListeners();
    } catch (_) {
      /* Native maps are only available on Android. */
    }
  }

  Future<void> setConsent(bool agreed) async {
    final result = await NativeBridge.call('amapSetConsent', agreed);
    config = Map<String, dynamic>.from(result as Map);
    revision++;
    notifyListeners();
  }

  Future<void> setKey(String key) async {
    final result = await NativeBridge.call('amapSetKey', key);
    config = Map<String, dynamic>.from(result as Map);
    revision++;
    notifyListeners();
  }

  void setSatellite(bool value) {
    satellite = value;
    SharedPreferences.getInstance().then(
      (p) => p.setBool('amap.satellite', value),
    );
    notifyListeners();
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
                color: Color(0xFF006AF5),
              ),
              const SizedBox(height: 8),
              Text(
                settings.consent ? '需要配置高德地图 Key' : '启用高德真实地图',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text('标准地图、卫星影像与地点搜索', textAlign: TextAlign.center),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () => settings.consent
                    ? showAmapSettings(context, settings)
                    : requestMapConsent(context, settings),
                child: Text(settings.consent ? '地图设置' : '阅读说明并启用'),
              ),
            ],
          ),
        );
      }
      _update();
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
  final agreed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('使用高德地图'),
      content: const SingleChildScrollView(
        child: Text(
          '标准／卫星地图和地点搜索由北京高德图强科技有限公司的高德地图 SDK 提供。使用时会向高德传输浏览区域、搜索词、IP 地址及 SDK 所需的设备／系统信息。\n\n本应用不启用高德定位客户端；路线、运行记录和标签内容保存在本机。不同意仍可使用坐标和已有路线模拟。请阅读高德隐私政策后选择。',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => NativeBridge.call(
            'openUrl',
            'https://lbs.amap.com/pages/privacy/',
          ),
          child: const Text('隐私政策'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('暂不使用'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('同意并使用'),
        ),
      ],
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
  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: const Text('高德地图设置'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '内置／本机 Key：${settings.hasKey ? '已配置' : '未配置'}\n包名：${settings.config['package'] ?? ''}\n签名 SHA1：${settings.config['sha1'] ?? ''}',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: key,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: '本机 Android SDK Key（可选）',
                  errorText: error,
                ),
              ),
              const SizedBox(height: 8),
              const Text('Key 需绑定上述包名和签名。正式包与调试包签名不同。已有内置 Key 时无需填写。'),
              TextButton(
                onPressed: () => NativeBridge.call(
                  'openUrl',
                  'https://lbs.amap.com/api/android-sdk/guide/create-project/get-key/',
                ),
                child: const Text('查看 Key 创建说明'),
              ),
              TextButton(
                onPressed: () async {
                  await settings.setConsent(!settings.consent);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: Text(settings.consent ? '撤回地图隐私同意' : '同意地图隐私说明'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
          TextButton(
            onPressed: () async {
              await settings.setKey('');
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('恢复内置 Key'),
          ),
          FilledButton(
            onPressed: () async {
              if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(key.text.trim())) {
                setS(() => error = '请输入有效的 32 位 Android SDK Key');
                return;
              }
              await settings.setKey(key.text.trim());
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
  key.dispose();
}
