import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

/// 中文版 `UiLocalizations`，为 `prism_ui` 内置控件（搜索栏、菜单、弹窗、文本选区等）提供本地化文案。
class AppUiLocalizations extends UiLocalizations {
  AppUiLocalizations();

  static const LocalizationsDelegate<UiLocalizations> delegate =
      _AppUiLocalizationsDelegate();

  @override
  String get back => '返回';

  @override
  String get cancel => '取消';

  @override
  String get clearSearch => '清除搜索';

  @override
  String get close => '关闭';

  @override
  String get copy => '复制';

  @override
  String get cut => '剪切';

  @override
  String get dialog => '对话框';

  @override
  String get hidePassword => '隐藏';

  @override
  String get more => '更多';

  @override
  String get noSearchResults => '未找到匹配内容';

  @override
  String get paste => '粘贴';

  @override
  String get reset => '重置';

  @override
  String get select => '选择';

  @override
  String get search => '搜索';

  @override
  String get selectAll => '全选';

  @override
  String get showLess => '收起';

  @override
  String get showMore => '展开';

  @override
  String get showPassword => '显示';

  @override
  String get sort => '排序';

  @override
  String get submit => '确定';
}

class _AppUiLocalizationsDelegate
    extends LocalizationsDelegate<UiLocalizations> {
  const _AppUiLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<UiLocalizations> load(Locale locale) =>
      SynchronousFuture<UiLocalizations>(AppUiLocalizations());

  @override
  bool shouldReload(covariant LocalizationsDelegate<UiLocalizations> old) =>
      false;
}
