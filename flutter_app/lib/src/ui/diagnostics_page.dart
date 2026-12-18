import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/app_state.dart';
import 'theme.dart';

class DiagnosticsPage extends StatelessWidget {
  final AppState state;
  const DiagnosticsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.bg,
      body: CupertinoPageScaffold(
        backgroundColor: Palette.bg,
        navigationBar: const CupertinoNavigationBar(
          previousPageTitle: '设置',
          middle: Text('模拟定位诊断'),
        ),
        child: AnimatedBuilder(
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
              [
                '最后投递',
                '${n['lastDelivered'] ?? 0} 通道 · ${n['lastPushedAt'] ?? 0}',
              ],
              ['系统回读', '${n['lastReadback'] ?? ''}'],
              ['系统回读海拔', '${n['lastReadbackAltitude'] ?? '—'} 米'],
              [
                '系统回读速度',
                n['lastReadbackHasSpeed'] == true &&
                        n['lastReadbackSpeed'] is num
                    ? '${(n['lastReadbackSpeed'] as num).toStringAsFixed(2)} m/s'
                    : '—',
              ],
              [
                '海拔来源',
                state.engine.terrainAltitude ? '地形高程／缺失时手动值' : '手动设定',
              ],
              ['lastError', '${n['lastError'] ?? ''}'],
              ['lastWarning', '${n['lastWarning'] ?? ''}'],
              [
                '悬浮窗权限',
                (n['overlayAllowed'] == true ? '已允许' : '未允许'),
              ],
            ];
            return ListView(
              padding: const EdgeInsets.fromLTRB(0, 0, 0, 40),
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              children: [
                IosGroupedSection(
                  header: '当前状态',
                  children: [
                    for (final r in rows)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 110,
                              child: Text(r[0], style: IosText.footnote),
                            ),
                            Expanded(
                              child: SelectableText(
                                r[1],
                                style: IosText.bodySmall.copyWith(
                                  fontSize: 13.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(24, 14, 24, 0),
                  child: Text(
                    '正常情况下「已安装 providers」至少包含 gps / network / fused，'
                    '「最后投递」= 通道数且「系统回读」等于当前坐标。若回读为空，说明厂商系统忽略了 TestProvider。'
                    '后台运行时由前台定位服务持续推进，并回传系统回读速度。',
                    style: IosText.footnote,
                  ),
                ),
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: CupertinoButton.tinted(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    borderRadius: BorderRadius.circular(13),
                    onPressed: state.refreshStatus,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(CupertinoIcons.refresh, size: 18),
                        SizedBox(width: 6),
                        Text('刷新'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(13),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(
                          text: rows.map((r) => '${r[0]}: ${r[1]}').join('\n'),
                        ),
                      );
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(const SnackBar(content: Text('已复制')));
                    },
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(CupertinoIcons.doc_on_clipboard, size: 18),
                        SizedBox(width: 6),
                        Text(
                          '复制诊断',
                          style: TextStyle(color: Palette.primary),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(13),
                    onPressed: () =>
                        state.callNative('openDeveloperSettings'),
                    child: const Text(
                      '打开开发者选项',
                      style: TextStyle(color: Palette.primary),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: CupertinoButton(
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(13),
                    onPressed: () => state.callNative('openLocationSettings'),
                    child: const Text(
                      '打开系统定位设置',
                      style: TextStyle(color: Palette.primary),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
