import 'package:flutter/material.dart';

import '../core/geo.dart';
import '../core/models.dart';
import 'ios_dialog.dart';
import 'theme.dart';

Future<Coord?> showCoordinateDialog(
  BuildContext context,
  Coord point, {
  String title = '坐标选点',
  String confirm = '添加点位',
  ValueChanged<Coord>? onLocate,
}) async {
  final draft = CoordinateDraft(point);
  final lat = TextEditingController(text: draft.latitude),
      lng = TextEditingController(text: draft.longitude);
  String? error;
  final result = await showIosDialog<Coord>(
    context,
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
          } catch (e) {
            setS(() => error = '请输入范围内的有效经纬度');
          }
        }

        return IosDialog(
          title: title,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '输入坐标系 · ${draft.system.title}',
                style: IosText.caption.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              IosSegmentedControl<CoordinateSystem>(
                values: CoordinateSystem.values,
                labels: const ['WGS-84', 'GCJ-02', 'BD-09'],
                selected: draft.system,
                onChanged: (s) {
                  try {
                    draft.switchTo(s, lat.text, lng.text);
                    lat.text = draft.latitude;
                    lng.text = draft.longitude;
                    setS(() => error = null);
                  } catch (e) {
                    setS(() => error = '请先输入有效坐标，再切换坐标系');
                  }
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: lat,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: InputDecoration(
                  labelText: '纬度（-85～85）',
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
                decoration: const InputDecoration(labelText: '经度（-180～180）'),
              ),
              const SizedBox(height: 10),
              Text(
                '切换坐标系会换算当前数值，保持同一位置。粘贴前请先选择坐标系。',
                style: IosText.caption,
              ),
              if (onLocate != null) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => submit(locateOnly: true),
                  child: const Text('仅定位地图'),
                ),
              ],
            ],
          ),
          actions: IosDialogButtons(
            confirmLabel: confirm,
            onCancel: () => Navigator.pop(ctx),
            onConfirm: submit,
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
