import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/amap.dart';
import '../platform/native_bridge.dart';
import 'prism_kit.dart';

/// 高德地图隐私同意流程（开始页地图占位、高德设置页、保存 Key 后共用同一套弹窗）。
/// 采用与删除确认等一致的 `prism_ui` `AlertDialog` 浮层样式：标题 + 说明内容 + 底部双操作按钮。
/// 返回用户同意后本机是否已处于「已同意」状态；写入失败时给出横幅并返回 false。
Future<bool> requestMapConsent(
  BuildContext context,
  AmapSettings settings,
) async {
  // 同一时间只允许一个隐私同意流程，避免快速连点并发提交授权或叠出多个弹窗。
  if (settings.consentBusy) return settings.consent;
  settings.consentBusy = true;
  try {
    var finished = false;
    final agreed = await showFloatingDialog<bool>(
      context: context,
      child: Builder(
        builder: (ctx) {
          final cs = ctx.colorScheme;
          // 快速连点「同意并继续 / 暂不使用」只关闭一次，防止二次 pop 误关下层页面。
          void close(bool value) {
            if (finished) return;
            finished = true;
            Navigator.of(ctx).pop(value);
          }

          return AlertDialog(
            title: '使用高德地图',
            actions: [
              TextButton(
                onPressed: () => close(false),
                child: const Text('暂不使用'),
              ),
              TextButton(
                onPressed: () => close(true),
                child: const Text('同意并继续'),
              ),
            ],
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '地图服务与隐私说明',
                  style: AppTextStyle.subheadline
                      .of(ctx, emphasized: true)
                      .copyWith(color: cs.onSurface),
                ),
                const SizedBox(height: 6),
                const Text(
                  '标准／卫星地图、地点搜索与离线地图由高德地图 SDK 提供。启用后会向高德传输地图浏览区域、搜索词、IP 地址及 SDK 所需的设备／系统信息。',
                ),
                const SizedBox(height: 8),
                const Text(
                  '本应用不内置高德 Key，同意后需在本机填写自己申请且绑定包名与 SHA1 的 32 位 Android SDK Key。路线和运行记录仅保存在本机。',
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    style: ButtonStyle.from(
                      foregroundColor: cs.primary,
                      textStyle: AppTextStyle.footnote.of(
                        ctx,
                        emphasized: true,
                      ),
                      minimumSize: const Size(0, 36),
                      tapTargetSize: TapTargetSize.shrinkWrap,
                      padding: const EdgeInsetsDirectional.fromSTEB(0, 6, 8, 6),
                    ),
                    onPressed: () => _openPrivacyPolicy(ctx),
                    child: const Text('查看高德隐私政策'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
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
  } finally {
    settings.consentBusy = false;
  }
}

const _amapPrivacyUrl = 'https://lbs.amap.com/pages/privacy/';

/// 打开高德隐私政策；打不开浏览器时给出可手动访问的地址，而不是静默失败。
Future<void> _openPrivacyPolicy(BuildContext ctx) async {
  final ok = await NativeBridge.tryCall(
    'openUrl',
    _amapPrivacyUrl,
    const Duration(seconds: 5),
  );
  if (ok == true || !ctx.mounted) return;
  showPrismBanner(
    ctx,
    '无法打开浏览器，请手动访问：$_amapPrivacyUrl',
    level: BannerLevel.warning,
  );
}
