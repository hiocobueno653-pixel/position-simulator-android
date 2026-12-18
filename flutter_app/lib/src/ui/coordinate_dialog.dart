import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/geo.dart';
import '../core/models.dart';
import 'prism_kit.dart';

/// 精确坐标输入弹窗（纯 `prism_ui` Liquid Glass `AlertDialog` + `SegmentedControl`）。
Future<Coord?> showCoordinateDialog(BuildContext context, Coord initial) async {
  final draft = CoordinateDraft(initial);
  final lat = TextEditingController(text: draft.latitude);
  final lng = TextEditingController(text: draft.longitude);
  String? error;
  final result = await showFloatingDialog<Coord>(
    context: context,
    child: StatefulBuilder(
      builder: (ctx, setS) {
        final cs = ctx.colorScheme;
        return AlertDialog(
          title: '输入坐标',
          hasFields: true,
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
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
              },
              child: const Text('定位'),
            ),
          ],
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: kSegmentedOverhang / 2,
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
              TextField(
                controller: lat,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(
                  hintText: '纬度（例如 31.230416）',
                  errorText: error,
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: lng,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(
                  hintText: '经度（例如 121.473701）',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '选择你拿到这组坐标时所用的坐标系；地图与系统定位会自动换算。',
                style: AppTextStyle.caption1
                    .of(ctx)
                    .copyWith(color: cs.onSurfaceVariant),
              ),
            ],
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
