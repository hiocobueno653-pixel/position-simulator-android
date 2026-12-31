import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// 高德地图配置的本地状态与原生读写（平台适配层，不含任何 Widget / UI 依赖）。
/// 地图视图 `AmapView` 与隐私同意弹窗位于 `ui/amap_view.dart` / `ui/amap_consent.dart`。
class AmapSettings extends ChangeNotifier {
  Map<String, dynamic> config = {};
  bool satellite = false;
  int revision = 0;
  bool _disposed = false;

  /// 设置页打开中标记：刷新配置期间重复点按不会叠出多个设置页。
  bool _opening = false;
  bool beginOpen() {
    if (_opening) return false;
    _opening = true;
    return true;
  }

  void endOpen() => _opening = false;

  /// 隐私同意弹窗进行中标记：快速连点不会并发弹出多个弹窗或重复提交授权。
  bool consentBusy = false;

  /// 本机地图配置读取失败时保存提示文案；读取成功或重试成功后清空。
  String? loadError;

  /// 实际地图视图最近一次报告的加载状态与错误原因（多个存活视图按最近上报者聚合）。
  AmapMapStatus mapStatus = AmapMapStatus.idle;
  String? mapError;
  final Map<Object, ({AmapMapStatus status, String? error})> _viewStates = {};
  Object? _lastViewOwner;

  bool get consent => config['consent'] == true;
  bool get hasKey => config['hasKey'] == true;
  String get keyHint => '${config['keyHint'] ?? ''}';

  /// 配置层面可用：已同意隐私说明且已配置 Key（不代表地图已成功加载）。
  bool get ready => consent && hasKey;

  /// 地图实际可浏览：配置可用且最新地图视图已成功加载。
  bool get mapLoaded => ready && mapStatus == AmapMapStatus.loaded;

  void reportMapStatus(AmapMapStatus status, {String? error, Object? owner}) {
    if (_disposed) return;
    final nextError = status == AmapMapStatus.error ? (error ?? '') : null;
    final key = owner ?? this;
    _viewStates[key] = (status: status, error: nextError);
    _lastViewOwner = key;
    _applyAggregate();
  }

  /// 地图视图销毁时注销其状态并回退到其它仍存活视图（例如首页地图）的真实状态。
  void unregisterMap(Object owner) {
    if (_disposed) return;
    if (_viewStates.remove(owner) == null) return;
    if (_lastViewOwner == owner) {
      _lastViewOwner = _viewStates.isEmpty ? null : _viewStates.keys.last;
    }
    _applyAggregate();
  }

  void _applyAggregate() {
    final state = _lastViewOwner == null ? null : _viewStates[_lastViewOwner];
    final nextStatus = state?.status ?? AmapMapStatus.idle;
    final nextError = state?.error;
    if (mapStatus == nextStatus && mapError == nextError) return;
    mapStatus = nextStatus;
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
    _viewStates.clear();
    _lastViewOwner = null;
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
    if (key.isEmpty && next['hasKey'] == true) {
      throw const AmapSettingsException('清除高德 Key 失败，请重试');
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
