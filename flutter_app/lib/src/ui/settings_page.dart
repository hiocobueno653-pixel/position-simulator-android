import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../platform/amap.dart';
import '../state/app_state.dart';
import 'diagnostics_page.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';
import 'sensors_page.dart';

/// 设置页面：全面集成 `prism_ui` 外观定制（深浅主题、4 套 HCT 色彩风格、主题种子色、液态玻璃开关）与工具入口。
class SettingsPage extends StatelessWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final bottomInset = BottomInsetScope.of(context);
    return PrismScaffold(
      bar: buildPrismBar(title: '设置'),
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              (FloatingBarScope.of(context) ?? 0) + 6,
              16,
              bottomInset + 20,
            ),
            sliver: SliverList.list(
              children: [
                generateSection(
                  title: 'Prism 外观与液态玻璃',
                  items: [
                    Card(
                      inert: true,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('外观模式', style: AppTextStyle.headline.of(context)),
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: kSegmentedOverhang / 2,
                            ),
                            child: SegmentedControl<int>(
                              segments: const [
                                (0, '跟随系统'),
                                (1, '浅色'),
                                (2, '深色'),
                              ],
                              value: state.themeModeIndex,
                              onChanged: (v) {
                                triggerPrismHaptic(state);
                                state.setThemeModeIndex(v);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    Card(
                      inert: true,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('色彩风格', style: AppTextStyle.headline.of(context)),
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: kSegmentedOverhang / 2,
                            ),
                            child: SegmentedControl<int>(
                              segments: const [
                                (0, '鲜明'),
                                (1, '浸染'),
                                (2, '柔和'),
                                (3, '纯净'),
                              ],
                              value: state.colorStyleIndex,
                              onChanged: (v) {
                                triggerPrismHaptic(state);
                                state.setColorStyleIndex(v);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                    Card(
                      inert: true,
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('主题主色', style: AppTextStyle.headline.of(context)),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            children: [
                              for (final preset in kPrismSeedColors)
                                _colorDot(
                                  context,
                                  name: preset.name,
                                  colorValue: preset.color,
                                  selected: state.seedColorValue == preset.color,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Card(
                      inert: true,
                      child: ListRow(
                        leading: const PrismGlyphBadge(
                          glyph: AppGlyphs.glass,
                          tone: PrismGlyphTone.connection,
                        ),
                        title: const Text('减少透明效果'),
                        subtitle: const Text('关闭 Liquid Glass 折射材质，改用纯色浮层'),
                        trailing: Switch(
                          value: state.reduceTransparency,
                          onChanged: (v) {
                            triggerPrismHaptic(state);
                            state.setReduceTransparency(v);
                          },
                        ),
                      ),
                    ),
                    Card(
                      inert: true,
                      child: ListRow(
                        leading: const PrismGlyphBadge(
                          glyph: AppGlyphs.haptic,
                          tone: PrismGlyphTone.settings,
                        ),
                        title: const Text('触感反馈'),
                        subtitle: const Text('点按与切换时提供轻震动'),
                        trailing: Switch(
                          value: state.hapticFeedback,
                          onChanged: (v) {
                            state.setHapticFeedback(v);
                            if (v) triggerPrismHaptic(state);
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                generateSection(
                  title: '工具',
                  items: [
                    PrismRowCard(
                      leading: const PrismGlyphBadge(
                        glyph: AppGlyphs.map,
                        tone: PrismGlyphTone.connection,
                      ),
                      title: '高德地图设置',
                      subtitle: '标准／卫星地图 · Key 与隐私',
                      showChevron: true,
                      onPressed: () => showAmapSettings(context, state.maps),
                    ),
                    PrismRowCard(
                      leading: const PrismGlyphBadge(
                        glyph: AppGlyphs.terrain,
                        tone: PrismGlyphTone.data,
                      ),
                      title: '自动海拔与数据来源',
                      subtitle: state.elevationConsent
                          ? '已允许查询 · Open-Meteo / Copernicus DEM'
                          : '首次选点获取时确认 · 约 90 米地形高程',
                      showChevron: true,
                      onPressed: () => _showElevationDialog(context),
                    ),
                    PrismRowCard(
                      leading: const PrismGlyphBadge(
                        glyph: AppGlyphs.sensors,
                        tone: PrismGlyphTone.settings,
                      ),
                      title: '传感器与计步预览',
                      subtitle: '应用内预览，不会修改系统传感器',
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
                      '位置模拟 ${state.appVersion}（com.positionsimulator）\n高德真实标准／卫星地图，支持二段式起点与路线模拟、跑步自然变速及后台持续定位。路线和记录保存在本机；无卡密、无账号、无授权服务器。',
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
                        glyph: AppGlyphs.gear,
                        tone: PrismGlyphTone.settings,
                      ),
                      title: '应用信息',
                      showChevron: true,
                      onPressed: () => state.callNative('openAppDetails'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Center(
                  child: Text(
                    'UI 驱动：Prism UI · 液态玻璃与动态色彩引擎',
                    style: AppTextStyle.caption2
                        .of(context)
                        .copyWith(color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _colorDot(
    BuildContext context, {
    required String name,
    required int colorValue,
    required bool selected,
  }) {
    final cs = context.colorScheme;
    final swatch = Color(colorValue);
    return Tooltip(
      message: name,
      child: ElasticPress(
        child: PressRegion(
          onTap: () {
            triggerPrismHaptic(state);
            state.setSeedColorValue(colorValue);
          },
          child: Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: swatch,
              border: Border.all(
                color: selected ? cs.onSurface : swatch.withValues(alpha: 0.35),
                width: selected ? 2.5 : 1,
              ),
            ),
            child: selected
                ? const Center(
                    child: GlyphIcon(
                      Glyphs.check,
                      size: 16,
                      color: Colors.white,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Future<void> _showElevationDialog(BuildContext context) async {
    await showFloatingDialog<void>(
      context: context,
      child: AlertDialog(
        title: '地面海拔数据',
        destructive: state.elevationConsent,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
          if (state.elevationConsent)
            TextButton(
              onPressed: () async {
                await state.revokeElevation();
                if (context.mounted) Navigator.of(context).pop();
              },
              child: const Text('撤回同意'),
            ),
        ],
        child: const Text(
          '自动海拔会将选定路线点的 WGS-84 坐标发送至 Open-Meteo，使用 Copernicus DEM 90 米分辨率地形高程。已获取的高度保存在本机。它不包含建筑楼层高度，也不是实时测量值。',
        ),
      ),
    );
  }
}
