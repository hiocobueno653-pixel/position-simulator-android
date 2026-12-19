import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页：Prism 外观与液态玻璃主题设置（深浅主题、4 套 HCT 色彩风格、主题主色、透明度与触感反馈）。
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
      body: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final cs = context.colorScheme;
          final glass = LiquidGlassScope.of(context);
          final activeSeedName = seedColorLabel(state.seedColorValue);
          return PrismScrollBody(
            includeDockInset: false,
            children: [
              // 实时主题与液态玻璃预览卡
              Card(
                inert: true,
                radius: AppCorner.xl,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const PrismGlyphBadge(
                          glyph: AppGlyphs.palette,
                          tone: PrismGlyphTone.connection,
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
                                '${themeModeLabel(state.themeModeIndex)} · ${colorStyleLabel(state.colorStyleIndex)} · ${glass ? '液态玻璃已启用' : '纯色浮层模式'}',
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
                            color: SurfaceLevel.block.colorOf(cs),
                            shape: AppShape.full,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Center(
                                child: Text(
                                  '浮层表面',
                                  style: AppTextStyle.caption1
                                      .of(context, emphasized: true)
                                      .copyWith(color: cs.onSurface),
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
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('外观模式', style: AppTextStyle.headline.of(context)),
                        const SizedBox(height: 10),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: kSegmentedOverhang / 2,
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
                  PrismGroupedCard(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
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
                  PrismGroupedCard(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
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
                footer: '关闭透明效果后，底部导航、顶部按钮和浮层弹窗将切换为纯色材质以提升低配设备帧率或对比度。',
                items: [
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.glass,
                      tone: PrismGlyphTone.connection,
                    ),
                    title: '减少透明效果',
                    subtitle: '关闭 Liquid Glass 折射材质，改用纯色浮层',
                    trailing: Switch(
                      value: state.reduceTransparency,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        state.setReduceTransparency(v);
                      },
                    ),
                  ),
                  PrismRowCard(
                    leading: const PrismGlyphBadge(
                      glyph: AppGlyphs.haptic,
                      tone: PrismGlyphTone.settings,
                    ),
                    title: '触感反馈',
                    subtitle: '点按与切换时提供轻震动',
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
    return Tooltip(
      message: name,
      child: ElasticPress(
        child: PressRegion(
          onTap: () {
            triggerPrismHaptic(state);
            state.setSeedColorValue(colorValue);
          },
          child: SizedBox(
            width: 38,
            height: 38,
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: selected ? Border.all(color: swatch, width: 2.2) : null,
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
