import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/amap.dart';
import '../state/app_state.dart';
import 'about_page.dart';
import 'appearance_page.dart';
import 'history_page.dart';
import 'map_elevation_settings_page.dart';
import 'motion_settings_page.dart';
import 'output_settings_page.dart';
import 'permissions_page.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'sensors_page.dart';

/// 一级页「设置」：按功能分组的二级页面入口，所有详细配置下钻至二级页面或表单抽屉。
class SettingsPage extends StatelessWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(title: '设置'),
      body: AppStateListener(
        state: state,
        builder: (context) => ListenableBuilder(
          listenable: state.maps,
          builder: (context, _) {
            final cs = context.colorScheme;
            final glassLabel = state.reduceTransparency
                ? '纯色浮层'
                : (state.ultraGlass ? '超精细玻璃' : '液态玻璃');
            final e = state.engine;
            return PrismScrollBody(
              startsWithSection: true,
              children: [
                generateSection(
                  title: '外观',
                  atTop: true,
                  items: [
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.palette,
                        tone: GlyphTone.connection,
                      ),
                      title: '外观与主题',
                      subtitle:
                          '${themeModeLabel(state.themeModeIndex)} · ${colorStyleLabel(state.colorStyleIndex)} · ${seedColorLabel(state.seedColorValue)}',
                      valueText: glassLabel,
                      showChevron: true,
                      onPressed: () =>
                          pushPrismPage(context, AppearancePage(state: state)),
                    ),
                  ],
                ),
                generateSection(
                  title: '定位与模拟',
                  items: [
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.speed,
                        tone: GlyphTone.connection,
                      ),
                      title: '运动参数',
                      subtitle:
                          '${AppState.fmtSpeedKmh(e.speed)} · ${e.activityMode == 'cycle' ? '踏频' : '步频'} ${e.cadence.toStringAsFixed(0)} · ${e.routeMode.title}',
                      showChevron: true,
                      onPressed: () =>
                          pushPrismPage(context, MotionSettingsPage(state: state)),
                    ),
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.terrain,
                        tone: GlyphTone.data,
                      ),
                      title: '定位输出与海拔',
                      subtitle:
                          '精度 ${e.accuracyMeters.toStringAsFixed(0)} 米 · ${e.terrainAltitude ? '自动地形' : '手动海拔'}',
                      showChevron: true,
                      onPressed: () =>
                          pushPrismPage(context, OutputSettingsPage(state: state)),
                    ),
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.diagnostics,
                        tone: GlyphTone.settings,
                      ),
                      title: '权限与定位环境',
                      subtitle: '定位 · 模拟位置 · 悬浮窗',
                      showChevron: true,
                      onPressed: () =>
                          pushPrismPage(context, PermissionsPage(state: state)),
                    ),
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.map,
                        tone: GlyphTone.connection,
                      ),
                      title: '高德地图设置',
                      subtitle: state.maps.ready
                          ? '已配置'
                          : (state.maps.hasKey ? 'Key 已配置 · 未同意隐私' : '未配置 · 点按填写 Key'),
                      subtitleColor: state.maps.ready ? cs.success : null,
                      showChevron: true,
                      onPressed: () => showAmapSettings(context, state.maps),
                    ),
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.terrain,
                        tone: GlyphTone.data,
                      ),
                      title: '地形海拔数据',
                      subtitle: state.elevationConsent ? '已允许查询' : '未授权',
                      showChevron: true,
                      onPressed: () => pushPrismPage(
                        context,
                        MapElevationSettingsPage(state: state),
                      ),
                    ),
                  ],
                ),
                generateSection(
                  title: '步频与计步',
                  items: [
                    PrismRowCard(
                      leading: GlyphBadge(
                        glyph: AppGlyphs.sensors,
                        tone: state.healthWrite && state.healthGranted
                            ? GlyphTone.data
                            : GlyphTone.settings,
                      ),
                      title: '步频模拟（免 root）',
                      subtitle: state.healthWrite && state.healthGranted
                          ? '已开启 Health Connect 写入'
                          : 'Health Connect · 步数共享',
                      subtitleColor: state.healthWrite && state.healthGranted
                          ? cs.success
                          : null,
                      showChevron: true,
                      onPressed: () =>
                          pushPrismPage(context, SensorsPage(state: state)),
                    ),
                  ],
                ),
                generateSection(
                  title: '数据与系统',
                  last: true,
                  footer: 'WaySpace ${state.appVersion} · 数据仅保存在本机',
                  items: [
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.historyClock,
                        tone: GlyphTone.data,
                      ),
                      title: '运行记录',
                      subtitle: state.records.isEmpty ? '暂无记录' : '${state.records.length} 条记录',
                      showChevron: true,
                      onPressed: () =>
                          pushPrismPage(context, HistoryPage(state: state)),
                    ),
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.phone,
                        tone: GlyphTone.system,
                      ),
                      title: '开发者选项 · 模拟位置',
                      showChevron: true,
                      onPressed: () => state.callNative('openDeveloperSettings'),
                    ),
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.homePin,
                        tone: GlyphTone.connection,
                      ),
                      title: '系统定位设置',
                      showChevron: true,
                      onPressed: () => state.callNative('openLocationSettings'),
                    ),
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.info,
                        tone: GlyphTone.settings,
                      ),
                      title: '关于',
                      subtitle: 'v${state.appVersion} · GPL-3.0',
                      showChevron: true,
                      onPressed: () =>
                          pushPrismPage(context, AboutPage(state: state)),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
