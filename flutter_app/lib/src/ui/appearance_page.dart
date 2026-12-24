import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 二级页「主题」：实时预览、主题模式、纯黑模式、主题色彩（含自定义颜色）、配色风格、
/// 底栏样式、选项卡动画、液态玻璃、文本缩放与触感反馈。
class AppearancePage extends StatelessWidget {
  final AppState state;
  const AppearancePage({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return PrismScaffold(
      bar: buildPrismBar(
        title: '主题',
        rootPage: false,
        leading: prismBackButton(context),
      ),
      body: AppStateListener(
        state: state,
        builder: (context) {
          final cs = context.colorScheme;
          return PrismScrollBody(
            includeDockInset: false,
            children: [
              _PreviewCard(state: state),
              generateSection(
                title: '主题模式',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      14,
                      context.listInsets.trailing,
                      14,
                    ),
                    child: SegmentedControl<int>(
                      segments: const [(0, '自动'), (1, '浅色'), (2, '深色')],
                      value: state.themeModeIndex,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        state.setThemeModeIndex(v);
                      },
                    ),
                  ),
                ],
              ),
              generateSection(
                title: '纯黑模式',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      14,
                      context.listInsets.trailing,
                      14,
                    ),
                    child: SegmentedControl<int>(
                      segments: const [(0, '标准'), (1, '纯黑')],
                      value: state.pureBlackDark ? 1 : 0,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        state.setPureBlackDark(v == 1);
                      },
                    ),
                  ),
                ],
              ),
              generateSection(
                title: '主题色彩',
                actions: [
                  IconButtonData(
                    glyph: AppGlyphs.refresh,
                    tooltip: '恢复默认颜色',
                    onPressed: () {
                      triggerPrismHaptic(state);
                      state.setSeedColorValue(0xFF007AFF);
                    },
                  ),
                ],
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      14,
                      context.listInsets.leading,
                      14,
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        for (final preset in kPrismSeedColors)
                          _Swatch(
                            color: Color(preset.color),
                            selected: state.seedColorValue == preset.color,
                            onTap: () {
                              triggerPrismHaptic(state);
                              state.setSeedColorValue(preset.color);
                            },
                          ),
                        _CustomSwatch(state: state),
                      ],
                    ),
                  ),
                  PrismPickRow(
                    title: '配色风格',
                    value: colorStyleLabel(state.colorStyleIndex),
                    options: const ['鲜明', '浸染', '柔和', '纯净'],
                    current: state.colorStyleIndex,
                    onPick: (i) {
                      triggerPrismHaptic(state);
                      state.setColorStyleIndex(i);
                    },
                  ),
                ],
              ),
              generateSection(
                title: '底栏',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      14,
                      context.listInsets.trailing,
                      14,
                    ),
                    child: SegmentedControl<int>(
                      segments: const [(0, '悬浮'), (1, '固定')],
                      value: state.fixedNavBar ? 1 : 0,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        state.setFixedNavBar(v == 1);
                      },
                    ),
                  ),
                ],
              ),
              generateSection(
                title: '选项卡动画',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      14,
                      context.listInsets.trailing,
                      14,
                    ),
                    child: SegmentedControl<int>(
                      segments: const [(0, '淡入'), (1, '滑动')],
                      value: state.tabTransitionIndex,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        state.setTabTransitionIndex(v);
                      },
                    ),
                  ),
                ],
              ),
              generateSection(
                title: '液态玻璃',
                items: [
                  PrismGroupedCard(
                    padding: EdgeInsets.fromLTRB(
                      context.listInsets.leading,
                      14,
                      context.listInsets.trailing,
                      14,
                    ),
                    child: SegmentedControl<int>(
                      segments: const [(0, '无'), (1, '标准'), (2, '极致')],
                      value: state.glassLevel,
                      onChanged: (v) {
                        triggerPrismHaptic(state);
                        state.setGlassLevel(v);
                      },
                    ),
                  ),
                ],
              ),
              generateSection(
                title: '文本缩放',
                items: [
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
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: segmentedControlOverhangY / 2,
                          ),
                          child: SegmentedControl<int>(
                            segments: const [(0, '跟随系统'), (1, '自定义')],
                            value: state.textScaleMode,
                            onChanged: (v) {
                              triggerPrismHaptic(state);
                              state.setTextScaleMode(v);
                            },
                          ),
                        ),
                        if (state.textScaleMode == 1) ...[
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text(
                                'Aa',
                                style: AppTextStyle.title3
                                    .of(context, emphasized: true)
                                    .copyWith(color: cs.onSurface),
                              ),
                              const Spacer(),
                              TonalChip(
                                label:
                                    '${(state.textScaleValue * 100).round()}%',
                                color: cs.surfaceContainerHighest,
                                foregroundColor: cs.onSurfaceVariant,
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '应用内的文字将以这个大小显示',
                            style: AppTextStyle.caption1
                                .of(context)
                                .copyWith(color: cs.onSurfaceVariant),
                          ),
                          const SizedBox(height: 8),
                          Slider(
                            value: state.textScaleValue.clamp(0.8, 1.4),
                            min: 0.8,
                            max: 1.4,
                            label: '${(state.textScaleValue * 100).round()}%',
                            onChanged: (v) => state.setTextScaleValue(v),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('A', style: AppTextStyle.caption2.of(context)),
                              Text('A', style: AppTextStyle.title3.of(context)),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              generateSection(
                title: '交互',
                last: true,
                items: [
                  PrismRowCard(
                    leading: const GlyphBadge(
                      glyph: AppGlyphs.haptic,
                      tone: GlyphTone.settings,
                    ),
                    title: '触感反馈',
                    subtitle: '切换标签与主操作时的细腻震动',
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

}

/// 顶部实时预览卡：迷你界面骨架 + 字体 / 配色风格 / 底栏 / 文本缩放标签。
class _PreviewCard extends StatelessWidget {
  final AppState state;
  const _PreviewCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final scalePct = state.textScaleMode == 1
        ? '${(state.textScaleValue * 100).round()}%'
        : '100%';
    return Card(
      inert: true,
      radius: AppCorner.xl,
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          _MiniPreview(color: cs.primary, surface: cs.surface, dark: false),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      'Aa',
                      style: AppTextStyle.title2
                          .of(context, emphasized: true)
                          .copyWith(color: cs.onSurface),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '默认',
                      style: AppTextStyle.caption1
                          .of(context)
                          .copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _PreviewChip(
                      leading: Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: cs.primary,
                        ),
                      ),
                      label: colorStyleLabel(state.colorStyleIndex),
                    ),
                    _PreviewChip(
                      leading: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < 3; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 2),
                              child: Container(
                                width: 4,
                                height: 4,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: i == 0 ? cs.primary : cs.outlineVariant,
                                ),
                              ),
                            ),
                        ],
                      ),
                      label: state.fixedNavBar ? '固定' : '悬浮',
                    ),
                    _PreviewChip(
                      leading: Text(
                        'Tt',
                        style: AppTextStyle.caption2
                            .of(context, emphasized: true)
                            .copyWith(color: cs.onSurface),
                      ),
                      label: scalePct,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewChip extends StatelessWidget {
  final Widget leading;
  final String label;
  const _PreviewChip({required this.leading, required this.label});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: ShapeDecoration(color: cs.surfaceContainerHigh, shape: AppShape.full),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          leading,
          const SizedBox(width: 6),
          Text(
            label,
            style: AppTextStyle.caption1
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurface),
          ),
        ],
      ),
    );
  }
}

