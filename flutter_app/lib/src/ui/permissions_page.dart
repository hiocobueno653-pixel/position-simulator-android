import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'diagnostics_page.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页：权限与定位环境检查（精确定位、模拟位置应用、系统定位服务、悬浮控制窗），并下钻三级定位诊断页。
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
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final cs = context.colorScheme;
          return PrismScrollBody(
            startsWithSection: true,
            includeDockInset: false,
            children: [
              generateSection(
                title: '必要定位权限',
                footer: '以上三项全部就绪后即可正常写入系统模拟位置；修改系统设置返回本页会自动刷新。',
                items: [
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.crosshair,
                    tone: PrismGlyphTone.connection,
                    title: '精确定位权限',
                    subtitle: state.fineLocation ? '已允许' : '未允许 · 点按申请',
                    ok: state.fineLocation,
                    onPressed: () =>
                        NativeBridge.call('requestLocationPermission'),
                  ),
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.phone,
                    tone: PrismGlyphTone.settings,
                    title: '模拟位置应用',
                    subtitle: state.mockAllowed ? '已选择位置模拟' : '去开发者选项选择「位置模拟」',
                    ok: state.mockAllowed,
                    onPressed: () => NativeBridge.call('openDeveloperSettings'),
                  ),
                  _permissionRow(
                    context,
                    glyph: AppGlyphs.homePin,
                    tone: PrismGlyphTone.system,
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
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.layers,
                      tone: PrismGlyphTone.data,
                    ),
                    title: '悬浮控制窗',
                    subtitle: state.overlayVisible
                        ? '已显示 · 可在后台直接控制模拟'
                        : state.overlayAllowed
                        ? '已授权 · 开启即可显示悬浮球'
                        : '首次开启将引导授予悬浮窗权限',
                    trailing: Switch(
                      value: state.overlayVisible,
                      onChanged: (_) {
                        triggerPrismHaptic(state);
                        state.callNative('toggleOverlay');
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
                items: [
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.diagnostics,
                      tone: PrismGlyphTone.system,
                    ),
                    title: '模拟定位诊断',
                    subtitle: '检查 gps / network / fused 通道与系统回读',
                    showChevron: true,
                    onPressed: () =>
                        pushPrismPage(context, DiagnosticsPage(state: state)),
                  ),
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.info,
                      tone: PrismGlyphTone.settings,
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
    required PrismGlyphTone tone,
    required String title,
    required String subtitle,
    required bool ok,
    required VoidCallback onPressed,
  }) {
    final cs = context.colorScheme;
    return PrismRowCard(
      leading: PrismGlyphBadge(glyph: glyph, tone: tone),
      title: title,
      subtitle: subtitle,
      subtitleColor: ok ? cs.success : null,
      trailing: ok
          ? GlyphIcon(Glyphs.check, size: 19, color: cs.success)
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
