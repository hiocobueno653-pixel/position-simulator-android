import 'package:flutter/material.dart';

import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import '../platform/amap.dart';
import 'theme.dart';

class HomePage extends StatelessWidget {
  final AppState state;
  const HomePage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final e = state.engine;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '位置模拟',
                    style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${state.appVersion} · 地图与位置工具',
                    style: const TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.help_outline_rounded),
              onPressed: () => _showHelp(context),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 240,
          child: AmapView(
            settings: state.maps,
            points: e.snapshotRoute(),
            position: e.routeSize > 0 ? e.currentCoordinate() : null,
            closed: e.closedRoute,
          ),
        ),
        const SizedBox(height: 12),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: e.running ? Palette.ok : Palette.muted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      state.statusLabel,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: e.running ? Palette.ok : Palette.ink,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                state.formattedCoordinate,
                style: const TextStyle(fontSize: 13, color: Palette.muted),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  _metric(
                    '距离',
                    '${state.engine.totalDistance.toStringAsFixed(0)}',
                    '米',
                  ),
                  _metric('步数', '${e.totalStepsIntValue()}', '步'),
                  _metric(
                    '时间',
                    state.durationText(e.elapsedMillis ~/ 1000),
                    '',
                  ),
                ],
              ),
              const SizedBox(height: 16),
              row2(
                PillButton(
                  label: e.running ? '停止模拟' : '开始模拟',
                  icon: e.running
                      ? Icons.stop_rounded
                      : Icons.play_arrow_rounded,
                  primary: true,
                  onTap: () async {
                    if (e.running) {
                      await state.stopSimulation();
                    } else {
                      final ok = await state.startSimulation();
                      if (!ok && state.message != null && context.mounted) {
                        ScaffoldMessenger.of(
                          context,
                        ).showSnackBar(SnackBar(content: Text(state.message!)));
                      }
                    }
                  },
                ),
                e.running
                    ? PillButton(
                        label: e.userPaused ? '继续' : '暂停',
                        icon: e.userPaused ? Icons.play_arrow : Icons.pause,
                        onTap: state.pauseOrResume,
                      )
                    : PillButton(
                        label: '刷新状态',
                        icon: Icons.refresh,
                        onTap: state.refreshStatus,
                      ),
              ),
              if (e.running) ...[
                const SizedBox(height: 8),
                Text(
                  '${e.pauseCount} 次暂停 · ${e.pauseCount > 0 ? '最近 ${e.pauseRemaining().toStringAsFixed(1)}s' : '无停留'}',
                  style: const TextStyle(fontSize: 12, color: Palette.muted),
                ),
              ],
            ],
          ),
        ),
        const SectionTitle('权限与模拟位置'),
        GlassCard(
          child: Column(
            children: [
              _permissionRow(
                Icons.my_location_rounded,
                '精确定位权限',
                state.fineLocation ? '已允许' : '未允许 · 点按申请',
                state.fineLocation,
                () => NativeBridge.call('requestLocationPermission'),
              ),
              const Divider(height: 1),
              _permissionRow(
                Icons.phone_android_rounded,
                '模拟位置应用',
                state.mockAllowed ? '已选择位置模拟' : '去开发者选项选择「位置模拟」',
                state.mockAllowed,
                () => NativeBridge.call('openDeveloperSettings'),
              ),
              const Divider(height: 1),
              _permissionRow(
                Icons.layers_rounded,
                '悬浮控制窗',
                state.overlayAllowed ? '已允许' : '可选权限 · 点按设置',
                state.overlayAllowed,
                () => NativeBridge.call('openOverlaySettings'),
              ),
              const Divider(height: 1),
              _permissionRow(
                Icons.location_on_rounded,
                '系统定位服务',
                state.locationEnabled ? '已开启' : '未开启',
                state.locationEnabled,
                () => NativeBridge.call('openLocationSettings'),
              ),
            ],
          ),
        ),
        const SectionTitle('当前参数'),
        GlassCard(
          child: Column(
            children: [
              _slider(
                '速度',
                '${e.speed.toStringAsFixed(2)} 米/秒 · ${AppState.fmtPace(e.speed)}',
                e.speed,
                0.5,
                20,
                (v) {
                  e.speed = v;
                  state.saveSettings();
                  state.touch();
                },
              ),
              _slider(
                '步频',
                '${e.cadence.toStringAsFixed(0)} 步/分 · ${e.cadenceAdvice()}',
                e.cadence,
                40,
                300,
                (v) {
                  e.cadence = v;
                  state.saveSettings();
                  state.touch();
                },
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text(
                    '循环次数',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: () {
                      if (e.loopCount > 0) e.loopCount--;
                      state.saveSettings();
                      state.touch();
                    },
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  Text(
                    e.loopCount == 0 ? '无限循环' : '${e.loopCount} 次',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  IconButton(
                    onPressed: () {
                      e.loopCount++;
                      state.saveSettings();
                      state.touch();
                    },
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
              const Divider(),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('闭合路线'),
                subtitle: Text(
                  e.closedRoute ? '闭合循环（跑满圈数停止）' : '单程到终点停止',
                  style: const TextStyle(fontSize: 12, color: Palette.muted),
                ),
                value: e.closedRoute,
                onChanged: e.running
                    ? null
                    : (v) {
                        e.closedRoute = v;
                        state.saveSettings();
                        state.touch();
                      },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('定点模式'),
                subtitle: Text(
                  e.fixedMode ? '位置保持不动 · 速度/步数为 0' : '按路线模拟',
                  style: const TextStyle(fontSize: 12, color: Palette.muted),
                ),
                value: e.fixedMode,
                onChanged: e.running
                    ? null
                    : (v) {
                        e.fixedMode = v;
                        state.saveSettings();
                        state.touch();
                      },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('打卡点停顿'),
                subtitle: Text(
                  '每圈 ${e.checkpointCount} 处 · 已停 ${e.pauseCount} 次',
                  style: const TextStyle(fontSize: 12, color: Palette.muted),
                ),
                value: e.checkpointEnabled,
                onChanged: (v) {
                  e.checkpointEnabled = v;
                  state.saveSettings();
                  state.touch();
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('路线融合'),
                subtitle: const Text(
                  '过弯有转向和离心，直道更稳',
                  style: TextStyle(fontSize: 12, color: Palette.muted),
                ),
                value: e.fusionEnabled,
                onChanged: (v) {
                  e.fusionEnabled = v;
                  state.saveSettings();
                  state.touch();
                },
              ),
            ],
          ),
        ),
        const SectionTitle('输出质量'),
        GlassCard(
          child: Column(
            children: [
              _numberRow(
                '海拔',
                '${e.altitudeMeters.toStringAsFixed(0)} 米',
                '−500 ～ 10000',
                () => _editNumber(
                  context,
                  '海拔',
                  e.altitudeMeters,
                  -500,
                  10000,
                  (v) => e.altitudeMeters = v,
                ),
              ),
              _numberRow(
                '报告精度',
                '${e.accuracyMeters.toStringAsFixed(0)} 米',
                '1 ～ 100',
                () => _editNumber(
                  context,
                  '报告精度',
                  e.accuracyMeters,
                  1,
                  100,
                  (v) => e.accuracyMeters = v,
                ),
              ),
              _numberRow(
                '位置微扰',
                '${e.jitterMeters.toStringAsFixed(1)} 米',
                '0 ～ 10',
                () => _editNumber(
                  context,
                  '位置微扰',
                  e.jitterMeters,
                  0,
                  10,
                  (v) => e.jitterMeters = v,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          '实际系统位置：${state.lastReadback.isEmpty ? '—' : state.lastReadback} · 已投递 ${state.lastDelivered} 通道',
          style: const TextStyle(fontSize: 12, color: Palette.muted),
        ),
      ],
    );
  }

  Widget _metric(String label, String value, String unit) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              value,
              style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800),
            ),
            if (unit.isNotEmpty)
              Text(
                ' $unit',
                style: const TextStyle(fontSize: 11, color: Palette.muted),
              ),
          ],
        ),
        Text(label, style: const TextStyle(fontSize: 11, color: Palette.muted)),
      ],
    ),
  );

  Widget _permissionRow(
    IconData icon,
    String title,
    String sub,
    bool ok,
    VoidCallback onTap,
  ) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 22, color: ok ? Palette.ok : Palette.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  sub,
                  style: TextStyle(
                    fontSize: 12,
                    color: ok ? Palette.ok : Palette.muted,
                  ),
                ),
              ],
            ),
          ),
          Icon(
            ok ? Icons.check_circle : Icons.chevron_right,
            color: ok ? Palette.ok : Palette.muted,
            size: 20,
          ),
        ],
      ),
    ),
  );

  Widget _slider(
    String label,
    String value,
    double current,
    double min,
    double max,
    ValueChanged<double> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: const TextStyle(fontSize: 12, color: Palette.muted),
            ),
          ),
        ],
      ),
      Slider(
        value: current.clamp(min, max),
        min: min,
        max: max,
        onChanged: onChanged,
      ),
    ],
  );

  Widget _numberRow(
    String title,
    String value,
    String range,
    VoidCallback onTap,
  ) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(width: 4),
          Text(
            range,
            style: const TextStyle(fontSize: 11, color: Palette.muted),
          ),
          const Icon(Icons.chevron_right, size: 18),
        ],
      ),
    ),
  );

  Future<void> _editNumber(
    BuildContext context,
    String title,
    double current,
    double min,
    double max,
    ValueChanged<double> apply,
  ) async {
    final c = TextEditingController(
      text: current.toStringAsFixed(title == '海拔' || title == '报告精度' ? 0 : 1),
    );
    final value = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '有效范围：$min – $max',
              style: const TextStyle(fontSize: 12, color: Palette.muted),
            ),
            TextField(
              controller: c,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final v = double.tryParse(c.text);
              if (v != null && v.isFinite && v >= min && v <= max)
                Navigator.pop(ctx, v);
            },
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (value != null) {
      apply(value);
      state.saveSettings();
      state.touch();
    }
  }

  void _showHelp(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('开始使用位置模拟'),
        content: const SingleChildScrollView(
          child: Text(
            '1. 允许精确定位权限，并开启系统定位。\n'
            '2. 在开发者选项 → 选择模拟位置信息应用 → 选「位置模拟」。\n'
            '3. 路线 → 新建路线，添加至少 2 个点（≥30 米）；单点保存为定点位置。\n'
            '4. 首页设置速度、圈数后开始。悬浮窗/通知也能控制。\n\n'
            '5.0 修复：定位输出同时覆盖 gps / network / fused，并回读系统定位验证；'
            'NFC 手机模拟改为 payment 类别 HCE，并自动保持屏幕常亮。\n\n'
            '第三方应用可识别 Mock 标记并拒绝，本应用不绕过系统风控。',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}
