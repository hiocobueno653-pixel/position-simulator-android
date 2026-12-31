"""Reject releases with a missing map renderer/key, mismatched app version, or regressed versionCode.

Usage:
  python tools/verify_android_apk.py --check-policy
  python tools/verify_android_apk.py app-debug.apk --kind debug
  python tools/verify_android_apk.py app-release.apk --kind universal
  python tools/verify_android_apk.py app-arm64-release.apk --kind arm64
  python tools/verify_android_apk.py --release-pair universal.apk arm64.apk

The script reads the version policy from tools/version_policy.py and the release
baseline from tools/version_code_baseline.json, then checks the **actual**
versionCode/versionName embedded in each APK (via aapt2 dump badging), never
just the source configuration. Both ABI variants of a release must carry the
exact policy versionCode; Flutter's --split-per-abi offset (+1000 / +2000) is
rejected because it breaks cross-architecture overwrite upgrades.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from version_policy import (  # noqa: E402
    VersionPolicyError,
    assert_release_pair,
    check_policy,
    is_newer_version,
)

APP_PACKAGE = 'com.wayspace'
BUILD_TOOLS = '36.0.0'

# kind -> (required ABIs, exact ABI set?, required ABIs carrying the AMap renderer)
KIND_RULES = {
    'universal': (('arm64-v8a', 'armeabi-v7a'), False, ('arm64-v8a', 'armeabi-v7a')),
    'arm64': (('arm64-v8a',), True, ('arm64-v8a',)),
    'debug': (('arm64-v8a',), False, ('arm64-v8a',)),
}


def fail(message: str) -> None:
    raise SystemExit(f'APK 校验失败：{message}')


def android_sdk() -> Path:
    value = os.environ.get('ANDROID_HOME') or os.environ.get('ANDROID_SDK_ROOT')
    if not value:
        fail('未设置 ANDROID_HOME / ANDROID_SDK_ROOT，无法定位 aapt2')
    return Path(value)


def aapt2_badging(apk: Path) -> dict:
    aapt = android_sdk() / 'build-tools' / BUILD_TOOLS / (
        'aapt2.exe' if os.name == 'nt' else 'aapt2'
    )
    if not aapt.exists():
        fail(f'未找到 aapt2：{aapt}')
    output = subprocess.check_output(
        [str(aapt), 'dump', 'badging', str(apk)], text=True, encoding='utf-8'
    )
    package = re.search(r"^package:\s*name='([^']+)'", output, re.M)
    version = re.search(r"^package:.*?\bversionCode='(\d+)'.*?\bversionName='([^']*)'", output, re.M)
    if not package or not version:
        fail(f'无法从 APK 读取包名或版本信息：{apk}')
    return {
        'package': package.group(1),
        'versionCode': int(version.group(1)),
        'versionName': version.group(2),
        'badging': output,
    }


def aapt2_manifest(apk: Path) -> str:
    aapt = android_sdk() / 'build-tools' / BUILD_TOOLS / (
        'aapt2.exe' if os.name == 'nt' else 'aapt2'
    )
    return subprocess.check_output(
        [str(aapt), 'dump', 'xmltree', str(apk), '--file', 'AndroidManifest.xml'],
        text=True,
        encoding='utf-8',
    )


def inspect_apk(apk: Path, kind: str) -> dict:
    if not apk.exists():
        fail(f'APK 不存在：{apk}')
    badging = aapt2_badging(apk)
    if badging['package'] != APP_PACKAGE:
        fail(f"{apk.name} 包名应为 {APP_PACKAGE}，实际为 {badging['package']}")
    with zipfile.ZipFile(apk) as zf:
        bad = zf.testzip()
        if bad is not None:
            fail(f'{apk.name} ZIP 完整性校验失败：{bad}')
        names = zf.namelist()
    libs = [p for p in names if p.startswith('lib/') and p.count('/') >= 2]
    abis = sorted({p.split('/')[1] for p in libs})
    map_libs = [p for p in libs if 'AMapSDK_MAP' in p]
    map_abis = sorted({p.split('/')[1] for p in map_libs})
    required_abis, exact, required_map_abis = KIND_RULES[kind]
    for abi in required_abis:
        if abi not in abis:
            fail(f'{apk.name}（{kind}）缺少 ABI：{abi}（实际 {abis}）')
    if exact and abis != list(required_abis):
        fail(f'{apk.name}（{kind}）应只包含 {list(required_abis)}，实际 {abis}')
    for abi in required_map_abis:
        if abi not in map_abis:
            fail(f'{apk.name}（{kind}）缺少高德地图 {abi} 渲染库（实际 {map_abis}）')
    if not any('/arm64-v8a/' in p for p in map_libs):
        fail(f'{apk.name} 缺少高德 ARM64 渲染库；坐标画布不能替代地图')
    if any(
        p.endswith(('.jks', '.keystore', 'signing.properties', 'amap.properties'))
        for p in names
    ):
        fail(f'{apk.name} 打包了私有构建配置或签名文件')

    manifest = aapt2_manifest(apk)
    lines = manifest.splitlines()
    key_configured = False
    for i, line in enumerate(lines):
        if 'com.amap.api.v2.apikey' in line:
            for following in lines[i + 1 : i + 4]:
                if 'android:value' in following and re.search(
                    r'\b[0-9a-fA-F]{32}\b', following
                ):
                    key_configured = True
    if key_configured:
        fail(f'{apk.name} 内置了高德 Android SDK Key；应用必须由用户自行填写 Key')
    return {
        'package': badging['package'],
        'versionName': badging['versionName'],
        'versionCode': badging['versionCode'],
        'kind': kind,
        'abis': abis,
        'map_abis': map_abis,
        'map_key_configured': key_configured,
    }


def verify_apk_versions(
    apk: Path,
    kind: str,
    policy: dict,
    *,
    require_tag: bool = True,
) -> dict:
    summary = inspect_apk(apk, kind)
    expected_version = policy['version']
    expected_code = policy['versionCode']
    baseline_code = policy['baselineVersionCode']
    if summary['versionName'] != expected_version:
        fail(
            f"{apk.name} versionName={summary['versionName']} 与源码版本 "
            f'{expected_version} 不一致'
        )
    if summary['versionCode'] != expected_code:
        hint = ''
        if summary['versionCode'] in (expected_code + 1000, expected_code + 2000):
            hint = '（检测到 --split-per-abi 的 ABI 偏移；独立 ABI 正式包必须使用同一公式 versionCode）'
        fail(
            f"{apk.name} 实际 versionCode={summary['versionCode']} 与策略期望值 "
            f'{expected_code} 不一致{hint}'
        )
    if summary['versionCode'] < baseline_code or (
        is_newer_version(expected_version, policy['baselineVersion'])
        and summary['versionCode'] <= baseline_code
    ):
        fail(
            f"{apk.name} 实际 versionCode={summary['versionCode']} 未高于历史最高已发布值 "
            f'{baseline_code}，存在版本号回退'
        )
    if require_tag and os.environ.get('GITHUB_REF_TYPE') == 'tag':
        expected_tag = f'v{expected_version}'
        if os.environ.get('GITHUB_REF_NAME') != expected_tag:
            fail(
                f"发布标签 {os.environ.get('GITHUB_REF_NAME')} 与 APK 版本 "
                f'{expected_version}（期望 {expected_tag}）不一致'
            )
    summary['expectedVersionCode'] = expected_code
    summary['baselineVersionCode'] = baseline_code
    return summary


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('apk', type=Path, nargs='?')
    parser.add_argument(
        '--kind',
        choices=sorted(KIND_RULES),
        default=None,
        help='APK 类型：universal（通用正式包）/ arm64（ARM64 独立正式包）/ debug',
    )
    parser.add_argument(
        '--release-pair',
        nargs=2,
        metavar=('UNIVERSAL_APK', 'ARM64_APK'),
        type=Path,
        default=None,
        help='同时校验通用正式包与 ARM64 独立正式包，并断言两者 versionCode 一致',
    )
    parser.add_argument('--check-policy', action='store_true', help='只校验源码版本策略与基线')
    # 兼容旧工作流参数：用户自填的高德 Key 永远不会被打进 APK。
    parser.add_argument('--require-map-key', action='store_true')
    parser.add_argument('--forbid-embedded-map-key', action='store_true')
    parser.add_argument('--require-abi', default=None, help='（兼容参数）要求 APK 包含该 ABI')
    args = parser.parse_args()

    try:
        policy = check_policy()
    except VersionPolicyError as exc:
        fail(str(exc))

    if args.check_policy:
        print(json.dumps(policy, ensure_ascii=False))
        return

    if args.release_pair:
        if args.apk is not None or args.kind is not None:
            fail('--release-pair 不能与单个 APK / --kind 同时使用')
        universal = verify_apk_versions(args.release_pair[0], 'universal', policy)
        arm64 = verify_apk_versions(args.release_pair[1], 'arm64', policy)
        try:
            assert_release_pair(
                universal['versionCode'],
                arm64['versionCode'],
                policy['versionCode'],
                policy['baselineVersionCode'],
            )
        except VersionPolicyError as exc:
            fail(str(exc))
        print(
            json.dumps(
                {
                    'version': policy['version'],
                    'code': policy['versionCode'],
                    'baseline': policy['baselineVersionCode'],
                    'universal': universal,
                    'arm64': arm64,
                },
                ensure_ascii=False,
            )
        )
        return

    if args.apk is None:
        fail('请指定 APK，或使用 --check-policy / --release-pair')
    kind = args.kind
    if kind is None:
        # 兼容旧调用：根据 --require-abi 推断类型，但版本号仍按严格策略校验。
        if args.require_abi == 'arm64-v8a':
            kind = 'arm64'
        else:
            fail('请通过 --kind 指定 APK 类型（universal / arm64 / debug）')
    summary = verify_apk_versions(args.apk, kind, policy)
    if args.require_abi and args.require_abi not in summary['abis']:
        fail(f"{args.apk.name} 缺少要求的 ABI {args.require_abi}（实际 {summary['abis']}）")
    print(json.dumps(summary, ensure_ascii=False))


if __name__ == '__main__':
    main()
