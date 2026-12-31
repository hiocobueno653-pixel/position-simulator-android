import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/amap.dart';
import 'amap_settings_page.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'about_page.dart';
import 'appearance_page.dart';
import 'history_page.dart';
import 'map_elevation_settings_page.dart';
import 'motion_settings_page.dart';
import 'output_settings_page.dart';
import 'permissions_page.dart';
import 'app_state_listener.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'sensors_page.dart';
import 'setup_guide.dart';

/// 一级页「设置」：按使用场景分组的二级页面入口。
///
/// 分组顺序遵循「外观 → 模拟 → 地图 → 步频 → 权限 → 数据 → 帮助」：
/// 高频配置靠前，系统级授权集中在一组，数据与帮助入口收在末尾。
/// 所有详细配置继续下钻至二级页面或表单抽屉，简单开关保留在对应二级页内。
class SettingsPage extends StatelessWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  /// 打开系统设置页；无法跳转时在本页给出横幅，而不是静默失败。
  Future<void> _openSystem(BuildContext context, String method) async {
    final ok = await NativeBridge.tryCall(
      method,
      null,
      const Duration(seconds: 5),
    );
    await state.refreshStatus();
    if (ok == null && context.mounted) {
      showPrismBanner(
        context,
        '无法打开系统设置页面，请手动前往系统设置',
        level: BannerLevel.warning,
      );
    }
  }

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
            final envReady = [
              state.fineLocation,
              state.mockAllowed,
              state.locationEnabled,
              state.overlayAllowed,
            ].where((ok) => ok).length;
            return PrismScrollBody(
              startsWithSection: true,
              children: [
                generateSection(
                  title: '外观与交互',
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
                  title: '模拟与定位',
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
                  ],
                ),
                generateSection(
                  title: '地图与海拔',
                  items: [
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.map,
                        tone: GlyphTone.connection,
                      ),
                      title: '高德地图设置',
                      subtitle: !state.maps.consent
                          ? '未同意隐私说明 · 点按查看'
                          : !state.maps.hasKey
                          ? '未配置 · 点按填写 Key'
                          : state.maps.stateLabel,
                      subtitleColor: state.maps.mapStatus == AmapMapStatus.error
                          ? cs.warning
                          : (state.maps.mapLoaded ? cs.success : null),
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
                      title: '步频模拟',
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
                  title: '权限与系统',
                  items: [
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.diagnostics,
                        tone: GlyphTone.settings,
                      ),
                      title: '权限与定位环境',
                      subtitle: envReady == 4
                          ? '定位 · 模拟位置 · 悬浮窗全部就绪'
                          : '定位 · 模拟位置 · 悬浮窗（$envReady / 4）',
                      subtitleColor: envReady == 4 ? cs.success : null,
                      showChevron: true,
                      onPressed: () =>
                          pushPrismPage(context, PermissionsPage(state: state)),
                    ),
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.phone,
                        tone: GlyphTone.system,
                      ),
                      title: '开发者选项 · 模拟位置',
                      showChevron: true,
                      onPressed: () =>
                          _openSystem(context, 'openDeveloperSettings'),
                    ),
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.homePin,
                        tone: GlyphTone.connection,
                      ),
                      title: '系统定位设置',
                      showChevron: true,
                      onPressed: () =>
                          _openSystem(context, 'openLocationSettings'),
                    ),
                  ],
                ),
                generateSection(
                  title: '数据与隐私',
                  footer: '路线、NFC 卡片与运行记录仅保存在本机，不会上传。',
                  items: [
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.historyClock,
                        tone: GlyphTone.data,
                      ),
                      title: '运行记录',
                      subtitle:
                          state.records.isEmpty ? '暂无记录' : '${state.records.length} 条记录',
                      showChevron: true,
                      onPressed: () =>
                          pushPrismPage(context, HistoryPage(state: state)),
                    ),
                  ],
                ),
                generateSection(
                  title: '帮助与关于',
                  last: true,
                  footer: 'WaySpace ${state.appVersion}',
                  items: [
                    PrismRowCard(
                      leading: const GlyphBadge(
                        glyph: AppGlyphs.help,
                        tone: GlyphTone.connection,
                      ),
                      title: '使用说明',
                      subtitle: '开始前准备清单与完整操作流程',
                      showChevron: true,
                      onPressed: () => showSetupGuide(context, state),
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
