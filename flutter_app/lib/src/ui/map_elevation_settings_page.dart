import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 三级页：地形海拔数据来源与隐私授权（Open-Meteo / Copernicus DEM）。
class MapElevationSettingsPage extends StatelessWidget {
  final AppState state;
  const MapElevationSettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '地形海拔数据',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final cs = context.colorScheme;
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
                        const PrismGlyphBadge(
                          glyph: AppGlyphs.terrain,
                          tone: PrismGlyphTone.data,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            '90 米地形高程',
                            style: AppTextStyle.headline.of(context),
                          ),
                        ),
                        TonalChip(
                          label: state.elevationConsent ? '已授权' : '未授权',
                          color: state.elevationConsent
                              ? cs.primaryContainer
                              : cs.surfaceContainerHighest,
                          foregroundColor: state.elevationConsent
                              ? cs.onPrimaryContainer
                              : cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      '自动海拔会将选定路线点的 WGS-84 坐标发送至 Open-Meteo，'
                      '由其读取 Copernicus DEM 90 米分辨率地形高程。'
                      '已获取的高度保存在本机，用于沿路线平滑插值。',
                      style: AppTextStyle.subheadline
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '它不包含建筑楼层高度，也不是实时测量值；关闭授权后仅使用手动海拔。',
                      style: AppTextStyle.footnote
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              generateSection(
                title: '授权控制',
                footer: '授权记录保存在本机，可随时撤回；撤回后不会再有新的高程请求发出。',
                items: [
                  PrismRowCard(
                    title: '允许查询地形高程',
                    subtitle: state.elevationConsent
                        ? '已允许 · 选点后自动获取'
                        : '未允许 · 选点不会联网',
                    trailing: Switch(
                      value: state.elevationConsent,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        if (v) {
                          state.allowElevation();
                        } else {
                          state.revokeElevation();
                        }
                      },
                    ),
                  ),
                  PrismRowCard(
                    title: '数据来源',
                    subtitle: 'Open-Meteo · Copernicus DEM GLO-90',
                  ),
                  PrismRowCard(
                    title: '已缓存的路线高程',
                    valueText:
                        state.engine.snapshotRoute().any(
                          (p) => p.altitude != null,
                        )
                        ? '已获取'
                        : '尚无',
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
