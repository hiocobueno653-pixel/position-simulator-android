import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/geo.dart';
import '../core/models.dart';
import 'theme.dart';

Future<Coord?> showCoordinateDialog(
  BuildContext context,
  Coord point, {
  String title = '坐标选点',
  String confirm = '添加点位',
  ValueChanged<Coord>? onLocate,
}) async {
  final draft = CoordinateDraft(point);
  final lat = TextEditingController(text: draft.latitude);
  final lng = TextEditingController(text: draft.longitude);
  String? error;
  final result = await showCupertinoDialog<Coord>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        void submit({bool locateOnly = false}) {
          try {
            final value = draft.read(lat.text, lng.text);
            if (locateOnly) {
              onLocate?.call(value);
              Navigator.pop(ctx);
            } else {
              Navigator.pop(ctx, value);
            }
          } catch (_) {
            setS(() => error = '请输入范围内的有效经纬度');
          }
        }

        return CupertinoAlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '输入坐标系 · ${draft.system.title}',
                style: IosText.caption.copyWith(
                  fontWeight: FontWeight.w600,
                  color: Palette.ink,
                ),
              ),
              const SizedBox(height: 6),
              CupertinoSlidingSegmentedControl<CoordinateSystem>(
                groupValue: draft.system,
                backgroundColor: Palette.fill,
                thumbColor: Colors.white,
                padding: const EdgeInsets.all(2),
                children: {
                  for (final s in CoordinateSystem.values)
                    s: Text(
                      s == CoordinateSystem.wgs84
                          ? 'WGS-84'
                          : s == CoordinateSystem.gcj02
                          ? 'GCJ-02'
                          : 'BD-09',
                      maxLines: 1,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                },
                onValueChanged: (s) {
                  if (s == null) return;
                  try {
                    draft.switchTo(s, lat.text, lng.text);
                    lat.text = draft.latitude;
                    lng.text = draft.longitude;
                    setS(() => error = null);
                  } catch (_) {
                    setS(() => error = '请先输入有效坐标，再切换坐标系');
                  }
                },
              ),
              const SizedBox(height: 10),
              CupertinoTextField(
                controller: lat,
                placeholder: '纬度（-85～85）',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: error == null ? Palette.separator : Palette.error,
                    width: 0.5,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              CupertinoTextField(
                controller: lng,
                placeholder: '经度（-180～180）',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Palette.separator, width: 0.5),
                ),
              ),
              if (error != null) ...[
                const SizedBox(height: 6),
                Text(
                  error!,
                  style: IosText.caption.copyWith(color: Palette.error),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                '切换坐标系会换算当前数值，保持同一位置。粘贴前请先选择坐标系。',
                style: IosText.caption,
              ),
            ],
          ),
          actions: [
            if (onLocate != null)
              CupertinoDialogAction(
                onPressed: () => submit(locateOnly: true),
                child: const Text('仅定位地图'),
              ),
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: submit,
              child: Text(confirm),
            ),
          ],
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
