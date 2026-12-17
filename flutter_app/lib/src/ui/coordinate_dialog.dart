import 'package:flutter/material.dart';

import '../core/geo.dart';
import '../core/models.dart';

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
  final result = await showDialog<Coord>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<CoordinateSystem>(
                key: ValueKey('${draft.system}:$error'),
                initialValue: draft.system,
                decoration: const InputDecoration(labelText: '输入坐标系'),
                items: CoordinateSystem.values
                    .map(
                      (s) => DropdownMenuItem(value: s, child: Text(s.title)),
                    )
                    .toList(),
                onChanged: (s) {
                  if (s == null) return;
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
              const SizedBox(height: 12),
              TextField(
                controller: lng,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: const InputDecoration(labelText: '经度（-180～180）'),
              ),
              const SizedBox(height: 12),
              const Text(
                '切换坐标系会换算当前数值，保持同一位置。粘贴前请先选择坐标系。',
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ],
          ),
        ),
        actions: [
          if (onLocate != null)
            TextButton(
              onPressed: () {
                try {
                  onLocate(draft.read(lat.text, lng.text));
                  Navigator.pop(ctx);
                } catch (e) {
                  setS(() => error = '请输入范围内的有效经纬度');
                }
              },
              child: const Text('仅定位地图'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              try {
                Navigator.pop(ctx, draft.read(lat.text, lng.text));
              } catch (e) {
                setS(() => error = '请输入范围内的有效经纬度');
              }
            },
            child: Text(confirm),
          ),
        ],
      ),
    ),
  );
  WidgetsBinding.instance.addPostFrameCallback((_) {
    lat.dispose();
    lng.dispose();
  });
  return result;
}
