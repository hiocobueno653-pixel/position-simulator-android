import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/nfc_card.dart';
import '../state/app_state.dart';
import 'prism_kit.dart';

bool _nfcLaunching = false;

/// 运行已保存的 NFC 卡片并给出横幅反馈（控制台快捷卡片与 NFC 页共用）。
///
/// 返回 true 表示已处理（执行过跳转或给出了失败提示）；返回 false 表示卡片没有可自动跳转的内容，
/// 由调用方决定是否打开卡片详情。
Future<bool> runNfcCardWithFeedback(
  BuildContext context,
  AppState state,
  NfcCard card,
) async {
  if (_nfcLaunching) return true;
  triggerPrismHaptic(state.hapticFeedback);
  if (!card.canAutoRun) return false;
  _nfcLaunching = true;
  Map<String, dynamic> res;
  try {
    res = await state.runNfcCard(card);
  } finally {
    _nfcLaunching = false;
  }
  if (!context.mounted) return true;
  final ok = (res['ok'] as num?)?.toInt() ?? 0;
  final notes = (res['notes'] as List? ?? const []).join('；');
  final exact = res['exact'] == true;
  final launchedBy = '${res['launchedBy'] ?? ''}';
  if (ok > 0) {
    if (exact) {
      showPrismBanner(
        context,
        launchedBy == 'web' || launchedBy == 'scheme'
            ? '已打开「${card.name}」的链接页面'
            : launchedBy == 'ndef'
            ? '已按系统 NFC 标签方式打开「${card.name}」对应页面'
            : '已打开「${card.name}」对应的应用内页面',
        level: BannerLevel.success,
      );
    } else {
      final fallback = '${res['fallbackReason'] ?? ''}';
      showPrismBanner(
        context,
        fallback.isEmpty
            ? '「${card.name}」仅匹配到应用首页，未找到卡片中的页面直达入口'
            : '未匹配到页面直达入口（$fallback），已启动应用首页',
        level: BannerLevel.warning,
      );
    }
    return true;
  }
  showPrismBanner(
    context,
    notes.isEmpty ? '「${card.name}」没有可自动跳转的内容' : notes,
    level: BannerLevel.warning,
  );
  return true;
}
