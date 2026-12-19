import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/amap.dart';
import '../state/app_state.dart';
import 'appearance_page.dart';
import 'diagnostics_page.dart';
import 'map_elevation_settings_page.dart';
import 'nfc_page.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'sensors_page.dart';

/// 一级页「设置」：只做分类入口，具体配置全部下钻二级页。
class SettingsPage extends StatelessWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return PrismScaffold(
      bar: buildPrismBar(title: '设置'),
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          return PrismScrollBody(
            startsWithSection: true,
            children: [
              generateSection(
                title: '外观',
                items: [
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.palette,
                      tone: PrismGlyphTone.connection,
                    ),
                    title: '外观与主题',
                    subtitle:
                        '${themeModeLabel(state.themeModeIndex)} · ${colorStyleLabel(state.colorStyleIndex)} · ${seedColorLabel(state.seedColorValue)}',
                    valueText: state.reduceTransparency ? '纯色浮层' : '液态玻璃',
                    showChevron: true,
                    onPressed: () =>
                        pushPrismPage(context, AppearancePage(state: state)),
                  ),
                ],
              ),
              generateSection(
                title: '工具',
                items: [
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.nfc,
                      tone: PrismGlyphTone.connection,
                    ),
                    title: 'NFC 卡片',
                    subtitle: state.nfcCards.isEmpty
                        ? '读取 NFC 信息并保存 · 以后点击即可自动运行'
                        : '已保存 ${state.nfcCards.length} 张 · 点击即可自动运行',
                    showChevron: true,
                    onPressed: () =>
                        pushPrismPage(context, NfcPage(state: state)),
                  ),
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.map,
                      tone: PrismGlyphTone.connection,
                    ),
                    title: '高德地图设置',
                    subtitle: state.maps.hasKey
                        ? '标准／卫星地图 · Key 已配置'
                        : '标准／卫星地图 · Key 与隐私',
                    showChevron: true,
                    onPressed: () => showAmapSettings(context, state.maps),
                  ),
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.terrain,
                      tone: PrismGlyphTone.data,
                    ),
                    title: '地形海拔数据',
                    subtitle: state.elevationConsent
                        ? '已允许查询 · Open-Meteo / Copernicus DEM'
                        : '未授权 · 首次选点获取时确认',
                    showChevron: true,
                    onPressed: () => pushPrismPage(
                      context,
                      MapElevationSettingsPage(state: state),
                    ),
                  ),
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.sensors,
                      tone: PrismGlyphTone.settings,
                    ),
                    title: '传感器与计步预览',
                    subtitle: '步频模拟 · 跨应用步数共享与传感器预览',
                    showChevron: true,
                    onPressed: () =>
                        pushPrismPage(context, SensorsPage(state: state)),
                  ),
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.diagnostics,
                      tone: PrismGlyphTone.system,
                    ),
                    title: '模拟定位诊断',
                    subtitle: '通道 / 回读 / 速度 / 权限 / 版本',
                    showChevron: true,
                    onPressed: () =>
                        pushPrismPage(context, DiagnosticsPage(state: state)),
                  ),
                ],
              ),
              generateSection(
                title: '系统设置入口',
                footer:
                    '位置模拟 ${state.appVersion}（com.positionsimulator）\n'
                    '高德真实标准／卫星地图，支持二段式起点与路线模拟、跑步自然变速及后台持续定位。'
                    '路线和记录保存在本机；无卡密、无账号、无授权服务器。',
                items: [
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.phone,
                      tone: PrismGlyphTone.system,
                    ),
                    title: '开发者选项 · 模拟位置',
                    showChevron: true,
                    onPressed: () => state.callNative('openDeveloperSettings'),
                  ),
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.homePin,
                      tone: PrismGlyphTone.connection,
                    ),
                    title: '系统定位设置',
                    showChevron: true,
                    onPressed: () => state.callNative('openLocationSettings'),
                  ),
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.info,
                      tone: PrismGlyphTone.settings,
                    ),
                    title: '应用信息',
                    showChevron: true,
                    onPressed: () => state.callNative('openAppDetails'),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Center(
                child: Text(
                  'UI 驱动：Prism UI · 液态玻璃与动态色彩引擎',
                  style: AppTextStyle.caption2
                      .of(context)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
