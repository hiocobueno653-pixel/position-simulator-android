import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 模拟定位诊断页：实时通道摘要卡 + 分组明细 + 快捷复制与系统跳转。
class DiagnosticsPage extends StatelessWidget {
  final AppState state;
  const DiagnosticsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '模拟定位诊断',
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
          final n = state.native;
          final mockActive = n['mockActive'] == true;
          final providers = (n['activeProviders'] as List?) ?? const [];
          final delivered = (n['lastDelivered'] as num?)?.toInt() ?? 0;
          final speedStr =
              n['lastReadbackHasSpeed'] == true && n['lastReadbackSpeed'] is num
              ? '${(n['lastReadbackSpeed'] as num).toStringAsFixed(2)} m/s'
              : '—';
          final rows = <List<String>>[
            ['SDK', '${n['sdkInt'] ?? '-'}'],
            ['设备', '${n['manufacturer'] ?? ''} ${n['model'] ?? ''}'.trim()],
            ['模拟位置应用', n['mockAllowed'] == true ? '是' : '否'],
            ['系统定位服务', n['locationEnabled'] == true ? '开' : '关'],
            ['精确定位权限', n['fineLocation'] == true ? '已允许' : '未允许'],
            ['模拟通道 active', mockActive ? '是' : '否'],
            ['已安装 providers', providers.join(', ')],
            ['最后投递', '$delivered 通道 · ${n['lastPushedAt'] ?? 0}'],
            ['系统回读', '${n['lastReadback'] ?? ''}'],
            ['系统回读海拔', '${n['lastReadbackAltitude'] ?? '—'} 米'],
            ['系统回读速度', speedStr],
            ['海拔来源', state.engine.terrainAltitude ? '地形高程／缺失时手动值' : '手动设定'],
            ['lastError', '${n['lastError'] ?? ''}'],
            ['lastWarning', '${n['lastWarning'] ?? ''}'],
            ['悬浮窗权限', n['overlayAllowed'] == true ? '已允许' : '未允许'],
          ];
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
                        PrismStatusDot(
                          color: mockActive ? cs.successFill : cs.primary,
                          active: mockActive,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            mockActive ? '模拟通道运行正常' : '模拟通道待机',
                            style: AppTextStyle.headline.of(context),
                          ),
                        ),
                        TonalChip(
                          label: 'v${state.appVersion}',
                          color: cs.secondaryContainer,
                          foregroundColor: cs.onSecondaryContainer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    PrismMetricTray(
                      tiles: [
                        PrismMetricTile(
                          label: '已安装通道',
                          value: '${providers.length}',
                          unit: '个',
                        ),
                        PrismMetricTile(
                          label: '最后投递',
                          value: '$delivered',
                          unit: '路',
                        ),
                        PrismMetricTile(label: '回读速度', value: speedStr),
                      ],
                    ),
                  ],
                ),
              ),
              generateSection(
                title: '当前状态',
                footer: '正常情况下「已安装 providers」至少包含 gps / network / fused，「最后投递」等于通道数且「系统回读」等于当前坐标。若回读为空，说明厂商系统忽略了 TestProvider。',
                items: [
                  for (final r in rows)
                    PrismRowCard(
                      title: r[0],
                      subtitle: r[1].length > 18 ? r[1] : null,
                      valueText: r[1].length > 18
                          ? null
                          : (r[1].isEmpty ? '—' : r[1]),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              PrismActionButton(
                label: '刷新状态',
                glyph: AppGlyphs.refresh,
                onPressed: state.refreshStatus,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  TonalButton(
                    glyph: AppGlyphs.copy,
                    label: '复制诊断',
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(
                          text: rows.map((r) => '${r[0]}: ${r[1]}').join('\n'),
                        ),
                      );
                      showPrismBanner(
                        context,
                        '诊断信息已复制',
                        level: BannerLevel.success,
                      );
                    },
                  ),
                  TonalButton(
                    glyph: AppGlyphs.phone,
                    label: '开发者选项',
                    onPressed: () => state.callNative('openDeveloperSettings'),
                  ),
                  TonalButton(
                    glyph: AppGlyphs.homePin,
                    label: '系统定位设置',
                    onPressed: () => state.callNative('openLocationSettings'),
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
