import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../state/app_state.dart';

/// 只在页面处于当前路由且所在标签页激活时响应 AppState 通知，防止后台页面因高频模拟 tick 无谓重建。
/// 始终保持同一子树结构（不通过条件包裹切换节点类型），避免弹窗、抽屉、二级页或切 Tab 导致
/// 页面重建、滚动位置重置、`PopupAnchor` 锚点丢失或地图视图重载。
class AppStateListener extends StatefulWidget {
  final AppState state;
  final WidgetBuilder builder;

  /// 可选的状态签名：仅当签名变化时才重建。用于对大部分 AppState 通知不敏感的重页面
  /// （例如路线页只在路线库/选中项/闭路模式变化时重建，模拟运行的每秒位置刷新不会触发整页重建）。
  final String Function()? signatureBuilder;

  const AppStateListener({
    super.key,
    required this.state,
    required this.builder,
    this.signatureBuilder,
  });

  @override
  State<AppStateListener> createState() => _AppStateListenerState();
}

class _AppStateListenerState extends State<AppStateListener> {
  bool _active = true;
  String? _lastSignature;

  void _onState() {
    if (!mounted || !_active) return;
    final sig = widget.signatureBuilder;
    if (sig != null) {
      final next = sig();
      if (next == _lastSignature) return;
      _lastSignature = next;
    }
    setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _lastSignature = widget.signatureBuilder?.call();
    widget.state.addListener(_onState);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = ModalRoute.of(context)?.isCurrent ?? true;
    final active = PageActivityScope.isActiveOf(context) && current;
    if (active && !_active) {
      // 重新回到前台时强制同步一次，避免后台期间错过的变化没有刷新。
      _lastSignature = null;
    }
    _active = active;
  }

  @override
  void didUpdateWidget(covariant AppStateListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_onState);
      widget.state.addListener(_onState);
      _lastSignature = widget.signatureBuilder?.call();
    } else if (oldWidget.signatureBuilder != widget.signatureBuilder) {
      _lastSignature = widget.signatureBuilder?.call();
    }
  }

  @override
  void dispose() {
    widget.state.removeListener(_onState);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
