import 'dart:math' as math;

import 'package:prism_ui/icons/icons.dart';

/// 面向 WaySpace 定制的 24×24 线条矢量图标集，直接运行在 `prism_ui` 矢量描边与填充引擎上。
/// 在 `NavigationDock` 选中放大镜下以及 `GlyphBadge` 中会自动渲染填充态。
abstract final class AppGlyphs {
  /// 首页 / 定位准星
  static const homePin = Glyph([
    GlyphPath(
      'M12 21 C12 21 5.5 14.8 5.5 9.8 A6.5 6.5 0 1 1 18.5 9.8 C18.5 14.8 12 21 12 21 Z',
    ),
    GlyphCircle(12, 9.8, 2.5, role: GlyphRole.detail),
  ]);

  /// 路线 / 轨迹节点
  static const routePath = Glyph([
    GlyphCircle(6.5, 17.5, 2.5),
    GlyphCircle(17.5, 6.5, 2.5),
    GlyphPath(
      'M9 17.5 H14 C16.2 17.5 17.5 16.2 17.5 14.3 C17.5 12.4 16.2 11.2 14 11.2 H10 C7.8 11.2 6.5 10 6.5 8.2 C6.5 6.9 7.8 6.5 10 6.5 H15',
      role: GlyphRole.line,
    ),
  ]);

  /// 记录 / 历史时钟
  static const historyClock = Glyph([
    GlyphCircle(12, 12, 8.5),
    GlyphPolyline([
      GlyphVertex(12, 7.2),
      GlyphVertex(12, 12.2, 0.3),
      GlyphVertex(15.6, 14.2),
    ], role: GlyphRole.detail),
  ]);

