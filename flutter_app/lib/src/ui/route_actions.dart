import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../core/gpx.dart';
import '../core/models.dart';
import '../platform/native_bridge.dart';
import '../state/app_state.dart';
import 'amap_editor_page.dart';
import 'prism_kit.dart';

/// 路线库页与路线详情页共用的路线操作。
///
/// 每个函数都接收仍在挂载的页面 context（不要传 PopupAnchor 弹窗自己的 context），
/// 保证「更多」菜单、长按菜单与详情页的行为、提示文案完全一致。

/// 在地图编辑器中修改路线点位与名称；保存后更新原路线。
Future<void> editRouteOnMap(
  BuildContext context,
  AppState state,
  SavedRoute r,
) async {
  if (state.busy) {
    showPrismBanner(context, '请先停止模拟再编辑路线', level: BannerLevel.warning);
    return;
  }
  final res = await pushPrismPage<({String name, List<Coord> points})>(
    context,
    AmapEditorPage(state: state, initial: r.points, initialName: r.name),
  );
  if (res == null || !context.mounted) return;
  try {
    final saved = state.saveRoute(
      res.name,
      res.points,
      id: r.id,
      favorite: r.favorite,
      note: r.note,
    );
    if (state.selectedId == saved.id) state.selectRoute(saved);
    showPrismBanner(context, '已更新「${saved.name}」', level: BannerLevel.success);
  } catch (e) {
    showPrismBanner(context, friendlyErrorMessage(e), level: BannerLevel.error);
  }
}

/// 重命名路线，保留收藏与备注。
Future<void> renameRoute(BuildContext context, AppState state, SavedRoute r) async {
  if (state.busy) {
    showPrismBanner(context, '请先停止模拟再编辑路线', level: BannerLevel.warning);
    return;
  }
  final next = await showPrismTextDialog(
    context,
    title: '重命名路线',
    initial: r.name,
    hint: '路线名称',
  );
  if (next == null || !context.mounted) return;
  try {
    state.saveRoute(
      next,
      r.points,
      id: r.id,
      favorite: r.favorite,
      note: r.note,
    );
    showPrismBanner(context, '已重命名为「$next」', level: BannerLevel.success);
  } catch (e) {
    showPrismBanner(context, friendlyErrorMessage(e), level: BannerLevel.error);
  }
}

/// 编辑路线备注（允许清空）。
Future<void> editRouteNote(BuildContext context, AppState state, SavedRoute r) async {
  if (state.busy) {
    showPrismBanner(context, '请先停止模拟再编辑备注', level: BannerLevel.warning);
    return;
  }
  final next = await showPrismTextDialog(
    context,
    title: '编辑路线备注',
    initial: r.note,
    hint: '例如：东操场 400m 标准跑道',
    allowEmpty: true,
  );
  if (next == null || !context.mounted) return;
  try {
    state.saveRoute(
      r.name,
      r.points,
      id: r.id,
      favorite: r.favorite,
      note: next,
    );
    showPrismBanner(context, '备注已更新', level: BannerLevel.success);
  } catch (e) {
    showPrismBanner(context, friendlyErrorMessage(e), level: BannerLevel.error);
  }
}

/// 收藏 / 取消收藏，并给出结果提示。
void toggleRouteFavorite(BuildContext context, AppState state, SavedRoute r) {
  state.toggleFavoriteRoute(r.id);
  showPrismBanner(
    context,
    r.favorite ? '已取消收藏「${r.name}」' : '已收藏「${r.name}」',
    level: BannerLevel.success,
  );
}

/// 复制一份路线（名称自动加「副本」后缀）。
void duplicateRoute(BuildContext context, AppState state, SavedRoute r) {
  try {
    final copy = state.duplicateRoute(r.id);
    if (copy != null) {
      showPrismBanner(context, '已复制「${copy.name}」', level: BannerLevel.success);
    }
  } catch (e) {
    showPrismBanner(context, friendlyErrorMessage(e), level: BannerLevel.warning);
  }
}

/// 翻转路线点位顺序（定点路线无意义，调用方需自行隐藏入口）。
void reverseRoute(BuildContext context, AppState state, SavedRoute r) {
  try {
    state.reverseRoute(r.id);
    showPrismBanner(context, '已翻转「${r.name}」顺序', level: BannerLevel.success);
  } catch (e) {
    showPrismBanner(context, friendlyErrorMessage(e), level: BannerLevel.warning);
  }
}

/// 将路线导出为 GPX 文件。
Future<void> exportRouteGpx(
  BuildContext context,
  AppState state,
  SavedRoute r,
) async {
  try {
    final xml = GpxFiles.export(r.name, r.points);
    // 文件名去掉路径分隔符等系统保留字符，避免 SAF 创建文档失败。
    final safeName = r.name
        .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), '_')
        .trim();
    final fileName = '${safeName.isEmpty ? 'route' : safeName}.gpx';
    final ok = await NativeBridge.call('saveDocument', {
      'name': fileName,
      'mime': 'application/gpx+xml',
      'content': xml,
    });
    if (!context.mounted) return;
    if (ok == true) {
      showPrismBanner(context, '已导出「$fileName」', level: BannerLevel.success);
    } else if (ok == null) {
      showPrismBanner(context, '已取消导出', level: BannerLevel.info);
    }
  } catch (e) {
    if (context.mounted) {
      showPrismBanner(
        context,
        '导出失败：${friendlyErrorMessage(e)}',
        level: BannerLevel.error,
      );
    }
  }
}

/// 确认后删除路线；返回是否已删除。
Future<bool> deleteRoute(BuildContext context, AppState state, SavedRoute r) async {
  if (state.busy) {
    showPrismBanner(context, '请先停止模拟再删除路线', level: BannerLevel.warning);
    return false;
  }
  final ok = await showPrismConfirmDialog(
    context,
    title: '删除路线',
    message: '确定要删除「${r.name}」吗？此操作无法撤销。',
    confirmLabel: '删除',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  state.deleteRoute(r.id);
  showPrismBanner(context, '已删除「${r.name}」');
  return true;
}
