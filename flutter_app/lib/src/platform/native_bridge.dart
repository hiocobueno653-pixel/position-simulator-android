import 'package:flutter/services.dart';

/// Android 平台桥（MethodChannel: com.tinghai.campusrun/native）。
/// 纯 Dart 引擎负责所有计算；这里只调用 Android 专属能力。
class NativeBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.tinghai.campusrun/native',
  );
  static void Function(String method, dynamic args)? onEvent;

  static void attach() {
    _channel.setMethodCallHandler((call) async {
      onEvent?.call(call.method, call.arguments);
      return null;
    });
  }

  static Future<Map<String, dynamic>> getStatus() async {
    final r = await _channel.invokeMethod('getStatus');
    return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
  }

  static Future<dynamic> call(String method, [dynamic arguments]) =>
      _channel.invokeMethod(method, arguments);

  /// 尽力调用原生桥，忽略缺失插件或平台异常（适用于非关键状态同步与单元测试）。
  static Future<dynamic> tryCall(String method, [dynamic arguments]) async {
    try {
      return await _channel.invokeMethod(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<Map<String, dynamic>> mockStart() async {
    final r = await _channel.invokeMethod('mockStart');
    return r is Map
        ? Map<String, dynamic>.from(r)
        : {'ok': false, 'error': '无返回'};
  }

  static Future<Map<String, dynamic>> mockPush(Map<String, Object> loc) async {
    final r = await _channel.invokeMethod('mockPush', loc);
    return r is Map
        ? Map<String, dynamic>.from(r)
        : {'ok': false, 'error': '无返回'};
  }
}
