import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'diagnostics_page.dart';
import 'map_elevation_settings_page.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页：定位输出与海拔（手动海拔、自动地形海拔、精度、轨迹贴合、实时系统回读）。
class OutputSettingsPage extends StatelessWidget {
  final AppState state;
  const OutputSettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '定位输出与海拔',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final e = state.engine;
          final hasTerrainPoints = e.snapshotRoute().any(
            (p) => p.altitude != null,
          );
          return PrismScrollBody(
            startsWithSection: true,
            includeDockInset: false,
            children: [
              generateSection(
                title: '海拔配置',
                atTop: true,
                items: [
                  PrismRowCard(
                    title: '海拔',
                    subtitle: '−500 ～ 10000 · 点按修改手动值',
                    valueText: '${e.currentAltitude().toStringAsFixed(1)} 米',
                    showChevron: true,
                    onPressed: () async {
                      final v = await showPrismNumberDialog(
                        context,
                        title: '海拔',
                        current: e.altitudeMeters,
                        min: -500,
                        max: 10000,
                      );
                      if (v != null) {
                        e.altitudeMeters = v;
                        e.terrainAltitude = false;
                        state.saveSettings();
                        state.touch();
                      }
                    },
                  ),
                  PrismRowCard(
                    title: '自动海拔',
                    subtitle: hasTerrainPoints
                        ? '按已获取的地形高程随路线平滑变化'
                        : '在地图选点后获取地面海拔；缺失时使用手动值',
                    trailing: Switch(
                      value: e.terrainAltitude,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        e.terrainAltitude = v;
                        state.saveSettings();
                        state.touch();
                      },
                    ),
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.terrain,
                      tone: GlyphTone.data,
                    ),
                    title: '地形海拔数据与隐私',
                    subtitle: state.elevationConsent
                        ? '已授权 · Open-Meteo / Copernicus DEM'
                        : '尚未授权 · 点按查看说明',
                    showChevron: true,
                    onPressed: () => pushPrismPage(
                      context,
                      MapElevationSettingsPage(state: state),
                    ),
                  ),
                ],
              ),
              generateSection(
                title: '输出质量与轨迹',
                last: true,
                footer:
                    '实际系统位置：${state.lastReadback.isEmpty ? '—' : state.lastReadback} · 已投递 ${state.lastDelivered} 通道\n'
                    '系统模拟位置保留标准 Mock 标记；第三方应用可能使用自身定位策略。',
                items: [
                  PrismRowCard(
                    title: '报告精度',
                    subtitle: '1 ～ 100 · 点按修改',
                    valueText: '${e.accuracyMeters.toStringAsFixed(0)} 米',
                    showChevron: true,
                    onPressed: () async {
                      final v = await showPrismNumberDialog(
                        context,
                        title: '报告精度',
                        current: e.accuracyMeters,
                        min: 1,
                        max: 100,
                      );
                      if (v != null) {
                        e.accuracyMeters = v;
                        state.saveSettings();
                        state.touch();
                      }
                    },
                  ),
                  PrismRowCard(
                    title: '轨迹贴合',
                    subtitle: '严格按设定路线推进，不做横向偏移',
                    valueText: '精确贴线',
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.diagnostics,
                      tone: GlyphTone.system,
                    ),
                    title: '查看模拟定位诊断',
                    subtitle: '检查已安装 Provider、回读速度与通道状态',
                    showChevron: true,
                    onPressed: () =>
                        pushPrismPage(context, DiagnosticsPage(state: state)),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
