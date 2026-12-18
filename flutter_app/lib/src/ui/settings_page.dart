import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../platform/amap.dart';
import 'diagnostics_page.dart';
import 'ios_dialog.dart';
import 'nfc_page.dart';
import 'sensors_page.dart';
import 'theme.dart';

class SettingsPage extends StatelessWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 8, 0, 124),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      children: [
        const IosPageHeader(title: '设置', subtitle: '位置模拟 · 本地数据与工具'),
        const SizedBox(height: 8),
        IosGroupedSection(
          header: '外观与交互',
          children: [
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.blur_on_rounded,
                color: Palette.indigo,
              ),
              title: '减少透明效果',
              subtitle: '以不透明纯色替代 Liquid Glass 模糊材质',
              trailing: IosSwitch(
                value: state.reduceTransparency,
                onChanged: state.setReduceTransparency,
              ),
            ),
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.vibration_rounded,
                color: Palette.pink,
              ),
              title: '触感反馈',
              subtitle: '点按与切换时提供轻震动',
              trailing: IosSwitch(
                value: state.hapticFeedback,
                onChanged: state.setHapticFeedback,
              ),
            ),
          ],
        ),
        IosGroupedSection(
          header: '工具',
          children: [
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.map_rounded,
                color: Palette.primary,
              ),
              title: '高德地图设置',
              subtitle: '标准／卫星地图 · Key 与隐私',
              showChevron: true,
              onTap: () => showAmapSettings(context, state.maps),
            ),
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.terrain_rounded,
                color: Palette.orange,
              ),
              title: '自动海拔与数据来源',
              subtitle: state.elevationConsent
                  ? '已允许查询 · Open-Meteo / Copernicus DEM'
                  : '首次选点获取时确认 · 约 90 米地形高程',
              showChevron: true,
              onTap: () => showIosDialog<void>(
                context,
                builder: (ctx) => IosDialog(
                  title: '地面海拔数据',
                  message:
                      '自动海拔会将选定路线点的 WGS-84 坐标发送至 Open-Meteo，使用 Copernicus DEM 90 米分辨率地形高程。已获取的高度保存在本机。它不包含建筑楼层高度，也不是实时测量值。',
                  actions: Row(
                    children: [
                      if (state.elevationConsent)
                        Expanded(
                          child: IosDialogAction(
                            label: '撤回同意',
                            destructive: true,
                            onTap: () async {
                              await state.revokeElevation();
                              if (ctx.mounted) Navigator.pop(ctx);
                            },
                          ),
                        ),
                      Expanded(
                        child: IosDialogAction(
                          label: '关闭',
                          bold: true,
                          onTap: () => Navigator.pop(ctx),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.nfc_rounded,
                color: Palette.teal,
              ),
              title: 'NFC 工具',
              subtitle: '读取 · 写入 · 手机模拟标签',
              showChevron: true,
              onTap: () => Navigator.push(
                context,
                IosPageRoute(builder: (_) => NfcPage(state: state)),
              ),
            ),
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.sensors_rounded,
                color: Palette.purple,
              ),
              title: '传感器与计步预览',
              subtitle: '应用内预览，不会修改系统传感器',
              showChevron: true,
              onTap: () => Navigator.push(
                context,
                IosPageRoute(builder: (_) => SensorsPage(state: state)),
              ),
            ),
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.fact_check_rounded,
                color: Palette.ok,
              ),
              title: '模拟定位诊断',
              subtitle: '通道 / 回读 / 权限 / 版本',
              showChevron: true,
              onTap: () => Navigator.push(
                context,
                IosPageRoute(builder: (_) => DiagnosticsPage(state: state)),
              ),
            ),
          ],
        ),
        IosGroupedSection(
          header: '系统设置入口',
          children: [
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.developer_mode_rounded,
                color: Palette.gray,
              ),
              title: '开发者选项 · 模拟位置',
              showChevron: true,
              onTap: () => state.callNative('openDeveloperSettings'),
            ),
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.location_on_rounded,
                color: Palette.error,
              ),
              title: '系统定位设置',
              showChevron: true,
              onTap: () => state.callNative('openLocationSettings'),
            ),
            IosListRow(
              leading: const IosIconBadge(
                icon: Icons.apps_rounded,
                color: Palette.primary,
              ),
              title: '应用信息',
              showChevron: true,
              onTap: () => state.callNative('openAppDetails'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '位置模拟 ${state.appVersion}',
                style: IosText.headline.copyWith(fontSize: 15),
              ),
              const SizedBox(height: 4),
              const Text(
                '高德真实标准／卫星地图，支持定点与路线模拟、普通 NFC 标签读写及手机标签模拟。路线和记录保存在本机；地图与搜索需要联网。卫星影像不是实时画面。',
                style: IosText.footnote,
              ),
              const SizedBox(height: 4),
              const Text(
                '无卡密、无账号、无授权服务器。',
                style: IosText.footnote,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
