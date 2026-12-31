"""WaySpace versionCode 单一事实来源与防回退校验。

策略（详见 docs/VERSIONING.md 与 tools/version_code_baseline.json）：
    versionCode = major * 1_000_000 + minor * 10_000 + patch * 100

- 末两位（0-99）保留给同一版本的补丁构建，正式发布固定为 00；
- minor、patch 各自不超过 99，major 不超过 2099（Android versionCode 上限 2,100,000,000）；
- 同一版本的所有 ABI（通用包 / arm64-v8a 独立包）必须使用完全相同的 versionCode，
  不得再叠加 Flutter --split-per-abi 的 +1000 / +2000 偏移；
- 新版本的 versionCode 必须严格大于 tools/version_code_baseline.json 中记录的历史最高值。

本模块同时被 verify_android_apk.py（APK 实际版本校验与 CI 策略检查）和
flutter_app/test/version_policy_test.dart（本地 Flutter 测试）使用，避免两处公式漂移。
"""
from __future__ import annotations

import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PUBSPEC_PATH = ROOT / 'flutter_app' / 'pubspec.yaml'
BASELINE_PATH = ROOT / 'tools' / 'version_code_baseline.json'
MAX_VERSION_CODE = 2_100_000_000
_RESERVED_SUFFIX = 100

_PUBSPEC_VERSION_RE = re.compile(
    r'^\s*version:\s*(\d+)\.(\d+)\.(\d+)\+(\d+)\s*$', re.M
)
_PUBSPEC_DESCRIPTION_RE = re.compile(
    r'^\s*description:\s*"WaySpace\s+([0-9]+\.[0-9]+\.[0-9]+)', re.M
)


class VersionPolicyError(ValueError):
    """版本号不符合长期策略或存在回退风险。"""


def parse_version(version: str) -> tuple[int, int, int]:
    match = re.fullmatch(r'(\d+)\.(\d+)\.(\d+)', version.strip())
    if not match:
        raise VersionPolicyError(f'版本号必须为 major.minor.patch 形式：{version!r}')
    return int(match.group(1)), int(match.group(2)), int(match.group(3))


def compute_version_code(version: str) -> int:
    """按长期策略把语义化版本换算为 versionCode。"""
    major, minor, patch = parse_version(version)
    if major > 2099:
        raise VersionPolicyError(f'major 版本 {major} 超过上限 2099')
    if minor > 99:
        raise VersionPolicyError(f'minor 版本 {minor} 超过上限 99，请进位到 major')
    if patch > 99:
        raise VersionPolicyError(f'patch 版本 {patch} 超过上限 99，请进位到 minor')
    code = major * 1_000_000 + minor * 10_000 + patch * _RESERVED_SUFFIX
    if not 0 < code <= MAX_VERSION_CODE:
        raise VersionPolicyError(f'计算得到的 versionCode {code} 超出 Android 允许范围')
    if code % _RESERVED_SUFFIX != 0:
        raise VersionPolicyError('versionCode 末两位必须保留为 0')
    return code


def read_pubspec(pubspec_path: Path = PUBSPEC_PATH) -> dict:
    text = pubspec_path.read_text(encoding='utf-8')
    match = _PUBSPEC_VERSION_RE.search(text)
    if not match:
        raise VersionPolicyError(
            'flutter_app/pubspec.yaml 缺少 "version: major.minor.patch+versionCode"'
        )
    major, minor, patch, code = (int(match.group(i)) for i in range(1, 5))
    version = f'{major}.{minor}.{patch}'
    desc = _PUBSPEC_DESCRIPTION_RE.search(text)
    return {
        'version': version,
        'version_tuple': (major, minor, patch),
        'code': code,
        'description_version': desc.group(1) if desc else None,
    }


def read_baseline(baseline_path: Path = BASELINE_PATH) -> dict:
    try:
        data = json.loads(baseline_path.read_text(encoding='utf-8'))
    except (OSError, ValueError) as exc:
        raise VersionPolicyError(f'无法读取版本基线 {baseline_path}: {exc}') from exc
    version = str(data.get('highest_released_version') or '')
    code = data.get('highest_released_version_code')
    if not version or not isinstance(code, int):
        raise VersionPolicyError(f'版本基线文件格式无效：{baseline_path}')
    return {
        'version': version,
        'version_tuple': parse_version(version),
        'code': code,
    }


def is_newer_version(version: str, baseline: str) -> bool:
    return parse_version(version) > parse_version(baseline)


def check_policy(
    pubspec_path: Path = PUBSPEC_PATH,
    baseline_path: Path = BASELINE_PATH,
) -> dict:
    """校验源码版本号：符合公式、描述一致、不旧于历史发布基线且新版本不回退。"""
    pub = read_pubspec(pubspec_path)
    baseline = read_baseline(baseline_path)
    expected = compute_version_code(pub['version'])
    if pub['code'] != expected:
        raise VersionPolicyError(
            'pubspec.yaml 的 versionCode 与长期策略不符：'
            f"version={pub['version']} 应写为 +{expected}，实际为 +{pub['code']}"
        )
    if pub['description_version'] is not None and pub['description_version'] != pub['version']:
        raise VersionPolicyError(
            f"pubspec.yaml 描述中的版本 {pub['description_version']} 与 version 字段 "
            f"{pub['version']} 不一致"
        )
    if pub['version_tuple'] < baseline['version_tuple']:
        raise VersionPolicyError(
            f"源码版本 {pub['version']} 低于已发布基线 {baseline['version']}，存在版本号回退"
        )
    if pub['version_tuple'] == baseline['version_tuple']:
        # 刚发布/验证当前版本时允许与基线相同，但 versionCode 必须完全一致。
        if pub['code'] != baseline['code']:
            raise VersionPolicyError(
                f"版本 {pub['version']} 的 versionCode {pub['code']} 与基线记录的 "
                f"{baseline['code']} 不一致"
            )
    elif pub['code'] <= baseline['code']:
        raise VersionPolicyError(
            f"新版本 {pub['version']} 的 versionCode {pub['code']} 未高于已发布基线 "
            f"{baseline['code']}，存在版本号回退"
        )
    return {
        'version': pub['version'],
        'versionCode': pub['code'],
        'baselineVersion': baseline['version'],
        'baselineVersionCode': baseline['code'],
        'policy': 'major*1000000 + minor*10000 + patch*100',
        'ok': True,
    }


def assert_release_pair(
    universal_code: int,
    arm64_code: int,
    expected_code: int,
    baseline_code: int,
) -> None:
    """校验一次发布中通用包与 ARM64 独立包的 versionCode 配对关系。"""
    if universal_code != expected_code:
        raise VersionPolicyError(
            f'通用包 versionCode {universal_code} 不符合策略期望值 {expected_code}'
        )
    if arm64_code != expected_code:
        raise VersionPolicyError(
            f'ARM64 独立包 versionCode {arm64_code} 不符合策略期望值 {expected_code}'
            '（不得再叠加 split-per-abi 的 ABI 偏移）'
        )
    if universal_code != arm64_code:
        raise VersionPolicyError(
            f'通用包（{universal_code}）与 ARM64 独立包（{arm64_code}）versionCode 必须一致，'
            '否则同一版本无法跨架构互相覆盖'
        )
    if expected_code < baseline_code:
        raise VersionPolicyError(
            f'新版本 versionCode {expected_code} 低于历史最高已发布值 {baseline_code}'
        )