/// 迷你界面骨架预览（模仿 FlClash 主题页的缩略图）。
class _MiniPreview extends StatelessWidget {
  final Color color;
  final Color surface;
  final bool dark;
  const _MiniPreview({
    required this.color,
    required this.surface,
    required this.dark,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final bg = dark ? const Color(0xFF1C1C1E) : const Color(0xFFF4F6FA);
    final card = dark ? const Color(0xFF2C2C2E) : const Color(0xFFFFFFFF);
    final line = dark ? const Color(0xFF48484A) : const Color(0xFFD8DCE4);
    Widget bar(double w, double h, Color c) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(h / 2)),
    );
    return Container(
      width: 86,
      height: 122,
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              bar(26, 5, line),
              const Spacer(),
              Container(
                width: 9,
                height: 9,
                decoration: BoxDecoration(color: line, shape: BoxShape.circle),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      bar(30, 4, line),
                      const SizedBox(height: 4),
                      bar(22, 4, line.withValues(alpha: 0.6)),
                    ],
                  ),
                ),
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.18),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(child: bar(double.infinity, 22, card)),
              const SizedBox(width: 5),
              Expanded(child: bar(double.infinity, 22, card)),
            ],
          ),
          const Spacer(),
          Container(
            height: 18,
            decoration: BoxDecoration(
              color: card,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                Container(
                  width: 12,
                  height: 5,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: line,
                    shape: BoxShape.circle,
                  ),
                ),
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: line,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 主题色圆点：选中显示外环与白色对勾。
class _Swatch extends StatelessWidget {
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final bool badge;
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
    this.badge = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final lum = color.computeLuminance();
    final checkColor = lum > 0.6 ? Colors.black : Colors.white;
    return Semantics(
      button: true,
      selected: selected,
      label: '主题色 #${_hexOf(color)}',
      child: ElasticPress(
        child: PressRegion(
          shape: AppShape.circle,
          onTap: onTap,
          child: SizedBox.square(
            dimension: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedContainer(
                  duration: context.motionDuration(
                    const Duration(milliseconds: 220),
                  ),
                  curve: Curves.easeOutCubic,
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected ? cs.primary : Colors.transparent,
                      width: 2.2,
                    ),
                  ),
                ),
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: color,
                    border: Border.all(
                      color: cs.onSurface.withValues(alpha: 0.10),
                      width: 0.8,
                    ),
                  ),
                  child: selected
                      ? Center(
                          child: GlyphIcon(
                            Glyphs.check,
                            size: 16,
                            color: checkColor,
                          ),
                        )
                      : null,
                ),
                if (badge)
                  Positioned(
                    right: 3,
                    bottom: 3,
                    child: Container(
                      width: 16,
                      height: 16,
                      decoration: BoxDecoration(
                        color: cs.surface,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: cs.outlineVariant.withValues(alpha: 0.6),
                        ),
                      ),
                      child: Center(
                        child: GlyphIcon(
                          AppGlyphs.edit,
                          size: 9,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 自定义颜色入口（+ 或当前自定义色），点击打开自定义颜色抽屉。
class _CustomSwatch extends StatelessWidget {
  final AppState state;
  const _CustomSwatch({required this.state});

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final isCustom = !kPrismSeedColors.any((p) => p.color == state.seedColorValue);
    if (isCustom) {
      return _Swatch(
        color: Color(state.seedColorValue),
        selected: true,
        badge: true,
        onTap: () => showCustomColorSheet(context, state),
      );
    }
    return Semantics(
      button: true,
      label: '自定义颜色',
      child: ElasticPress(
        child: PressRegion(
          shape: AppShape.circle,
          onTap: () => showCustomColorSheet(context, state),
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              shape: BoxShape.circle,
              border: Border.all(
                color: cs.outlineVariant.withValues(alpha: 0.5),
              ),
            ),
            child: Center(
              child: GlyphIcon(AppGlyphs.add, size: 18, color: cs.onSurfaceVariant),
            ),
          ),
        ),
      ),
    );
  }
}

String _hexOf(Color color) {
  int ch(double v) => (v * 255).round().clamp(0, 255);
  return '${ch(color.r).toRadixString(16).padLeft(2, '0')}'
          '${ch(color.g).toRadixString(16).padLeft(2, '0')}'
          '${ch(color.b).toRadixString(16).padLeft(2, '0')}'
      .toUpperCase();
}

int _argbOf(Color color) {
  int ch(double v) => (v * 255).round().clamp(0, 255);
  return 0xFF000000 | (ch(color.r) << 16) | (ch(color.g) << 8) | ch(color.b);
}

/// 自定义颜色抽屉：网格 / 光谱 / HSL 滑块三种取色方式，顶部实时预览与十六进制值。
Future<void> showCustomColorSheet(BuildContext context, AppState state) {
  return showTallFormSheet<void>(
    context: context,
    detents: const [0.68, 0.92],
    builder: (_) => _CustomColorSheet(state: state),
  );
}

class _CustomColorSheet extends StatefulWidget {
  final AppState state;
  const _CustomColorSheet({required this.state});

  @override
  State<_CustomColorSheet> createState() => _CustomColorSheetState();
}

class _CustomColorSheetState extends State<_CustomColorSheet> {
  late HSVColor _hsv;
  int _mode = 2; // 0 网格 / 1 光谱 / 2 滑块

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(Color(widget.state.seedColorValue));
  }

  void _pick(HSVColor hsv) {
    setState(
      () => _hsv = HSVColor.fromAHSV(
        1,
        (hsv.hue % 360 + 360) % 360,
        hsv.saturation.clamp(0.0, 1.0),
        hsv.value.clamp(0.0, 1.0),
      ),
    );
  }

  void _apply() {
    triggerPrismHaptic(widget.state);
    widget.state.setSeedColorValue(_argbOf(_hsv.toColor()));
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final color = _hsv.toColor();
    return PrismScaffold(
      bar: buildPrismSheetBar(
        title: '自定义颜色',
        leading: AppBarActionButton(
          data: IconButtonData(
            glyph: Glyphs.close,
            tooltip: '取消',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ),
        actions: [
          AppBarActionButton(
            data: IconButtonData(
              glyph: Glyphs.check,
              tooltip: '确定',
              onPressed: _apply,
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          context.listInsets.margin,
          sheetBodyTopPadding(context),
          context.listInsets.margin,
          MediaQuery.paddingOf(context).bottom + 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              inert: true,
              radius: AppCorner.xl,
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  _MiniPreview(
                    color: color,
                    surface: Colors.white,
                    dark: false,
                  ),
                  const SizedBox(width: 10),
                  _MiniPreview(
                    color: color,
                    surface: const Color(0xFF2C2C2E),
                    dark: true,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 14,
                        horizontal: 8,
                      ),
                      decoration: ShapeDecoration(
                        color: cs.surfaceContainerHigh,
                        shape: AppShape.full,
                      ),
                      child: Center(
                        child: Text(
                          '#${_hexOf(color)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyle.headline
                              .of(context, emphasized: true)
                              .copyWith(color: cs.onSurface),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SegmentedControl<int>(
              segments: const [(0, '网格'), (1, '光谱'), (2, '滑块')],
              value: _mode,
              onChanged: (v) {
                triggerPrismHaptic(widget.state);
                setState(() => _mode = v);
              },
            ),
            const SizedBox(height: 14),
            if (_mode == 0)
              _ColorGrid(hsv: _hsv, onPick: _pick)
            else if (_mode == 1)
              _SpectrumPad(hsv: _hsv, onPick: _pick)
            else
              _HslSliders(hsv: _hsv, onChanged: _pick),
          ],
        ),
      ),
    );
  }
}

/// 网格取色：首行灰阶 + 下方 12 色相 × 9 明度阶梯。
class _ColorGrid extends StatelessWidget {
  final HSVColor hsv;
  final ValueChanged<HSVColor> onPick;
  const _ColorGrid({required this.hsv, required this.onPick});

  static const _cols = 12;
  static const _rows = 10;

  Color _cellColor(int r, int c) {
    if (r == 0) {
      final v = 1.0 - c / (_cols - 1);
      return HSVColor.fromAHSV(1, 0, 0, v).toColor();
    }
    final hue = (c * 360.0 / _cols) % 360.0;
    final t = (r - 1) / (_rows - 2); // 0 顶部浓烈 → 1 底部柔和
    final s = 1.0 - 0.78 * t;
    final v = 1.0 - 0.30 * (1 - t) * (1 - t);
    return HSVColor.fromAHSV(1, hue, s, v).toColor();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 3.0;
        final cell = (constraints.maxWidth - gap * (_cols - 1)) / _cols;
        return ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: Column(
            children: [
              for (var r = 0; r < _rows; r++)
                Padding(
                  padding: EdgeInsets.only(bottom: r == _rows - 1 ? 0 : gap),
                  child: Row(
                    children: [
                      for (var c = 0; c < _cols; c++)
                        Padding(
                          padding: EdgeInsets.only(
                            right: c == _cols - 1 ? 0 : gap,
                          ),
                          child: GestureDetector(
                            onTap: () => onPick(
                              HSVColor.fromColor(_cellColor(r, c)),
                            ),
                            child: Container(
                              width: cell,
                              height: cell,
                              color: _cellColor(r, c),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// 二维光谱取色：横向色相，纵向从白到鲜艳到黑。
class _SpectrumPad extends StatelessWidget {
  final HSVColor hsv;
  final ValueChanged<HSVColor> onPick;
  const _SpectrumPad({required this.hsv, required this.onPick});

  void _handle(Offset local, Size size) {
    final x = (local.dx / size.width).clamp(0.0, 1.0);
    final y = (local.dy / size.height).clamp(0.0, 1.0);
    final hue = x * 360.0;
    if (y <= 0.5) {
      onPick(HSVColor.fromAHSV(1, hue, y * 2.0, 1));
    } else {
      onPick(HSVColor.fromAHSV(1, hue, 1, 1 - (y - 0.5) * 2.0));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hueX = (hsv.hue % 360) / 360.0;
    final double hueY = hsv.saturation <= 0.0
        ? 0.0
        : (hsv.value >= 0.999
              ? hsv.saturation / 2.0
              : 0.5 + (1 - hsv.value) / 2.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: AspectRatio(
        aspectRatio: 1,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanDown: (d) => _handle(d.localPosition, size),
              onPanUpdate: (d) => _handle(d.localPosition, size),
              child: CustomPaint(
                painter: _SpectrumPainter(hueX, hueY),
                size: size,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _SpectrumPainter extends CustomPainter {
  final double hueX;
  final double hueY;
  const _SpectrumPainter(this.hueX, this.hueY);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    const hues = <Color>[
      Color(0xFFFF0000),
      Color(0xFFFFFF00),
      Color(0xFF00FF00),
      Color(0xFF00FFFF),
      Color(0xFF0000FF),
      Color(0xFFFF00FF),
      Color(0xFFFF0000),
    ];
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(colors: hues).createShader(rect),
    );
    final top = Rect.fromLTWH(0, 0, size.width, size.height * 0.5);
    canvas.drawRect(
      top,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
        ).createShader(top),
    );
    final bottom = Rect.fromLTWH(0, size.height * 0.5, size.width, size.height * 0.5);
    canvas.drawRect(
      bottom,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Color(0xFF000000)],
        ).createShader(bottom),
    );
    final center = Offset(hueX * size.width, hueY * size.height);
    canvas.drawCircle(
      center,
      13,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = const Color(0xFFFFFFFF),
    );
    canvas.drawCircle(
      center,
      12.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x33000000),
    );
  }

  @override
  bool shouldRepaint(covariant _SpectrumPainter oldDelegate) =>
      oldDelegate.hueX != hueX || oldDelegate.hueY != hueY;
}

/// HSL 三滑杆：色相 / 饱和度 / 亮度，滑轨为对应渐变。
class _HslSliders extends StatelessWidget {
  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;
  const _HslSliders({required this.hsv, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = [
      for (var i = 0; i <= 6; i++)
        HSVColor.fromAHSV(1, (i * 360 / 6) % 360, 1, 1).toColor(),
    ];
    return Card(
      inert: true,
      radius: AppCorner.xl,
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        children: [
          _GradientSlider(
            label: '色相',
            valueText: '${hsv.hue.round()}°',
            colors: colors,
            thumbColor: hsv.toColor(),
            value: hsv.hue / 360.0,
            onChanged: (t) =>
                onChanged(HSVColor.fromAHSV(1, t * 360.0, hsv.saturation, hsv.value)),
          ),
          const SizedBox(height: 10),
          _GradientSlider(
            label: '饱和度',
            valueText: '${(hsv.saturation * 100).round()}%',
            thumbColor: hsv.toColor(),
            colors: [
              const Color(0xFFFFFFFF),
              HSVColor.fromAHSV(1, hsv.hue, 1, hsv.value).toColor(),
            ],
            value: hsv.saturation,
            onChanged: (t) =>
                onChanged(HSVColor.fromAHSV(1, hsv.hue, t, hsv.value)),
          ),
          const SizedBox(height: 10),
          _GradientSlider(
            label: '亮度',
            valueText: '${(hsv.value * 100).round()}%',
            thumbColor: hsv.toColor(),
            colors: [
              const Color(0xFF000000),
              HSVColor.fromAHSV(1, hsv.hue, hsv.saturation, 1).toColor(),
            ],
            value: hsv.value,
            onChanged: (t) =>
                onChanged(HSVColor.fromAHSV(1, hsv.hue, hsv.saturation, t)),
          ),
        ],
      ),
    );
  }
}

class _GradientSlider extends StatelessWidget {
  final String label;
  final String valueText;
  final List<Color> colors;
  final Color thumbColor;
  final double value;
  final ValueChanged<double> onChanged;

  const _GradientSlider({
    required this.label,
    required this.valueText,
    required this.colors,
    required this.thumbColor,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(label, style: AppTextStyle.headline.of(context)),
            const Spacer(),
            Text(
              valueText,
              style: AppTextStyle.footnote
                  .of(context)
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
        const SizedBox(height: 4),
        LayoutBuilder(
          builder: (context, constraints) {
            const thumb = 22.0;
            final width = constraints.maxWidth;
            final t = value.clamp(0.0, 1.0);
            final left = t * (width - thumb);
            void update(double dx) => onChanged(
              ((dx - thumb / 2) / (width - thumb)).clamp(0.0, 1.0),
            );
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanDown: (d) => update(d.localPosition.dx),
              onPanUpdate: (d) => update(d.localPosition.dx),
              child: SizedBox(
                height: 38,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    Container(
                      height: 22,
                      decoration: ShapeDecoration(
                        shape: AppShape.full,
                        gradient: LinearGradient(colors: colors),
                      ),
                    ),
                    Positioned(
                      left: left,
                      child: Container(
                        width: thumb,
                        height: thumb,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: thumbColor,
                          border: Border.all(
                            color: const Color(0xFFFFFFFF),
                            width: 2.5,
                          ),
                          boxShadow: const [
                            BoxShadow(
                              color: Color(0x33000000),
                              blurRadius: 6,
                              offset: Offset(0, 2),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

/// 由渐变两端/当前位置取滑块颜色（色相轨取原色，饱和与亮度轨取白色）。
Color hsvThumb(List<Color> colors, double t) =>
    colors.length > 2 ? colors[(t * (colors.length - 1)).round().clamp(0, colors.length - 1)] : const Color(0xFFFFFFFF);
