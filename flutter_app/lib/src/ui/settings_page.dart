import 'package:flutter/material.dart';

import '../state/app_state.dart';
import '../platform/amap.dart';
import 'diagnostics_page.dart';
import 'nfc_page.dart';
import 'sensors_page.dart';
import 'theme.dart';

class SettingsPage extends StatelessWidget {
  final AppState state;
  const SettingsPage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      children: [
        const Text(
          '设置',
          style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
        ),
        Text(
          '位置模拟 ${state.appVersion}',
          style: const TextStyle(fontSize: 12, color: Palette.muted),
        ),
        const SectionTitle('工具'),
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.map_outlined, color: Palette.primary),
                title: const Text('高德地图设置'),
                subtitle: const Text('标准／卫星地图 · Key 与隐私'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => showAmapSettings(context, state.maps),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.nfc_rounded, color: Palette.primary),
                title: const Text('NFC 工具'),
                subtitle: const Text('读取 · 写入 · 手机模拟标签'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => NfcPage(state: state)),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.sensors_rounded,
                  color: Palette.primary,
                ),
                title: const Text('传感器与计步预览'),
                subtitle: const Text('应用内预览，不会修改系统传感器'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => SensorsPage(state: state)),
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(
                  Icons.fact_check_outlined,
                  color: Palette.primary,
                ),
                title: const Text('模拟定位诊断'),
                subtitle: const Text('通道 / 回读 / 权限 / 版本'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => DiagnosticsPage(state: state),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SectionTitle('系统设置入口'),
        GlassCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.developer_mode),
                title: const Text('开发者选项 · 模拟位置'),
                onTap: () => state.callNative('openDeveloperSettings'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.location_on_outlined),
                title: const Text('系统定位设置'),
                onTap: () => state.callNative('openLocationSettings'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.apps),
                title: const Text('应用信息'),
                onTap: () => state.callNative('openAppDetails'),
              ),
            ],
          ),
        ),
        const SectionTitle('关于'),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '位置模拟 ${state.appVersion}',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const SizedBox(height: 4),
              const Text(
                '高德真实标准／卫星地图，支持定点与路线模拟、普通 NFC 标签读写及手机标签模拟。路线和记录保存在本机；地图与搜索需要联网。卫星影像不是实时画面。',
                style: TextStyle(fontSize: 12, color: Palette.muted),
              ),
              const SizedBox(height: 4),
              const Text(
                '无卡密、无账号、无授权服务器。',
                style: TextStyle(fontSize: 12, color: Palette.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
