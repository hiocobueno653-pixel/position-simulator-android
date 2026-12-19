import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页：Prism 外观与液态玻璃主题工作室（明暗模式、纯黑 OLED、4 套 HCT 色彩风格、8 款主色与玻璃精度）。
class AppearancePage extends StatelessWidget {
  final AppState state;
  const AppearancePage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '外观与主题',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final cs = context.colorScheme;
          final glass = LiquidGlassScope.of(context);
          final activeSeedName = seedColorLabel(state.seedColorValue);
          final glassDesc = !glass
              ? '纯色浮层模式'
              : (state.ultraGlass ? '超精细液态玻璃' : '标准液态玻璃');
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
                        const GlyphBadge(
                          glyph: AppGlyphs.palette,
                          tone: GlyphTone.connection,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '实时预览 · $activeSeedName',
                                style: AppTextStyle.headline.of(context),
                              ),
                              Text(
                                '${themeModeLabel(state.themeModeIndex)} · ${colorStyleLabel(state.colorStyleIndex)} · $glassDesc',
                                style: AppTextStyle.caption1
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        TonalChip(
                          label: colorStyleLabel(state.colorStyleIndex),
                          color: cs.primaryContainer,
                          foregroundColor: cs.onPrimaryContainer,
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Surface(
                      color: SurfaceLevel.block.colorOf(cs),
                      shape: AppShape.lg,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const GlyphBadge(
                              glyph: AppGlyphs.homePin,
                              tone: GlyphTone.connection,
                            ),
                            const GlyphBadge(
                              glyph: AppGlyphs.routePath,
                              tone: GlyphTone.data,
                            ),
                            const GlyphBadge(
                              glyph: AppGlyphs.sensors,
                              tone: GlyphTone.settings,
                            ),
                            const GlyphBadge(
                              glyph: AppGlyphs.diagnostics,
                              tone: GlyphTone.system,
                            ),
                            PrismGlassPill(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              child: Text(
                                glass ? 'Liquid Glass' : 'Solid',
                                style: AppTextStyle.caption2
                                    .of(context, emphasized: true)
                                    .copyWith(color: cs.onSurface),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      spacing: 8,
                      children: [
                        Expanded(
                          child: Surface(
                            color: cs.primary,
                            shape: AppShape.full,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Center(
                                child: Text(
                                  '主色调',
                                  style: AppTextStyle.caption1
                                      .of(context, emphasized: true)
                                      .copyWith(color: cs.onPrimary),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Surface(
                            color: cs.primaryContainer,
                            shape: AppShape.full,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Center(
                                child: Text(
                                  '容器色',
                                  style: AppTextStyle.caption1
                                      .of(context, emphasized: true)
                                      .copyWith(color: cs.onPrimaryContainer),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Expanded(
                          child: Surface(
                            color: cs.successFill,
                            shape: AppShape.full,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Center(
                                child: Text(
                                  '状态色',
                                  style: AppTextStyle.caption1
                                      .of(context, emphasized: true)
                                      .copyWith(color: cs.onSuccessFill),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              generateSection(
                title: '色彩与明暗',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      12,
                      context.listInsets.leading,
                      12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('外观模式', style: AppTextStyle.headline.of(context)),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: segmentedControlOverhangY / 2,
                          ),
                          child: SegmentedControl<int>(
                            segments: const [(0, '跟随系统'), (1, '浅色'), (2, '深色')],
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
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.moon,
                      tone: GlyphTone.system,
                    ),
                    title: '纯黑深色背景',
                    subtitle: '在深色模式下启用 OLED 纯黑底色以提升对比度',
                    trailing: Switch(
                      value: state.pureBlackDark,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        state.setPureBlackDark(v);
                      },
                    ),
                  ),
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      12,
                      context.listInsets.leading,
                      12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('色彩风格', style: AppTextStyle.headline.of(context)),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: segmentedControlOverhangY / 2,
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
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      12,
                      context.listInsets.leading,
                      14,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Text(
                              '主题主色',
                              style: AppTextStyle.headline.of(context),
                            ),
                            const Spacer(),
                            Text(
                              activeSeedName,
                              style: AppTextStyle.footnote
                                  .of(context)
                                  .copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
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
                ],
              ),
              generateSection(
                title: '材质与交互',
                last: true,
                footer: '关闭「减少透明效果」时，底部导航栏、顶栏胶囊、分段滑块、弹窗与悬浮窗将启用 Prism UI 实时 GLSL 液态玻璃折射。',
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.glass,
                      tone: GlyphTone.connection,
                    ),
                    title: '减少透明效果',
                    subtitle: '关闭实时液态玻璃折射，改用高对比纯色浮层表面',
                    trailing: Switch(
                      value: state.reduceTransparency,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        state.setReduceTransparency(v);
                      },
                    ),
                  ),
                  if (!state.reduceTransparency)
                    PrismGroupedCard(
                      padding: EdgeInsets.fromLTRB(
                        context.listInsets.leading,
                        12,
                        context.listInsets.leading,
                        12,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Text(
                                '玻璃渲染精度',
                                style: AppTextStyle.headline.of(context),
                              ),
                              const Spacer(),
                              Text(
                                state.ultraGlass ? '超精细' : '标准',
                                style: AppTextStyle.footnote
                                    .of(context)
                                    .copyWith(color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: segmentedControlOverhangY / 2,
                            ),
                            child: SegmentedControl<bool>(
                              segments: const [(false, '标准'), (true, '超精细')],
                              value: state.ultraGlass,
                              onChanged: (v) {
                                triggerPrismHaptic(state);
                                state.setUltraGlass(v);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.haptic,
                      tone: GlyphTone.settings,
                    ),
                    title: '触感反馈',
                    subtitle: '切换标签、选择预设、按压主操作按钮时触发细腻震动',
                    trailing: Switch(
                      value: state.hapticFeedback,
                      onChanged: (v) {
                        state.setHapticFeedback(v);
                        if (v) triggerPrismHaptic(state);
                      },
                    ),
                  ),
                ],
              ),
            ],
          );
        },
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
    return Semantics(
      button: true,
      selected: selected,
      label: '主题色 $name',
      child: ElasticPress(
        child: PressRegion(
          shape: AppShape.circle,
          onTap: () {
            triggerPrismHaptic(state);
            state.setSeedColorValue(colorValue);
          },
          child: Tooltip(
            message: name,
            child: AnimatedContainer(
              duration: context.motionDuration(
                const Duration(milliseconds: 220),
              ),
              curve: Easing.standard,
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? swatch : Colors.transparent,
                  width: 2.4,
                ),
              ),
              child: Padding(
                padding: EdgeInsets.all(selected ? 3.5 : 2.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: swatch,
                    border: Border.all(
                      color: cs.onSurface.withValues(alpha: 0.12),
                      width: 0.8,
                    ),
                  ),
                  child: selected
                      ? const Center(
                          child: GlyphIcon(
                            Glyphs.check,
                            size: 15,
                            color: Colors.white,
                          ),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