  /// 设置 / 滑块
  static const settingsSliders = Glyph([
    GlyphPolyline([
      GlyphVertex(4, 7),
      GlyphVertex(20, 7),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4, 12),
      GlyphVertex(20, 12),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4, 17),
      GlyphVertex(20, 17),
    ], role: GlyphRole.line),
    GlyphCircle(9, 7, 2.1, solid: true),
    GlyphCircle(15.5, 12, 2.1, solid: true),
    GlyphCircle(10, 17, 2.1, solid: true),
  ]);

  /// 播放 / 开始路线
  static const play = Glyph([
    GlyphPolyline([
      GlyphVertex(7.5, 5.2, 0.8),
      GlyphVertex(18.8, 12, 0.8),
      GlyphVertex(7.5, 18.8, 0.8),
    ], closed: true),
  ]);

  /// 暂停
  static const pause = Glyph([
    GlyphBox(6.5, 5.2, 10.2, 18.8, 1.4),
    GlyphBox(13.8, 5.2, 17.5, 18.8, 1.4),
  ]);

  /// 停止
  static const stop = Glyph([GlyphBox(6, 6, 18, 18, 2.6)]);

  /// 刷新
  static const refresh = Glyph([
    GlyphArc(12, 12, 7.2, math.pi * 0.08, math.pi * 1.65, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(16.8, 3.6),
      GlyphVertex(16.8, 6.6, 0.3),
      GlyphVertex(13.8, 6.6),
    ], role: GlyphRole.line),
  ]);

  /// 定位准星（真实位置 / GPS）
  static const crosshair = Glyph([
    GlyphCircle(12, 12, 5.6, role: GlyphRole.line),
    GlyphCircle(12, 12, 1.8, role: GlyphRole.line, solid: true),
    GlyphPolyline([
      GlyphVertex(12, 2.8),
      GlyphVertex(12, 6.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 17.8),
      GlyphVertex(12, 21.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(2.8, 12),
      GlyphVertex(6.2, 12),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(17.8, 12),
      GlyphVertex(21.2, 12),
    ], role: GlyphRole.line),
  ]);

  /// 地图
  static const map = Glyph([
    GlyphPath(
      'M3.8 6.4 L9.2 4.4 L14.8 6.6 L20.2 4.6 V17.6 L14.8 19.6 L9.2 17.4 L3.8 19.4 Z',
    ),
    GlyphPolyline([
      GlyphVertex(9.2, 4.4),
      GlyphVertex(9.2, 17.4),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(14.8, 6.6),
      GlyphVertex(14.8, 19.6),
    ], role: GlyphRole.detail),
  ]);

  /// 地形 / 海拔
  static const terrain = Glyph([
    GlyphPolyline([
      GlyphVertex(3.2, 18.2, 0.4),
      GlyphVertex(9.2, 8.2, 0.5),
      GlyphVertex(13.2, 13.8, 0.4),
      GlyphVertex(16.2, 10.2, 0.5),
      GlyphVertex(20.8, 18.2, 0.4),
    ], closed: true),
  ]);

  /// 手机 / 开发者选项
  static const phone = Glyph([
    GlyphBox(6.8, 3.2, 17.2, 20.8, 2.4),
    GlyphPolyline([
      GlyphVertex(10.5, 17.6),
      GlyphVertex(13.5, 17.6),
    ], role: GlyphRole.detail),
  ]);

  /// 悬浮窗 / 图层
  static const layers = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 4.4, 0.5),
      GlyphVertex(20, 8.8, 0.5),
      GlyphVertex(12, 13.2, 0.5),
      GlyphVertex(4, 8.8, 0.5),
    ], closed: true),
    GlyphPolyline([
      GlyphVertex(4.5, 13.4),
      GlyphVertex(12, 17.5, 0.4),
      GlyphVertex(19.5, 13.4),
    ], role: GlyphRole.line),
  ]);

  /// 帮助问号
  static const help = Glyph([
    GlyphCircle(12, 12, 8.8),
    GlyphPath(
      'M9.6 9.6 A2.5 2.5 0 1 1 13.6 11.6 C12.6 12.3 12 12.8 12 14.1',
      role: GlyphRole.detail,
    ),
    GlyphCircle(12, 16.8, 0.9, role: GlyphRole.detail, solid: true),
  ]);

  /// 加号
  static const add = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 5.2),
      GlyphVertex(12, 18.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(5.2, 12),
      GlyphVertex(18.8, 12),
    ], role: GlyphRole.line),
  ]);

  /// 减号
  static const minus = Glyph([
    GlyphPolyline([
      GlyphVertex(5.2, 12),
      GlyphVertex(18.8, 12),
    ], role: GlyphRole.line),
  ]);

  /// 收藏星标
  static const star = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 3.6, 0.5),
      GlyphVertex(14.5, 8.7, 0.4),
      GlyphVertex(20.1, 9.5, 0.5),
      GlyphVertex(16, 13.4, 0.4),
      GlyphVertex(17, 19, 0.5),
      GlyphVertex(12, 16.3, 0.4),
      GlyphVertex(7, 19, 0.5),
      GlyphVertex(8, 13.4, 0.4),
      GlyphVertex(3.9, 9.5, 0.5),
      GlyphVertex(9.5, 8.7, 0.4),
    ], closed: true),
  ]);

  /// 垃圾桶 / 删除
  static const trash = Glyph([
    GlyphPolyline([
      GlyphVertex(4.5, 6.8),
      GlyphVertex(19.5, 6.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9.2, 6.8),
      GlyphVertex(9.8, 4.4, 0.4),
      GlyphVertex(14.2, 4.4, 0.4),
      GlyphVertex(14.8, 6.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(6.5, 6.8),
      GlyphVertex(7.4, 19.2, 1.0),
      GlyphVertex(16.6, 19.2, 1.0),
      GlyphVertex(17.5, 6.8),
    ]),
  ]);

  /// 编辑 / 铅笔
  static const edit = Glyph([
    GlyphPath(
      'M4.8 19.2 L5.8 14.6 L15.6 4.8 C16.4 4 17.6 4 18.4 4.8 L19.2 5.6 C20 6.4 20 7.6 19.2 8.4 L9.4 18.2 Z',
    ),
  ]);

  /// 复制
  static const copy = Glyph([
    GlyphBox(8.2, 8.2, 19.2, 19.2, 2.2),
    GlyphPath(
      'M15.8 8.2 V6.2 C15.8 5 14.8 4 13.6 4 H6.2 C5 4 4 5 4 6.2 V13.6 C4 14.8 5 15.8 6.2 15.8 H8.2',
      role: GlyphRole.line,
    ),
  ]);

  /// 翻转路线
  static const swap = Glyph([
    GlyphPolyline([
      GlyphVertex(5, 8.2),
      GlyphVertex(18.5, 8.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(15, 5),
      GlyphVertex(18.5, 8.2, 0.3),
      GlyphVertex(15, 11.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(19, 15.8),
      GlyphVertex(5.5, 15.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(9, 12.6),
      GlyphVertex(5.5, 15.8, 0.3),
      GlyphVertex(9, 19),
    ], role: GlyphRole.line),
  ]);

  /// 导入 / 下载
  static const importDoc = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 4.5),
      GlyphVertex(12, 15.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.2, 11.4),
      GlyphVertex(12, 15.2, 0.4),
      GlyphVertex(15.8, 11.4),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4.8, 15.5),
      GlyphVertex(4.8, 18.8, 1.0),
      GlyphVertex(19.2, 18.8, 1.0),
      GlyphVertex(19.2, 15.5),
    ], role: GlyphRole.line),
  ]);

  /// 导出 / 上传
  static const exportDoc = Glyph([
    GlyphPolyline([
      GlyphVertex(12, 15.2),
      GlyphVertex(12, 4.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(8.2, 8.3),
      GlyphVertex(12, 4.5, 0.4),
      GlyphVertex(15.8, 8.3),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(4.8, 15.5),
      GlyphVertex(4.8, 18.8, 1.0),
      GlyphVertex(19.2, 18.8, 1.0),
      GlyphVertex(19.2, 15.5),
    ], role: GlyphRole.line),
  ]);

  /// 传感器 / 波形
  static const sensors = Glyph([
    GlyphPolyline([
      GlyphVertex(3, 12),
      GlyphVertex(6.8, 12),
      GlyphVertex(9.2, 6.2, 0.4),
      GlyphVertex(12.2, 17.8, 0.4),
      GlyphVertex(15.2, 9.2, 0.4),
      GlyphVertex(17.4, 12),
      GlyphVertex(21, 12),
    ], role: GlyphRole.line),
  ]);

  /// 诊断 / 盾牌勾
  static const diagnostics = Glyph([
    GlyphPath(
      'M12 3.8 L19 6.6 V11.6 C19 16.2 15.9 19.3 12 20.6 C8.1 19.3 5 16.2 5 11.6 V6.6 Z',
    ),
    GlyphPolyline([
      GlyphVertex(8.8, 12.2),
      GlyphVertex(11.1, 14.5, 0.3),
      GlyphVertex(15.4, 9.8),
    ], role: GlyphRole.detail),
  ]);

  /// 调色板 / 主题色
  static const palette = Glyph([
    GlyphCircle(12, 12, 8.6),
    GlyphCircle(9.2, 9.4, 1.3, role: GlyphRole.detail, solid: true),
    GlyphCircle(14.8, 9.4, 1.3, role: GlyphRole.detail, solid: true),
    GlyphCircle(9.2, 14.6, 1.3, role: GlyphRole.detail, solid: true),
    GlyphCircle(14.8, 14.6, 1.3, role: GlyphRole.detail, solid: true),
  ]);

  /// 指南针 / 坐标
  static const compass = Glyph([
    GlyphCircle(12, 12, 8.6),
    GlyphPolyline(
      [
        GlyphVertex(15.4, 8.6, 0.3),
        GlyphVertex(13.2, 13.2, 0.3),
        GlyphVertex(8.6, 15.4, 0.3),
        GlyphVertex(10.8, 10.8, 0.3),
      ],
      closed: true,
      role: GlyphRole.detail,
    ),
  ]);

  /// 撤销
  static const undo = Glyph([
    GlyphPath(
      'M7.5 9.2 H14.5 C17.5 9.2 19.5 11.2 19.5 14 C19.5 16.8 17.5 18.8 14.5 18.8 H10',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(10.8, 5.8),
      GlyphVertex(7.2, 9.2, 0.3),
      GlyphVertex(10.8, 12.6),
    ], role: GlyphRole.line),
  ]);

  /// 震动 / 触感
  static const haptic = Glyph([
    GlyphBox(8.5, 5, 15.5, 19, 1.8),
    GlyphPolyline([
      GlyphVertex(5.2, 8.2),
      GlyphVertex(5.2, 15.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(18.8, 8.2),
      GlyphVertex(18.8, 15.8),
    ], role: GlyphRole.line),
  ]);

  /// 玻璃折射 / 透明效果
  static const glass = Glyph([
    GlyphBox(4.5, 4.5, 19.5, 19.5, 4.2),
    GlyphPolyline([
      GlyphVertex(8.2, 15.8),
      GlyphVertex(15.8, 8.2),
    ], role: GlyphRole.detail),
    GlyphPolyline([
      GlyphVertex(12.2, 16.2),
      GlyphVertex(16.2, 12.2),
    ], role: GlyphRole.detail),
  ]);

  /// 齿轮 / 设置小图标
  static const gear = Glyph([
    GlyphCircle(12, 12, 6.0, role: GlyphRole.line),
    GlyphCircle(12, 12, 2.3, role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 3.2),
      GlyphVertex(12, 5.6),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(12, 18.4),
      GlyphVertex(12, 20.8),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(3.2, 12),
      GlyphVertex(5.6, 12),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(18.4, 12),
      GlyphVertex(20.8, 12),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(5.8, 5.8),
      GlyphVertex(7.5, 7.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(16.5, 16.5),
      GlyphVertex(18.2, 18.2),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(18.2, 5.8),
      GlyphVertex(16.5, 7.5),
    ], role: GlyphRole.line),
    GlyphPolyline([
      GlyphVertex(7.5, 16.5),
      GlyphVertex(5.8, 18.2),
    ], role: GlyphRole.line),
  ]);

  /// 信息圆标（应用信息）
  static const info = Glyph([
    GlyphCircle(12, 12, 8.8),
    GlyphCircle(12, 8.1, 1.0, role: GlyphRole.detail, solid: true),
    GlyphPolyline([
      GlyphVertex(12, 11.4),
      GlyphVertex(12, 16.5),
    ], role: GlyphRole.detail),
  ]);

  /// NFC / 近场通信
  static const nfc = Glyph([
    GlyphCircle(4.2, 12, 1.6, role: GlyphRole.line, solid: true),
    GlyphArc(4.2, 12, 5.2, -0.82, 1.64, role: GlyphRole.line),
    GlyphArc(4.2, 12, 9.0, -0.82, 1.64, role: GlyphRole.line),
    GlyphArc(4.2, 12, 12.8, -0.82, 1.64, role: GlyphRole.line),
  ]);

  /// 速度 / 仪表
  static const speed = Glyph([
    GlyphArc(
      12,
      13.5,
      7.8,
      math.pi * 0.85,
      math.pi * 1.3,
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(12, 13.5),
      GlyphVertex(16.5, 9.2),
    ], role: GlyphRole.line),
    GlyphCircle(12, 13.5, 1.6, solid: true),
  ]);

  /// 重做
  static const redo = Glyph([
    GlyphPath(
      'M16.5 9.2 H9.5 C6.5 9.2 4.5 11.2 4.5 14 C4.5 16.8 6.5 18.8 9.5 18.8 H14',
      role: GlyphRole.line,
    ),
    GlyphPolyline([
      GlyphVertex(13.2, 5.8),
      GlyphVertex(16.8, 9.2, 0.3),
      GlyphVertex(13.2, 12.6),
    ], role: GlyphRole.line),
  ]);

  /// 纯黑深色 / 月亮
  static const moon = Glyph([
    GlyphPath(
      'M18.8 14.4 C17.6 15.1 16.2 15.4 14.7 15.4 C10.8 15.4 7.7 12.3 7.7 8.4 C7.7 6.9 8.1 5.5 8.8 4.4 C6 5.5 4.2 8.2 4.2 11.4 C4.2 15.6 7.6 19 11.8 19 C15 19 17.7 17.1 18.8 14.4 Z',
    ),
  ]);
}
