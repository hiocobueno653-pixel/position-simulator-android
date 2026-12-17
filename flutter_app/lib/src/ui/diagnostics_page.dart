import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import 'theme.dart';

class DiagnosticsPage extends StatelessWidget {
  final AppState state;
  const DiagnosticsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: state,
      builder: (context, _) {
        final n = state.native;
        final rows = <List<String>>[
          ['SDK', '${n['sdkInt'] ?? '-'}'],
          ['设备', '${n['manufacturer'] ?? ''} ${n['model'] ?? ''}'],
          ['模拟位置应用', (n['mockAllowed'] == true ? '是' : '否')],
          ['系统定位服务', (n['locationEnabled'] == true ? '开' : '关')],
          ['精确定位权限', (n['fineLocation'] == true ? '已允许' : '未允许')],
          ['模拟通道 active', (n['mockActive'] == true ? '是' : '否')],
          [
            '已安装 providers',
            ((n['activeProviders'] as List?)?.join(', ') ?? ''),
          ],
          ['最后投递', '${n['lastDelivered'] ?? 0} 通道 · ${n['lastPushedAt'] ?? 0}'],
          ['系统回读', '${n['lastReadback'] ?? ''}'],
          ['系统回读海拔', '${n['lastReadbackAltitude'] ?? '—'} 米'],
          ['海拔来源', state.engine.terrainAltitude ? '地形高程／缺失时手动值' : '手动设定'],
          ['lastError', '${n['lastError'] ?? ''}'],
          ['lastWarning', '${n['lastWarning'] ?? ''}'],
          [
            'NFC',
            '${n['hasNfc'] == true ? '有' : '无'} · ${n['nfcEnabled'] == true ? '开' : '关'}',
          ],
          [
            'HCE 支持',
            '${n['hceSupported'] == true ? '是' : '否'} · ${n['hceEnabled'] == true ? '已启用' : '未启用'}',
          ],
          ['Reader', (n['readerOn'] == true ? '运行' : '停止')],
          ['悬浮窗权限', (n['overlayAllowed'] == true ? '已允许' : '未允许')],
        ];
        return Scaffold(
          appBar: AppBar(title: const Text('模拟定位诊断')),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              GlassCard(
                child: Column(
                  children: [
                    for (final r in rows)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 120,
                              child: Text(
                                r[0],
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Palette.muted,
                                ),
                              ),
                            ),
                            Expanded(
                              child: SelectableText(
                                r[1],
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              GlassCard(
                child: const Text(
                  '5.0 定位诊断：正常情况下「已安装 providers」至少包含 gps / network / fused，'
                  '「最后投递」= 通道数且「系统回读」等于当前坐标。若回读为空，说明厂商系统忽略了 TestProvider。'
                  '点击下方按钮可打开开发者选项重新选择「位置模拟」。',
                  style: TextStyle(fontSize: 12, color: Palette.muted),
                ),
              ),
              const SizedBox(height: 10),
              row2(
                PillButton(
                  label: '刷新',
                  icon: Icons.refresh,
                  primary: true,
                  onTap: state.refreshStatus,
                ),
                PillButton(
                  label: '复制诊断',
                  icon: Icons.copy,
                  onTap: () {
                    Clipboard.setData(
                      ClipboardData(
                        text: rows.map((r) => '${r[0]}: ${r[1]}').join('\n'),
                      ),
                    );
                    ScaffoldMessenger.of(context)
                        .showSnackBar(const SnackBar(content: Text('已复制')));
                  },
                ),
              ),
              const SizedBox(height: 8),
              PillButton(
                label: '打开开发者选项',
                icon: Icons.developer_mode,
                onTap: () => state.callNative('openDeveloperSettings'),
              ),
              const SizedBox(height: 8),
              PillButton(
                label: '打开系统定位设置',
                icon: Icons.location_on,
                onTap: () => state.callNative('openLocationSettings'),
              ),
            ],
          ),
        );
      },
    );
  }
}
