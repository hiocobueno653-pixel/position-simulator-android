"""Reject releases with a missing map renderer/key or mismatched app version."""
import argparse
import json
import os
import re
import subprocess
import zipfile
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument('apk', type=Path)
# Retained for backward compatibility with existing workflow invocations;
# user-provided runtime AMap keys are never embedded into the APK.
parser.add_argument('--require-map-key', action='store_true')
parser.add_argument('--forbid-embedded-map-key', action='store_true')
args = parser.parse_args()
sdk = Path(os.environ.get('ANDROID_HOME') or os.environ['ANDROID_SDK_ROOT'])
aapt = sdk / 'build-tools' / '36.0.0' / ('aapt2.exe' if os.name == 'nt' else 'aapt2')
badging = subprocess.check_output([str(aapt), 'dump', 'badging', str(args.apk)], text=True, encoding='utf-8')
version, code = re.search(r'^version:\s*([\d.]+)\+(\d+)', (Path(__file__).resolve().parents[1] / 'flutter_app/pubspec.yaml').read_text(encoding='utf-8'), re.M).groups()
assert f"versionName='{version}'" in badging and f"versionCode='{code}'" in badging, 'APK version differs from pubspec'
if os.environ.get('GITHUB_REF_TYPE') == 'tag':
    assert os.environ.get('GITHUB_REF_NAME') == f'v{version}', 'Release tag differs from APK version'
with zipfile.ZipFile(args.apk) as apk:
    maps = [p for p in apk.namelist() if p.startswith('lib/') and 'AMapSDK_MAP' in p]
    assert any('/arm64-v8a/' in p for p in maps), 'AMap ARM64 renderer missing; a coordinate canvas is not a map'
    assert not any(p.endswith(('.jks', '.keystore', 'signing.properties', 'amap.properties')) for p in apk.namelist()), 'Private build configuration packaged'
manifest = subprocess.check_output([str(aapt), 'dump', 'xmltree', str(args.apk), '--file', 'AndroidManifest.xml'], text=True, encoding='utf-8')
lines = manifest.splitlines()
key_configured = False
for i, line in enumerate(lines):
    if 'com.amap.api.v2.apikey' in line:
        for following in lines[i+1:i+4]:
            if 'android:value' in following and re.search(r'\b[0-9a-fA-F]{32}\b', following):
                key_configured = True
assert not key_configured, 'APK must not embed a built-in AMap Android key'
print(json.dumps({'version': version, 'code': int(code), 'map_abis': sorted({p.split('/')[1] for p in maps}), 'map_key_configured': key_configured}))
