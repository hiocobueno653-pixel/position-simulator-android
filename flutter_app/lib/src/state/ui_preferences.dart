import 'package:flutter/foundation.dart' show VoidCallback;
import 'package:shared_preferences/shared_preferences.dart';

/// 外观、交互与无障碍偏好（纯本地持久化，不包含业务状态）。
/// 由 `AppState` 组合对外暴露，变更通过 [onChanged] 通知观察者。
class UiPreferences {
  UiPreferences({this.onChanged});

  VoidCallback? onChanged;
  SharedPreferences? _prefs;

  bool reduceTransparency = false;
  bool hapticFeedback = true;
  int themeModeIndex = 0; // 0: system, 1: light, 2: dark
  int colorStyleIndex = 0; // 0: vivid, 1: tinted, 2: soft, 3: monochrome
  int seedColorValue = 0xFF007AFF;
  bool pureBlackDark = false;
  bool ultraGlass = false;
  bool fixedNavBar = false; // 底栏：false 悬浮 / true 固定
  int tabTransitionIndex = 0; // 选项卡动画：0 淡入 / 1 滑动
  int textScaleMode = 0; // 文本缩放：0 跟随系统 / 1 自定义
  double textScaleValue = 1.0; // 自定义文本缩放 0.8 - 1.4
  int updateChannelIndex = 0; // 更新渠道：0 正式版 / 1 测试版

  static const kReduceTransparency =
      'position_simulator.ui.reduceTransparency';
  static const kHapticFeedback = 'position_simulator.ui.hapticFeedback';
  static const kThemeMode = 'position_simulator.ui.themeMode';
  static const kColorStyle = 'position_simulator.ui.colorStyle';
  static const kSeedColor = 'position_simulator.ui.seedColor';
  static const kPureBlackDark = 'position_simulator.ui.pureBlackDark';
  static const kUltraGlass = 'position_simulator.ui.ultraGlass';
  static const kFixedNavBar = 'position_simulator.ui.fixedNavBar';
  static const kTabTransition = 'position_simulator.ui.tabTransition';
  static const kTextScaleMode = 'position_simulator.ui.textScaleMode';
  static const kTextScaleValue = 'position_simulator.ui.textScaleValue';
  static const kUpdateChannel = 'position_simulator.ui.updateChannel';

  /// 从本地存储恢复全部偏好；单个键损坏或类型不符时回退默认值。
  void load(SharedPreferences? p) {
    _prefs = p;
    if (p == null) return;
    try {
      reduceTransparency = p.getBool(kReduceTransparency) ?? false;
      hapticFeedback = p.getBool(kHapticFeedback) ?? true;
      themeModeIndex = (p.getInt(kThemeMode) ?? 0).clamp(0, 2);
      colorStyleIndex = (p.getInt(kColorStyle) ?? 0).clamp(0, 3);
      seedColorValue = p.getInt(kSeedColor) ?? 0xFF007AFF;
      pureBlackDark = p.getBool(kPureBlackDark) ?? false;
      ultraGlass = p.getBool(kUltraGlass) ?? false;
      fixedNavBar = p.getBool(kFixedNavBar) ?? false;
      tabTransitionIndex = (p.getInt(kTabTransition) ?? 0).clamp(0, 1);
      textScaleMode = (p.getInt(kTextScaleMode) ?? 0).clamp(0, 1);
      textScaleValue = (p.getDouble(kTextScaleValue) ?? 1.0).clamp(0.8, 1.4);
      updateChannelIndex = (p.getInt(kUpdateChannel) ?? 0).clamp(0, 1);
    } catch (_) {}
  }

  void _notify() => onChanged?.call();

  void setReduceTransparency(bool value) {
    if (reduceTransparency == value) return;
    reduceTransparency = value;
    _prefs?.setBool(kReduceTransparency, value);
    _notify();
  }

  void setHapticFeedback(bool value) {
    if (hapticFeedback == value) return;
    hapticFeedback = value;
    _prefs?.setBool(kHapticFeedback, value);
    _notify();
  }

  void setThemeModeIndex(int value) {
    final next = value.clamp(0, 2);
    if (themeModeIndex == next) return;
    themeModeIndex = next;
    _prefs?.setInt(kThemeMode, next);
    _notify();
  }

  void setColorStyleIndex(int value) {
    final next = value.clamp(0, 3);
    if (colorStyleIndex == next) return;
    colorStyleIndex = next;
    _prefs?.setInt(kColorStyle, next);
    _notify();
  }

  void setSeedColorValue(int value) {
    if (seedColorValue == value) return;
    seedColorValue = value;
    _prefs?.setInt(kSeedColor, value);
    _notify();
  }

  void setPureBlackDark(bool value) {
    if (pureBlackDark == value) return;
    pureBlackDark = value;
    _prefs?.setBool(kPureBlackDark, value);
    _notify();
  }

  /// 液态玻璃档位：0 无（纯色浮层）/ 1 标准 / 2 极致。
  int get glassLevel => reduceTransparency ? 0 : (ultraGlass ? 2 : 1);

  void setGlassLevel(int level) {
    final next = level.clamp(0, 2);
    final nextReduce = next == 0;
    final nextUltra = next == 2;
    if (reduceTransparency == nextReduce && ultraGlass == nextUltra) return;
    reduceTransparency = nextReduce;
    ultraGlass = nextUltra;
    _prefs?.setBool(kReduceTransparency, nextReduce);
    _prefs?.setBool(kUltraGlass, nextUltra);
    _notify();
  }

  void setFixedNavBar(bool value) {
    if (fixedNavBar == value) return;
    fixedNavBar = value;
    _prefs?.setBool(kFixedNavBar, value);
    _notify();
  }

  void setTabTransitionIndex(int value) {
    final next = value.clamp(0, 1);
    if (tabTransitionIndex == next) return;
    tabTransitionIndex = next;
    _prefs?.setInt(kTabTransition, next);
    _notify();
  }

  void setTextScaleMode(int value) {
    final next = value.clamp(0, 1);
    if (textScaleMode == next) return;
    textScaleMode = next;
    _prefs?.setInt(kTextScaleMode, next);
    _notify();
  }

  void setTextScaleValue(double value) {
    final next = value.clamp(0.8, 1.4);
    if (textScaleValue == next) return;
    textScaleValue = next;
    _prefs?.setDouble(kTextScaleValue, next);
    _notify();
  }

  void setUpdateChannelIndex(int value) {
    final next = value.clamp(0, 1);
    if (updateChannelIndex == next) return;
    updateChannelIndex = next;
    _prefs?.setInt(kUpdateChannel, next);
    _notify();
  }
}
