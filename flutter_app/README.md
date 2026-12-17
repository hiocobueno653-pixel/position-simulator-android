# 位置模拟 5.0 · Flutter

Flutter 3.47.6 / Dart 3.13.5 重写。详见仓库根目录 `docs/FLUTTER_REWRITE.md`。

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test
# 正式 APK 由 GitHub Actions（.github/workflows/flutter.yml）产出，不在本地打包
```

目录：`lib/src/core/` 纯 Dart 引擎（geo、route_geometry、engine、ndef_codec、type4_tag、
motion_sim）；`lib/src/state/app_state.dart` 状态；`lib/src/ui/` 页面；`android/` 平台桥
（MainActivity MethodChannel、MockLocationEngine、LocationKeepAliveService、HCE）。
