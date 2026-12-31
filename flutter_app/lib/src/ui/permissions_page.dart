import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'app_state_listener.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页：权限、模拟位置环境与悬浮窗控制（带 `ProportionBar` 环境就绪度卡片）。
class PermissionsPage extends StatelessWidget {
  final AppState state;
  const PermissionsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '权限与定位环境',
        rootPage: false,
        leading: prismBackButton(context),
        actions: [
          AppBarActionButton(
            data: IconButtonData(
              glyph: AppGlyphs.refresh,
              tooltip: '刷新状态',
              onPressed: state.refreshStatus,
            ),
          ),
        ],
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final cs = context.colorScheme;
          final readyCount = [
            state.fineLocation,
            state.mockAllowed,
            state.locationEnabled,
            state.overlayAllowed,
          ].where((ok) => ok).length;
          final allReady = readyCount == 4;
          return PrismScrollBody(
            includeDockInset: false,
            children: [
              Card(
                inert: true,
                radius: AppCorner.xl,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        GlyphBadge(
                          glyph: AppGlyphs.diagnostics,
                          tone: allReady ? GlyphTone.data : GlyphTone.settings,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                allReady
                                    ? '定位环境已全部就绪'
                                    : '尚有 ${4 - readyCount} 项待配置',
                                style: AppTextStyle.headline.of(context),
                              ),
                              Text(
                                '精确定位 · 模拟位置应用 · 系统定位服务 · 悬浮窗',
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        TonalChip(
                          label: '$readyCount / 4',
                          color: allReady
                              ? cs.successContainer
                              : cs.warningContainer,
                          foregroundColor: allReady
                              ? cs.onSuccessContainer
                              : cs.onWarningContainer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ProportionBar(
                      segments: [
                        (value: readyCount, color: cs.successFill),
                        (
                          value: 4 - readyCount,
                          color: cs.surfaceContainerHighest,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              generateSection(
                title: '必要定位权限',
                footer: '返回本页自动刷新。',
                items: [
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.crosshair,
                    tone: GlyphTone.connection,
                    title: '精确定位权限',
                    subtitle: state.fineLocation ? '已允许' : '点按申请',
                    ok: state.fineLocation,
                    onPressed: () =>
                        _call(context, 'requestLocationPermission'),
                  ),
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.phone,
                    tone: GlyphTone.settings,
                    title: '模拟位置应用',
                    subtitle: state.mockAllowed ? '已选择' : '去开发者选项选择「WaySpace」',
                    ok: state.mockAllowed,
                    onPressed: () => _call(context, 'openDeveloperSettings'),
                  ),
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.homePin,
                    tone: GlyphTone.system,
                    title: '系统定位服务',
                    subtitle: state.locationEnabled ? '已开启' : '点按开启',
                    ok: state.locationEnabled,
                    onPressed: () => _call(context, 'openLocationSettings'),
                  ),
                ],
              ),
              generateSection(
                title: '悬浮窗与后台保活',
                footer: '开启通知权限并关闭电池优化，可避免后台模拟与悬浮窗被系统误杀。',
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.layers,
                      tone: GlyphTone.data,
                    ),
                    title: '悬浮控制窗',
                    subtitle: state.overlayVisible
                        ? '已开启 · 退出应用后显示'
                        : state.overlayAllowed
                        ? '已授权 · 点按开启'
                        : '首次开启需授权',
                    trailing: Switch(
                      value: state.overlayVisible,
                      onChanged: (_) async {
                        triggerPrismHaptic(state.hapticFeedback);
                        if (!state.overlayVisible && !state.overlayAllowed) {
                          showPrismBanner(
                            context,
                            '请允许「WaySpace」的悬浮窗权限，授权返回后自动开启',
                            level: BannerLevel.info,
                          );
                        }
                        await state.callNative('toggleOverlay');
                      },
                    ),
                  ),
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.info,
                    tone: GlyphTone.connection,
                    title: '通知权限',
                    subtitle: state.notificationsAllowed
                        ? '已允许 · 可显示运行状态与快捷控制'
                        : '点按开启，便于在通知栏暂停或停止',
                    ok: state.notificationsAllowed,
                    onPressed: () =>
                        state.callNative('requestNotificationPermission'),
                  ),
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.speed,
                    tone: GlyphTone.settings,
                    title: '电池优化',
                    subtitle: state.batteryOptimizationIgnored
                        ? '不受限制'
                        : '建议将「WaySpace」设为不受限制',
                    ok: state.batteryOptimizationIgnored,
                    onPressed: () =>
                        state.callNative('openBatteryOptimizationSettings'),
                  ),
                ],
              ),
              generateSection(
                title: '系统设置',
                last: true,
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.gear,
                      tone: GlyphTone.settings,
                    ),
                    title: '应用系统详情',
                    subtitle: '管理自启动、权限与存储',
                    showChevron: true,
                    onPressed: () => state.callNative('openAppDetails'),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  /// 调用系统设置 / 权限申请类原生方法；失败时在本页直接给出横幅，不把异常抛到框架。
  Future<void> _call(BuildContext context, String method) async {
    try {
      final ok = await NativeBridge.call(
        method,
        null,
        method == 'requestLocationPermission'
            ? const Duration(seconds: 20)
            : const Duration(seconds: 5),
      );
      await state.refreshStatus();
      if (!context.mounted) return;
      // 定位权限请求返回真实授予结果：拒绝/永久拒绝都给出明确、可理解的反馈。
      if (ok is Map && ok['granted'] == false) {
        showPrismBanner(
          context,
          ok['permanentlyDenied'] == true
              ? '定位权限已被拒绝，请到系统应用详情中手动开启精确定位权限'
              : '未授予精确定位权限，可再次点按授权',
          level: BannerLevel.warning,
        );
        return;
      }
      if (ok == false) {
        showPrismBanner(context, '操作未完成，请重试', level: BannerLevel.warning);
      }
    } catch (e) {
      if (context.mounted) {
        showPrismBanner(
          context,
          friendlyErrorMessage(e),
          level: BannerLevel.error,
        );
      }
    }
  }

  Widget _permissionRow(
    BuildContext context, {
    required Glyph glyph,
    required GlyphTone tone,
    required String title,
    required String subtitle,
    required bool ok,
    required VoidCallback onPressed,
  }) {
    final cs = context.colorScheme;
    return PrismRowCard(
      leading: GlyphBadge(glyph: glyph, tone: tone),
      title: title,
      subtitle: subtitle,
      subtitleColor: ok ? cs.success : null,
      trailing: ok
          ? const SelectionBadge(size: 20, tonal: true)
          : GlyphIcon(
              Glyphs.chevronForward,
              size: 16,
              color: cs.onSurfaceVariant.opacity60,
            ),
      onPressed: () {
        triggerPrismHaptic(state.hapticFeedback);
        onPressed();
      },
    );
  }
}
