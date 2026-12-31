import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import 'amap_settings_page.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'app_state_listener.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 首次使用的核心准备项是否已全部完成（精确定位、模拟位置、定位服务、高德 Key、悬浮窗权限）。
bool setupCoreReady(AppState state) =>
    state.fineLocation &&
    state.mockAllowed &&
    state.locationEnabled &&
    state.maps.ready &&
    state.overlayAllowed;

/// 首次准备必需项总数。
const int setupRequiredCount = 5;

/// 尚未完成的必需准备项标题（首页只显示一行提示，完整清单在「使用说明」抽屉里）。
List<String> pendingSetupTitles(AppState state) => [
  if (!state.fineLocation) '精确定位权限',
  if (!state.mockAllowed) '模拟位置应用',
  if (!state.locationEnabled) '系统定位服务',
  if (!state.maps.ready) '高德地图 Key',
  if (!state.overlayAllowed) '悬浮窗权限',
];

class _SetupStep {
  final Glyph glyph;
  final GlyphTone tone;
  final String title;
  final String doneText;
  final String todoText;
  final bool done;
  final bool optional;
  final VoidCallback onTap;

  const _SetupStep({
    required this.glyph,
    required this.tone,
    required this.title,
    required this.doneText,
    required this.todoText,
    required this.done,
    required this.onTap,
    this.optional = false,
  });
}

List<_SetupStep> _stepsOf(BuildContext context, AppState state) {
  // 准备项统一走这里：调用失败时在抽屉内横幅提示，不让异常冒出中断界面。
  Future<void> invoke(String method) async {
    try {
      final res = await NativeBridge.call(
        method,
        null,
        method == 'requestLocationPermission'
            ? const Duration(seconds: 20)
            : const Duration(seconds: 5),
      );
      await state.refreshStatus();
      if (!context.mounted) return;
      if (res is Map && res['granted'] == false) {
        showPrismBanner(
          context,
          res['permanentlyDenied'] == true
              ? '定位权限已被拒绝，请到系统应用详情中手动开启精确定位权限'
              : '未授予精确定位权限，可再次点按授权',
          level: BannerLevel.warning,
        );
      } else if (res == false) {
        showPrismBanner(context, '操作未完成，请重试', level: BannerLevel.warning);
      }
    } catch (e) {
      if (context.mounted) {
        showPrismBanner(
          context,
          friendlyErrorMessage(e),
          level: BannerLevel.error,
        );
      }
    }
  }

  return [
    _SetupStep(
      glyph: AppGlyphs.crosshair,
      tone: GlyphTone.connection,
      title: '精确定位权限',
      doneText: '已允许',
      todoText: '点按申请',
      done: state.fineLocation,
      onTap: () => invoke('requestLocationPermission'),
    ),
    _SetupStep(
      glyph: AppGlyphs.phone,
      tone: GlyphTone.settings,
      title: '模拟位置应用',
      doneText: '已选择',
      todoText: '去开发者选项选择「WaySpace」',
      done: state.mockAllowed,
      onTap: () => invoke('openDeveloperSettings'),
    ),
    _SetupStep(
      glyph: AppGlyphs.homePin,
      tone: GlyphTone.system,
      title: '系统定位服务',
      doneText: '已开启',
      todoText: '点按开启',
      done: state.locationEnabled,
      onTap: () => invoke('openLocationSettings'),
    ),
    _SetupStep(
      glyph: AppGlyphs.map,
      tone: GlyphTone.data,
      title: '高德地图 Key',
      doneText: '已配置',
      todoText: '填写高德 Android SDK Key',
      done: state.maps.ready,
      onTap: () => showAmapSettings(context, state.maps),
    ),
    _SetupStep(
      glyph: AppGlyphs.layers,
      tone: GlyphTone.system,
      title: '悬浮窗权限',
      doneText: '已授权',
      todoText: '点按授权',
      done: state.overlayAllowed,
      onTap: () => invoke('openOverlaySettings'),
    ),
    _SetupStep(
      glyph: AppGlyphs.nfc,
      tone: GlyphTone.connection,
      title: 'NFC（可选）',
      doneText: state.nfcOn ? 'NFC 已开启' : '设备支持 NFC',
      todoText: '未开启或无 NFC',
      done: state.hasNfc && state.nfcOn,
      optional: true,
      onTap: state.refreshStatus,
    ),
  ];
}

