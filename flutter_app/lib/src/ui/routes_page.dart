import 'package:flutter/material.dart';

import '../core/geo.dart';
import '../core/models.dart';
import '../state/app_state.dart';
import 'map_editor_page.dart';
import 'theme.dart';

class RoutesPage extends StatefulWidget {
  final AppState state;
  const RoutesPage({super.key, required this.state});

  @override
  State<RoutesPage> createState() => _RoutesPageState();
}

class _RoutesPageState extends State<RoutesPage> {
  AppState get state => widget.state;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                '路线',
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              onPressed: () => _newMap(context),
            ),
          ],
        ),
        const Text(
          '在地图上选点，保存为可重复使用的路线；单个点保存为定点位置。',
          style: TextStyle(fontSize: 12, color: Palette.muted),
        ),
        const SizedBox(height: 12),
        row2(
          PillButton(
            label: '新建路线',
            icon: Icons.map_outlined,
            primary: true,
            onTap: () => _newMap(context),
          ),
          PillButton(
            label: '坐标新建',
            icon: Icons.pin_drop_outlined,
            onTap: () => _newByCoord(context),
          ),
        ),
        const SizedBox(height: 8),
        row2(
          PillButton(
            label: '导入 GPX',
            icon: Icons.file_open_outlined,
            onTap: () => _importGpx(context),
          ),
          PillButton(
            label: '用默认环形',
            icon: Icons.donut_large_outlined,
            onTap: () => _useDefaultRing(context),
          ),
        ),
        const SizedBox(height: 14),
        if (state.routes.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 50),
            child: Center(
              child: Text(
                '还没有路线 · 点「新建路线」',
                style: TextStyle(color: Palette.muted),
              ),
            ),
          ),
        for (final r in state.routes) _routeCard(context, r),
      ],
    );
  }

  Widget _routeCard(BuildContext context, SavedRoute r) {
    final active = state.selectedId == r.id;
    final len = RouteGeometryHelper.length(r.points);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        color: active ? const Color(0xFFE8F1FF) : null,
        padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
        child: Row(
          children: [
            Icon(
              r.points.length == 1 ? Icons.place_rounded : Icons.route_rounded,
              color: active ? Palette.primary : Palette.muted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    r.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '${r.points.length} 个点 · ${len.toStringAsFixed(0)} 米${active ? ' · 当前' : ''}',
                    style: const TextStyle(fontSize: 12, color: Palette.muted),
                  ),
                ],
              ),
            ),
            if (!active)
              TextButton(
                onPressed: state.running ? null : () => state.selectRoute(r),
                child: const Text('选择'),
              ),
            PopupMenuButton<String>(
              onSelected: (v) => _menu(context, r, v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('编辑')),
                PopupMenuItem(value: 'rename', child: Text('重命名')),
                PopupMenuItem(value: 'delete', child: Text('删除路线')),
                PopupMenuItem(value: 'gpx', child: Text('查看 GPX')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, SavedRoute r, String action) async {
    switch (action) {
      case 'edit':
        final pts = await Navigator.push<List<Coord>>(
          context,
          MaterialPageRoute(
            builder: (_) => MapEditorPage(
              state: state,
              initial: r.points,
              initialName: r.name,
            ),
          ),
        );
        if (pts != null) {
          final saved = state.saveRoute(r.name, pts, id: r.id);
          state.selectRoute(saved);
        }
        break;
      case 'rename':
        final c = TextEditingController(text: r.name);
        final name = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('重命名路线'),
            content: TextField(controller: c),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, c.text),
                child: const Text('保存'),
              ),
            ],
          ),
        );
        if (name != null && name.trim().isNotEmpty)
          state.saveRoute(name, r.points, id: r.id);
        break;
      case 'delete':
        if (state.running) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('删除这条路线？'),
            content: Text(r.name),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('删除'),
              ),
            ],
          ),
        );
        if (ok == true) state.deleteRoute(r.id);
        break;
      case 'gpx':
        final gpx = _gpx(r);
        if (context.mounted)
          showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(r.name),
              content: SingleChildScrollView(child: SelectableText(gpx)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('关闭'),
                ),
              ],
            ),
          );
        break;
    }
  }

  Future<void> _newMap(BuildContext context) async {
    if (state.running) return;
    final pts = await Navigator.push<List<Coord>>(
      context,
      MaterialPageRoute(
        builder: (_) => MapEditorPage(state: state, initial: const []),
      ),
    );
    if (pts != null && pts.isNotEmpty) {
      final r = state.saveRoute('路线 ${state.routes.length + 1}', pts);
      state.selectRoute(r);
    }
  }

  Future<void> _newByCoord(BuildContext context) async {
    if (state.running) return;
    final coordController = TextEditingController(
      text: '31.230416, 121.473701',
    );
    final nameController = TextEditingController(text: '定点位置');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('坐标新建'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameController,
              decoration: const InputDecoration(labelText: '名称'),
            ),
            TextField(
              controller: coordController,
              decoration: const InputDecoration(labelText: '纬度, 经度（WGS-84）'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final parts = coordController.text.split(RegExp(r'[,，\s]+'));
    if (parts.length < 2) return;
    final lat = double.tryParse(parts[0]);
    final lng = double.tryParse(parts[1]);
    if (lat == null || lng == null) return;
    final mapCoord = CoordinateSystem.wgs84.toMap(Coord(lat, lng));
    final r = state.saveRoute(nameController.text, [mapCoord]);
    state.selectRoute(r);
  }

  Future<void> _importGpx(BuildContext context) async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入 GPX 文本'),
        content: SizedBox(
          width: 500,
          child: TextField(
            controller: c,
            maxLines: 8,
            decoration: const InputDecoration(
              hintText: '<gpx ...><trkpt lat=".." lon=".."/></gpx>',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('导入'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final m = RegExp(r'lat\s*=\s*"([-0-9.]+)"[^>]*lon\s*=\s*"([-0-9.]+)"')
        .allMatches(c.text);
    final pts = m
        .map(
          (x) => Geo.wgsToGcj(Coord(double.parse(x[1]!), double.parse(x[2]!))),
        )
        .toList();
    if (pts.isEmpty) return;
    final r = state.saveRoute('导入的路线', pts);
    state.selectRoute(r);
  }

  Future<void> _useDefaultRing(BuildContext context) async {
    if (state.running) return;
    final e = state.engine;
    e.buildDefaultRouteAround(const Coord(31.230416, 121.473701), 40);
    final r = state.saveRoute('默认环形路线', e.snapshotRoute());
    state.selectRoute(r);
  }

  String _gpx(SavedRoute r) {
    final b = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8"?>\n<gpx version="1.0" creator="位置模拟 5.0 Flutter">\n<trk><name>${r.name}</name><trkseg>\n',
    );
    for (final p in r.points) {
      final w = Geo.gcjToWgs(p);
      b.writeln('<trkpt lat="${w.lat}" lon="${w.lng}"/>');
    }
    b.write('</trkseg></trk></gpx>');
    return b.toString();
  }
}

class RouteGeometryHelper {
  static double length(List<Coord> points) {
    if (points.length < 2) return 0;
    var s = 0.0;
    for (var i = 0; i < points.length; i++) {
      s += Geo.distance(points[i], points[(i + 1) % points.length]);
    }
    return s;
  }
}
