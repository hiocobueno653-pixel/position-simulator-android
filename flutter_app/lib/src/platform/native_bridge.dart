import 'dart:async';

import 'package:flutter/services.dart';

/// Android 平台桥（MethodChannel: com.wayspace/native）。
/// 纯 Dart 引擎负责所有计算；这里只调用 Android 专属能力。
///
/// 所有调用都可附带超时：原生端同步方法若因主线程阻塞、Activity 已销毁或回调丢失而
/// 不再返回，调用方不会永久卡在等待中。
class NativeBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.wayspace/native',
  );
  static void Function(String method, dynamic args)? onEvent;

  static void attach() {
    _channel.setMethodCallHandler((call) async {
      onEvent?.call(call.method, call.arguments);
      return null;
    });
  }

  static Future<Map<String, dynamic>> getStatus() async {
    final r = await _channel
        .invokeMethod('getStatus')
        .timeout(const Duration(seconds: 5));
    return r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
  }

  static Future<dynamic> call(
    String method, [
    dynamic arguments,
    Duration? timeout,
  ]) {
    final future = _channel.invokeMethod(method, arguments);
    return timeout == null ? future : future.timeout(timeout);
  }

  /// 尽力调用原生桥，忽略缺失插件、平台异常与超时（适用于非关键状态同步与单元测试）。
  static Future<dynamic> tryCall(
    String method, [
    dynamic arguments,
    Duration? timeout,
  ]) async {
    try {
      final future = _channel.invokeMethod(method, arguments);
      return timeout == null ? await future : await future.timeout(timeout);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on TimeoutException {
      return null;
    }
  }

  static Future<Map<String, dynamic>> mockStart() async {
    final r = await _channel
        .invokeMethod('mockStart')
        .timeout(const Duration(seconds: 8));
    return r is Map
        ? Map<String, dynamic>.from(r)
        : {'ok': false, 'error': '无返回'};
  }

  static Future<Map<String, dynamic>> mockPush(Map<String, Object> loc) async {
    final r = await _channel
        .invokeMethod('mockPush', loc)
        .timeout(const Duration(seconds: 3));
    return r is Map
        ? Map<String, dynamic>.from(r)
        : {'ok': false, 'error': '无返回'};
  }
}
