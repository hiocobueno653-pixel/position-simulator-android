# 位置模拟 · Apple Liquid Glass 风格 / Android

用户确认名称为“位置模拟”，浅色背景；本轮要求采用最新苹果系统的界面风格。参考 Apple 的 [Liquid Glass 设计说明](https://www.apple.com/os/ios/) 与 [Materials](https://developer.apple.com/design/human-interface-guidelines/materials)，在 Android Views 上实现，而非移植 iOS 私有框架或字体。

- 背景 #F2F3F8；内容 #FFFFFF；文字 #18191F；次级 #5B606D；主色 #0064D9；浅选中 #E5EFFF；错误 #BE2735。
- 系统无衬线，中等字重；主标题 32sp，分组 18–20sp，正文 14–16sp。大字号略收紧字距；不打包 San Francisco 或 Apple 系统资源。
- 手机悬浮胶囊导航，背后内容低分辨率采样后真正模糊，再叠加高不透明度白色材质和亮边，保证对比度；宽屏使用侧边导航。设置提供“减少透明效果”。
- 内容卡片 24dp 圆角，输入 16dp，按钮 20dp；按压反馈从当前状态开始，可立即取消，遵守 Android 系统动画开关。所有触点至少 48dp。
- 地图是主要内容，标准／卫星切换靠近地图；底部署名可点按，卫星影像不宣称实时。路线覆盖有白色描边保证影像上的辨识度。
- NFC 读取／写入／手机模拟分别呈现，读卡与 HCE 模式互斥；能力缺失、NFC 关闭、准备写入、写入成功／核验失败均有真实状态。
- 保留 Android 权限、设置跳转、系统文件选择、返回手势与前台通知。编辑路线未保存时可保存、放弃或继续；大字体与键盘使用实际窗口 Insets。
