import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/geo.dart';
import '../core/models.dart';
import 'prism_glyphs.dart';
import 'prism_kit.dart';

/// 精确坐标输入：使用 `showFormSheet` 自适应表单抽屉（手机底部抽屉 / 宽屏居中表单），
/// 内置 WGS-84 / GCJ-02 / BD-09 原生分段切换、实时校验与底部确认栏。
Future<Coord?> showCoordinateDialog(BuildContext context, Coord initial) async {
  final draft = CoordinateDraft(initial);
  final lat = TextEditingController(text: draft.latitude);
  final lng = TextEditingController(text: draft.longitude);
  String? error;
  final result = await showFormSheet<Coord>(
    context: context,
    builder: (sheetContext) => StatefulBuilder(
      builder: (ctx, setS) {
        final cs = ctx.colorScheme;
        // 手机紧凑抽屉：底部操作栏固定在抽屉底部，正文只滚动表单内容，
        // 避免小屏 + 大字号时「取消 / 定位」被挤出可视区域而无法点按。
        final compact = ViewScope.isMobileOf(ctx);
        void submit() {
          try {
            Navigator.of(ctx).pop(draft.read(lat.text, lng.text));
          } catch (e) {
            setS(
              () => error = e.toString().replaceFirst(
                'Invalid argument(s): ',
                '',
              ),
            );
          }
        }

        Widget actionsRow() => Row(
          spacing: 10,
          children: [
            Expanded(
              child: PrismActionButton(
                label: '取消',
                height: 46,
                backgroundColor: cs.surfaceContainerHigh,
                foregroundColor: cs.onSurface,
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
            Expanded(
              flex: 2,
              child: PrismActionButton(
                label: '定位',
                height: 46,
                glyph: AppGlyphs.compass,
                onPressed: submit,
              ),
            ),
          ],
        );

        return PrismScaffold(
          bar: buildPrismSheetBar(
            title: '输入坐标',
            actions: [prismCloseButton(ctx)],
          ),
          footActions: compact
              ? Padding(
                  padding: EdgeInsets.fromLTRB(
                    ctx.listInsets.margin,
                    10,
                    ctx.listInsets.margin,
                    MediaQuery.paddingOf(ctx).bottom + 12,
                  ),
                  child: actionsRow(),
                )
              : null,
          // 用随内容收缩的 SingleChildScrollView，而不是撑满可用高度的 ListView，
          // 让 fitsContent 的表单抽屉贴合内容高度（不再出现大片底部留白）；
          // 顶部使用 sheetBodyTopPadding 为悬浮工具栏留出空间，避免「坐标系」被遮挡。
          body: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              ctx.listInsets.margin,
              sheetBodyTopPadding(ctx),
              ctx.listInsets.margin,
              compact ? 12 : MediaQuery.paddingOf(ctx).bottom + 20,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '坐标系',
                  style: AppTextStyle.caption1
                      .of(ctx, emphasized: true)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: segmentedControlOverhangY / 2,
                  ),
                  child: SegmentedControl<CoordinateSystem>(
                    segments: const [
                      (CoordinateSystem.wgs84, 'WGS-84'),
                      (CoordinateSystem.gcj02, 'GCJ-02'),
                      (CoordinateSystem.bd09, 'BD-09'),
                    ],
                    value: draft.system,
                    onChanged: (next) => setS(() {
                      try {
                        draft.switchTo(next, lat.text, lng.text);
                        lat.text = draft.latitude;
                        lng.text = draft.longitude;
                        error = null;
                      } catch (e) {
                        error = e.toString().replaceFirst(
                          'Invalid argument(s): ',
                          '',
                        );
                      }
                    }),
                  ),
                ),
                const SizedBox(height: 12),
                FilledInputTheme(
                  child: TextField(
                    controller: lat,
                    // 横屏/短屏下自动弹出键盘会把表单压到几乎不可见：仅在高度充足时自动聚焦。
                    autofocus: MediaQuery.sizeOf(ctx).height >= 480,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    decoration: InputDecoration(
                      hintText: '纬度（例如 31.230416）',
                      errorText: error,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                FilledInputTheme(
                  child: TextField(
                    controller: lng,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    decoration: const InputDecoration(
                      hintText: '经度（例如 121.473701）',
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '选择你拿到这组坐标时所用的坐标系；地图显示与系统定位会自动换算。',
                  style: AppTextStyle.caption1
                      .of(ctx)
                      .copyWith(color: cs.onSurfaceVariant),
                ),
                if (!compact) ...[const SizedBox(height: 18), actionsRow()],
              ],
            ),
          ),
        );
      },
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    lat.dispose();
    lng.dispose();
  });
  return result;
}
