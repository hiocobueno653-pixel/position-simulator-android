import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'diagnostics_page.dart';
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
                footer: '以上三项全部就绪后即可正常写入系统模拟位置；修改系统设置返回本页会自动刷新。',
                items: [
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.crosshair,
                    tone: GlyphTone.connection,
                    title: '精确定位权限',
                    subtitle: state.fineLocation ? '已允许' : '未允许 · 点按申请',
                    ok: state.fineLocation,
                    onPressed: () =>
                        NativeBridge.call('requestLocationPermission'),
                  ),
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.phone,
                    tone: GlyphTone.settings,
                    title: '模拟位置应用',
                    subtitle: state.mockAllowed ? '已选择位置模拟' : '去开发者选项选择「位置模拟」',
                    ok: state.mockAllowed,
                    onPressed: () => NativeBridge.call('openDeveloperSettings'),
                  ),
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.homePin,
                    tone: GlyphTone.system,
                    title: '系统定位服务',
                    subtitle: state.locationEnabled ? '已开启' : '未开启 · 点按前往开启',
                    ok: state.locationEnabled,
                    onPressed: () => NativeBridge.call('openLocationSettings'),
                  ),
                ],
              ),
              generateSection(
                title: '悬浮窗与后台保活',
                footer: '退到后台时前台定位服务将持续推进路线；启用悬浮窗后可在其他应用界面直接暂停、继续或停止，且不会跳回本应用。',
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.layers,
                      tone: GlyphTone.data,
                    ),
                    title: '悬浮控制窗',
                    subtitle: state.overlayVisible
                        ? '已显示 · 可在后台直接控制模拟'
                        : state.overlayAllowed
                        ? '已授权 · 开启即可显示悬浮球'
                        : '首次开启将引导授予悬浮窗权限',
                    trailing: Switch(
                      value: state.overlayVisible,
                      onChanged: (_) async {
                        triggerPrismHaptic(state);
                        if (!state.overlayVisible && !state.overlayAllowed) {
                          showPrismBanner(
                            context,
                            '请允许「位置模拟」的悬浮窗权限，授权返回后自动开启',
                            level: BannerLevel.info,
                          );
                        }
                        await state.callNative('toggleOverlay');
                      },
                    ),
                  ),
                  PrismRowCard(
                    title: '悬浮窗权限状态',
                    valueText: state.overlayAllowed ? '已授权' : '未授权',
                    valueColor: state.overlayAllowed
                        ? cs.success
                        : cs.onSurfaceVariant,
                  ),
                ],
              ),
              generateSection(
                title: '深入排查',
                last: true,
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.diagnostics,
                      tone: GlyphTone.system,
                    ),
                    title: '模拟定位诊断',
                    subtitle: '检查 gps / network / fused 通道与系统回读',
                    showChevron: true,
                    onPressed: () =>
                        pushPrismPage(context, DiagnosticsPage(state: state)),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.info,
                      tone: GlyphTone.settings,
                    ),
                    title: '应用系统详情与电池优化',
                    subtitle: '建议设为不受限制，防止后台被系统休眠',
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
        triggerPrismHaptic(state);
        onPressed();
      },
    );
  }
}
