"""versionCode 策略与防回退校验的负向/正向单元测试（CI 与本地均可运行）。"""
import json
import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import version_policy as vp  # noqa: E402


class VersionPolicyTest(unittest.TestCase):
    def test_formula_is_stable_and_monotonic(self):
        self.assertEqual(vp.compute_version_code('6.1.4'), 6010400)
        self.assertEqual(vp.compute_version_code('6.1.5'), 6010500)
        self.assertEqual(vp.compute_version_code('6.2.0'), 6020000)
        self.assertEqual(vp.compute_version_code('7.0.0'), 7000000)
        self.assertGreater(vp.compute_version_code('6.1.4'), 62103)
        self.assertGreater(vp.compute_version_code('6.1.5'), vp.compute_version_code('6.1.4'))
        self.assertEqual(vp.compute_version_code('6.1.4') % 100, 0)

    def test_out_of_range_versions_are_rejected(self):
        with self.assertRaises(vp.VersionPolicyError):
            vp.compute_version_code('6.100.0')
        with self.assertRaises(vp.VersionPolicyError):
            vp.compute_version_code('6.1.100')
        with self.assertRaises(vp.VersionPolicyError):
            vp.compute_version_code('2100.0.0')

    def test_release_pair_rejects_split_abi_offset(self):
        # ARM64 独立包沿用旧 --split-per-abi 偏移（+2000）必须被拒绝。
        with self.assertRaises(vp.VersionPolicyError):
            vp.assert_release_pair(6010400, 6012400, 6010400, 62103)
        with self.assertRaises(vp.VersionPolicyError):
            vp.assert_release_pair(6010400, 6010401, 6010400, 62103)
        with self.assertRaises(vp.VersionPolicyError):
            vp.assert_release_pair(6010400, 6010400, 6010400, 6210400)

    def test_release_pair_accepts_matching_codes_above_baseline(self):
        vp.assert_release_pair(6010400, 6010400, 6010400, 62103)
        # 发布后基线更新为 6.1.4 时，校验已发布产物仍然通过。
        vp.assert_release_pair(6010400, 6010400, 6010400, 6010400)

    def _policy_fixture(self, pubspec_version, baseline_version, baseline_code):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = Path(tmp.name)
        pub = root / 'pubspec.yaml'
        base = root / 'baseline.json'
        name, _, code = pubspec_version.partition('+')
        pub.write_text(
            f'name: test\ndescription: "WaySpace {name} — test"\nversion: {name}+{code}\n',
            encoding='utf-8',
        )
        base.write_text(
            json.dumps(
                {
                    'highest_released_version': baseline_version,
                    'highest_released_version_code': baseline_code,
                }
            ),
            encoding='utf-8',
        )
        return pub, base

    def test_current_repository_policy_passes(self):
        summary = vp.check_policy()
        self.assertTrue(summary['ok'])
        self.assertGreaterEqual(summary['versionCode'], 6010400)
        self.assertGreater(summary['versionCode'], 62103)

    def test_policy_rejects_mismatched_pubspec_code(self):
        pub, base = self._policy_fixture('6.1.4+62103', '6.1.3', 62103)
        with self.assertRaises(vp.VersionPolicyError):
            vp.check_policy(pub, base)

    def test_policy_rejects_baseline_regression(self):
        pub, base = self._policy_fixture('6.1.4+6010400', '6.1.4', 6010400)
        self.assertTrue(vp.check_policy(pub, base)['ok'])
        pub2, base2 = self._policy_fixture('6.1.3+6010300', '6.1.4', 6010400)
        with self.assertRaises(vp.VersionPolicyError):
            vp.check_policy(pub2, base2)

    def test_policy_rejects_lower_code_than_highest_released(self):
        # 版本号更大但 versionCode 低于历史已发布最高值（例如旧版 ARM64 62103 之后误写小值）。
        pub, base = self._policy_fixture('6.1.4+6010400', '6.1.3', 9000000)
        with self.assertRaises(vp.VersionPolicyError):
            vp.check_policy(pub, base)

    def test_policy_rejects_description_version_mismatch(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        pub = Path(tmp.name) / 'pubspec.yaml'
        base = Path(tmp.name) / 'baseline.json'
        pub.write_text(
            'name: test\ndescription: "WaySpace 6.1.3 — test"\nversion: 6.1.4+6010400\n',
            encoding='utf-8',
        )
        base.write_text(
            json.dumps({'highest_released_version': '6.1.3', 'highest_released_version_code': 62103}),
            encoding='utf-8',
        )
        with self.assertRaises(vp.VersionPolicyError):
            vp.check_policy(pub, base)

    def test_version_comparison_helpers(self):
        self.assertTrue(vp.is_newer_version('6.1.4', '6.1.3'))
        self.assertFalse(vp.is_newer_version('6.1.3', '6.1.3'))
        self.assertFalse(vp.is_newer_version('6.1.2', '6.1.3'))


if __name__ == '__main__':
    unittest.main()
