import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:position_simulator/src/state/app_state.dart';

/// 长期 versionCode 策略：major * 1_000_000 + minor * 10_000 + patch * 100（末两位保留）。
int computeVersionCode(String version) {
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(version);
  if (m == null) throw FormatException('invalid version: $version');
  final major = int.parse(m.group(1)!);
  final minor = int.parse(m.group(2)!);
  final patch = int.parse(m.group(3)!);
  if (minor > 99 || patch > 99) {
    throw RangeError('minor/patch 不得超过 99');
  }
  return major * 1000000 + minor * 10000 + patch * 100;
}

int _compare(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i] ? 1 : -1;
  }
  return 0;
}

File _repoFile(String relative) {
  final candidates = [File('../$relative'), File(relative)];
  for (final f in candidates) {
    if (f.existsSync()) return f;
  }
  throw StateError('找不到仓库文件：$relative（当前目录 ${Directory.current.path}）');
}

void main() {
  final pubspec = _repoFile('flutter_app/pubspec.yaml').readAsStringSync();
  final baseline = jsonDecode(
    _repoFile('tools/version_code_baseline.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final match = RegExp(
    r'^\s*version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$',
    multiLine: true,
  ).firstMatch(pubspec);

  test('pubspec declares a version in the expected format', () {
    expect(match, isNotNull, reason: 'pubspec.yaml 必须包含 version: x.y.z+code');
  });

  if (match == null) return;
  final major = int.parse(match.group(1)!);
  final minor = int.parse(match.group(2)!);
  final patch = int.parse(match.group(3)!);
  final pubspecCode = int.parse(match.group(4)!);
  final version = '$major.$minor.$patch';
  final baselineVersion = '${baseline['highest_released_version']}';
  final baselineCode = (baseline['highest_released_version_code'] as num)
      .toInt();

  test('pubspec versionCode follows the long-term formula and is not older than the released baseline', () {
    expect(pubspecCode, computeVersionCode(version));
    expect(pubspec, contains('WaySpace $version'));
    final baselineParts = baselineVersion.split('.').map(int.parse).toList();
    final current = [major, minor, patch];
    for (var i = 0; i < 3; i++) {
      if (current[i] != baselineParts[i]) {
        expect(
          current[i],
          greaterThan(baselineParts[i]),
          reason: '当前版本 $version 不得低于已发布基线 $baselineVersion',
        );
        break;
      }
    }
    final cmp = _compare(current, baselineParts);
    if (cmp > 0) {
      // 新版本开发期：versionCode 必须严格高于基线。
      expect(pubspecCode, greaterThan(baselineCode));
    } else {
      // 刚发布/验证当前版本：允许与基线相同，但 versionCode 必须一致。
      expect(cmp, 0);
      expect(pubspecCode, baselineCode);
    }
  });

  test('6.1.4 and later versions stay above every legacy split-per-abi versionCode', () {
    // 6.1.2 arm64 = 62102，6.1.3 arm64 = 62103（Flutter --split-per-abi 的 +2000 偏移）。
    const legacyHighest = 62103;
    expect(computeVersionCode('6.1.4'), greaterThan(legacyHighest));
    expect(pubspecCode, greaterThan(legacyHighest));
    // 基线在 6.1.4 发布后会被更新为 6010400，因此这里只约束“若仍停在 6.1.3 则取历史最高值”。
    expect(baselineCode, greaterThanOrEqualTo(legacyHighest));
  });

  test(
    'future releases remain strictly monotonic and share one code across ABIs',
    () {
      const sequence = [
        '6.1.4',
        '6.1.5',
        '6.1.99',
        '6.2.0',
        '6.99.99',
        '7.0.0',
      ];
      var previous = 0;
      for (final v in sequence) {
        final code = computeVersionCode(v);
        expect(code, greaterThan(previous), reason: '$v 必须高于上一版本');
        // 同一版本通用包与 ARM64 独立包共用该 code；不再叠加任何 ABI 偏移。
        expect(code % 100, 0, reason: '末两位保留给补丁构建，正式版必须为 00');
        expect(code, lessThanOrEqualTo(2100000000));
        previous = code;
      }
      expect(computeVersionCode('6.1.4'), 6010400);
      expect(computeVersionCode('6.1.5'), 6010500);
      expect(computeVersionCode('6.2.0'), 6020000);
      expect(computeVersionCode('7.0.0'), 7000000);
      expect(() => computeVersionCode('6.100.0'), throwsRangeError);
      expect(() => computeVersionCode('6.1.100'), throwsRangeError);
    },
  );

  test('app default version matches pubspec', () {
    final state = AppState(autoLocate: false);
    expect(state.appVersion, version);
    state.dispose();
  });

  test('CI builds arm64 without split-per-abi and verifies actual APK versions', () {
    final workflow = _repoFile('.github/workflows/flutter.yml')
        .readAsStringSync();
    // 禁止任何 flutter build apk 调用再启用 --split-per-abi（它会叠加 +1000/+2000 的 ABI 偏移）。
    expect(
      RegExp(r'flutter build apk[^\n]*--split-per-abi').hasMatch(workflow),
      isFalse,
    );
    expect(workflow, contains('--check-policy'));
    expect(workflow, contains('--release-pair'));
    expect(workflow, contains('--target-platform android-arm64 --no-pub'));
    final verifier = _repoFile('tools/verify_android_apk.py')
        .readAsStringSync();
    // 校验脚本必须读取实际 APK（aapt2 badging）而不是只读 pubspec，并且严格比较策略值。
    expect(verifier, contains('aapt2'));
    expect(verifier, contains("summary['versionCode'] != expected_code"));
    // 旧脚本用 allowed_codes 同时允许 base 与 base+2000，导致跨架构升级漏洞；必须彻底移除。
    expect(verifier, isNot(contains('allowed_codes')));
  });
}