/// 首次使用「开始前准备」清单：进度卡 + 可点按的步骤行。
/// 任一准备项或地图 Key 变化时自动刷新。
class SetupSection extends StatelessWidget {
  final AppState state;
  const SetupSection({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([state, state.maps]),
      builder: (context, _) {
        final cs = context.colorScheme;
        final steps = _stepsOf(context, state);
        final requiredSteps = [
          for (final s in steps)
            if (!s.optional) s,
        ];
        final done = requiredSteps.where((s) => s.done).length;
        final total = requiredSteps.length;
        final allReady = done == total;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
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
                      GlyphBadge(
                        glyph: AppGlyphs.diagnostics,
                        tone: allReady ? GlyphTone.data : GlyphTone.settings,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              allReady ? '环境已就绪' : '开始前还差 ${total - done} 项',
                              style: AppTextStyle.headline.of(context),
                            ),
                            Text(
                              '按顺序完成即可开始',
                              style: AppTextStyle.caption1
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                      TonalChip(
                        label: '$done / $total',
                        color: allReady
                            ? cs.successContainer
                            : cs.warningContainer,
                        foregroundColor: allReady
                            ? cs.onSuccessContainer
                            : cs.onWarningContainer,
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ProportionBar(
                    segments: [
                      (value: done, color: cs.successFill),
                      (value: total - done, color: cs.surfaceContainerHighest),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            generateGroup([
              for (final step in steps)
                PrismRowCard(
                  leading: GlyphBadge(glyph: step.glyph, tone: step.tone),
                  title: step.title,
                  subtitle: step.done ? step.doneText : step.todoText,
                  subtitleColor: step.done ? cs.success : null,
                  trailing: step.done
                      ? const SelectionBadge(size: 20, tonal: true)
                      : step.optional
                      ? TonalChip(
                          label: '可选',
                          color: cs.surfaceContainerHighest,
                          foregroundColor: cs.onSurfaceVariant,
                        )
                      : GlyphIcon(
                          Glyphs.chevronForward,
                          size: 16,
                          color: cs.onSurfaceVariant.opacity60,
                        ),
                  onPressed: () {
                    triggerPrismHaptic(state.hapticFeedback);
                    step.onTap();
                  },
                ),
            ]),
          ],
        );
      },
    );
  }
}

/// 使用说明表单抽屉：完整操作流程 + 当前准备进度。
void showSetupGuide(
  BuildContext context,
  AppState state, {
  ValueChanged<int>? onSelectTab,
}) {
  showTallFormSheet<void>(
    context: context,
    builder: (ctx) => PrismScaffold(
      bar: buildPrismSheetBar(title: '使用说明', actions: [prismCloseButton(ctx)]),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          ctx.listInsets.margin,
          sheetBodyTopPadding(ctx),
          ctx.listInsets.margin,
          MediaQuery.paddingOf(ctx).bottom + 24,
        ),
        child: AppStateListener(
          state: state,
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!setupCoreReady(state)) ...[
                SetupSection(state: state),
                const SizedBox(height: 18),
              ],
              generateSection(
                title: '使用流程',
                atTop: true,
                last: true,
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.diagnostics,
                      tone: GlyphTone.settings,
                    ),
                    title: '1. 准备权限与高德 Key',
                    subtitle: '完成权限、高德 Key 与悬浮窗授权',
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.nfc,
                      tone: GlyphTone.connection,
                    ),
                    title: '2. 读取 NFC 标签',
                    subtitle: '在「NFC」页贴卡读取并保存',
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.layers,
                      tone: GlyphTone.data,
                    ),
                    title: '3. 开启悬浮控制窗',
                    subtitle: '开启后退出应用显示悬浮球',
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.routePath,
                      tone: GlyphTone.connection,
                    ),
                    title: '4. 点击 NFC 卡片运行',
                    subtitle: '点按卡片直达对应应用页面',
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.crosshair,
                      tone: GlyphTone.data,
                    ),
                    title: '5. 第一次点击：模拟起点',
                    subtitle: '只在起点模拟位置，不移动',
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.play,
                      tone: GlyphTone.connection,
                    ),
                    title: '6. 第二次点击：模拟路线',
                    subtitle: '再次点击开始沿路线移动',
                  ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.speed,
                      tone: GlyphTone.system,
                    ),
                    title: '7. 路线中随时切换速度',
                    subtitle: '悬浮窗 − / ＋ 或首页速度档位',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
