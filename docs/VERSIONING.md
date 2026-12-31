# WaySpace 版本号与跨架构覆盖升级策略

适用版本：6.1.4 起。包名 `com.wayspace`、签名体系、存储键与用户数据保持兼容。

## 1. 历史问题

6.1.3 及更早版本的 ARM64 独立正式包由 `flutter build apk --split-per-abi` 产出，Flutter Gradle 插件会为分 ABI 包自动叠加偏移：

| 版本 | 通用正式包（`--target-platform android-arm,android-arm64`） | ARM64 独立包（`--split-per-abi`） |
| --- | --- | --- |
| 6.1.2 | 60102 | 62102（+2000） |
| 6.1.3 | 60103 | 62103（+2000） |

Android 只比较 `versionCode`（必须 ≥ 已安装版本）。旧 ARM64 包（62103）高于同版本通用包（60103），因此：
- 已安装 6.1.3 ARM64 包的设备无法安装 6.1.3 / 6.1.4 通用包（只要通用包的 code 仍按旧的 `6010x` 递增）；
- 同一版本内通用包与 ARM64 包也无法互相覆盖。

## 2. 长期策略

```
versionCode = major * 1_000_000 + minor * 10_000 + patch * 100
```

- 末两位 `00`–`99` 保留给同一版本的补丁构建，正式发布固定为 `00`。
- `minor` 与 `patch` 均不得超过 99；`major` 不得超过 2099（Android `versionCode` 上限 2,100,000,000）。
- **同一版本的所有 ABI 共用同一个 versionCode**：ARM64 独立正式包改用
  `flutter build apk --release --target-platform android-arm64`（不启用 `--split-per-abi`），
  产物仍然只包含 `arm64-v8a` 原生库，但不再叠加 ±1000/±2000 的 ABI 偏移。
- 每个新版本的 versionCode 必须严格大于历史最高已发布 versionCode。

示例：

| 版本 | versionCode | 相对上一版 |
| --- | --- | --- |
| 6.1.3（历史） | 通用 60103 / ARM64 62103 | — |
| 6.1.4 | 6010400 | > 62103 |
| 6.1.5 | 6010500 | +100 |
| 6.2.0 | 6020000 | +10000 |
| 7.0.0 | 7000000 | +1000000 |

由此保证：
- 6.1.3 ARM64（62103）→ 6.1.4 通用包（6010400）可覆盖升级；
- 6.1.4 通用包 ↔ 6.1.4 ARM64 包（同为 6010400）可互相覆盖；
- 任意后续版本（通用或 ARM64）都高于此前所有已发布版本。

## 3. 自动化守卫

| 位置 | 作用 |
| --- | --- |
| `flutter_app/pubspec.yaml` | `version: 6.1.4+6010400`，版本号唯一来源 |
| `flutter_app/android/app/build.gradle.kts` | 构建期按版本名重算公式并断言与 `flutter.versionCode` 一致，不一致直接失败 |
| `tools/version_policy.py` | 公式与校验逻辑的单一实现 |
| `tools/version_code_baseline.json` | 记录历史最高已发布 versionCode 与版本，作为防回退基线 |
| `tools/verify_android_apk.py` | 用 `aapt2 dump badging` 读取**实际 APK** 的 versionName/versionCode，严格等于策略值且高于基线；`--release-pair` 同时断言通用包与 ARM64 包 code 相同；`--check-policy` 检查源码策略 |
| `.github/workflows/flutter.yml` | 构建前执行 `--check-policy` 与 `python3 -m unittest discover -s tools`；构建后用 `--release-pair` 校验两个正式包；ARM64 包不使用 `--split-per-abi` |
| `tools/test_version_policy.py` | 版本策略的负向/正向单元测试（拒绝 +2000 偏移、配对不一致、基线回退、Code 回退、描述不一致等） |
| `flutter_app/test/version_policy_test.dart` | Flutter 测试中校验 pubspec 公式、基线单调性与工作流未回退到 `--split-per-abi` |

## 4. 发布后的维护动作

每次 `v*` 正式发布完成后，把 `tools/version_code_baseline.json` 中的
`highest_released_version` 与 `highest_released_version_code` 更新为该版本的值，
使下一个开发版本必须严格高于它。
