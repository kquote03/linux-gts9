#!/usr/bin/env python3
"""Focused enforcement regressions; run with Python's standard library."""
import importlib.util
from pathlib import Path
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location('verify', ROOT / 'scripts/verify-kernel-fragments.py')
verify = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verify)


class ConfigTests(unittest.TestCase):
    def test_resolution_and_conflicts(self):
        with tempfile.TemporaryDirectory() as tmp:
            config, first, second = [Path(tmp) / name for name in ['config', 'first', 'second']]
            config.write_text('CONFIG_A=y\n# CONFIG_B is not set\n')
            first.write_text('CONFIG_A=y\nCONFIG_B=n\n')
            self.assertEqual(verify.verify(config, [first]), [])
            second.write_text('CONFIG_A=m\nCONFIG_MISSING=y\n')
            self.assertEqual(len(verify.verify(config, [first, second])), 3)
            config.write_text('CONFIG_A=m\n# CONFIG_B is not set\n')
            self.assertEqual(len(verify.verify(config, [first])), 1)

    def test_ufs_rule_scope(self):
        rule = (ROOT / 'rootfs/overlay-common/usr/lib/udev/rules.d/61-gts9-ufs-scheduler.rules').read_text()
        for required in ['ENV{DEVTYPE}=="disk"', 'DRIVERS=="ufshcd-qcom"',
                         'PROGRAM="/usr/libexec/gts9-is-x716"', 'ATTR{queue/scheduler}="bfq"']:
            self.assertIn(required, rule)
        self.assertNotIn('KERNEL=="sd', rule)
        self.assertIn("grep -qx 'samsung,gts9-5g'", (ROOT / 'rootfs/overlay-common/usr/libexec/gts9-is-x716').read_text())

    def test_opt10_profile(self):
        import subprocess
        import sys
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / 'opt10.fragment'
            subprocess.run([sys.executable, str(ROOT / 'scripts/kernel-optimization-profile.py'), 'opt10',
                            str(ROOT / 'kernel/config/config-x716-optimized.fragment'), str(out)], check=True)
            wanted = verify.parse(out)
            self.assertEqual(wanted['CONFIG_LOCALVERSION'], '"-x716-opt-10"')
            for key, value in {'CONFIG_PREEMPT': 'y', 'CONFIG_PREEMPT_DYNAMIC': 'y', 'CONFIG_HZ_250': 'y',
                               'CONFIG_LTO_NONE': 'y', 'CONFIG_CPU_IDLE_GOV_TEO': 'y',
                               'CONFIG_CPU_IDLE_GOV_MENU': 'y', 'CONFIG_RCU_NOCB_CPU_DEFAULT_ALL': 'y',
                               'CONFIG_RCU_LAZY': 'y', 'CONFIG_NR_CPUS': '8', 'CONFIG_NUMA': 'n',
                               'CONFIG_TRANSPARENT_HUGEPAGE_MADVISE': 'y'}.items():
                self.assertEqual(wanted[key], value, key)
            self.assertNotIn('LTO_CLANG', out.read_text())


    def test_opt11_profile_differs_from_opt10_only_in_release(self):
        import subprocess
        import sys
        src = str(ROOT / 'kernel/config/config-x716-optimized.fragment')
        with tempfile.TemporaryDirectory() as tmp:
            outs = {}
            for profile in ('opt10', 'opt11'):
                outs[profile] = Path(tmp) / f'{profile}.fragment'
                subprocess.run([sys.executable, str(ROOT / 'scripts/kernel-optimization-profile.py'), profile,
                                src, str(outs[profile])], check=True)
            ten, eleven = verify.parse(outs['opt10']), verify.parse(outs['opt11'])
            self.assertEqual(eleven['CONFIG_LOCALVERSION'], '"-x716-opt-11"')
            self.assertEqual({k: v for k, v in ten.items() if k != 'CONFIG_LOCALVERSION'},
                             {k: v for k, v in eleven.items() if k != 'CONFIG_LOCALVERSION'})
        script = (ROOT / 'scripts/build-mainline-kernel.sh').read_text()
        self.assertIn('opt10|opt11|opt11b) KCFLAGS="${KCFLAGS:+$KCFLAGS }-mtune=cortex-a715"', script)

    def test_opt11b_profile_adds_only_wifi_user_country_hints(self):
        import subprocess
        import sys
        src = str(ROOT / 'kernel/config/config-x716-optimized.fragment')
        with tempfile.TemporaryDirectory() as tmp:
            outs = {}
            for profile in ('opt11', 'opt11b'):
                outs[profile] = Path(tmp) / f'{profile}.fragment'
                subprocess.run([sys.executable, str(ROOT / 'scripts/kernel-optimization-profile.py'), profile,
                                src, str(outs[profile])], check=True)
            eleven, eleven_b = verify.parse(outs['opt11']), verify.parse(outs['opt11b'])
            self.assertEqual(eleven_b['CONFIG_LOCALVERSION'], '"-x716-opt-11b"')
            added = {k: v for k, v in eleven_b.items() if k not in eleven}
            self.assertEqual(added, {'CONFIG_EXPERT': 'y', 'CONFIG_CFG80211_CERTIFICATION_ONUS': 'y',
                                     'CONFIG_ATH_REG_DYNAMIC_USER_REG_HINTS': 'y',
                                     'CONFIG_ATH_REG_DYNAMIC_USER_CERT_TESTING': 'n',
                                     'CONFIG_CFG80211_REG_CELLULAR_HINTS': 'n',
                                     'CONFIG_CFG80211_REG_RELAX_NO_IR': 'n'})
            self.assertEqual({k: v for k, v in eleven.items() if k != 'CONFIG_LOCALVERSION'},
                             {k: v for k, v in eleven_b.items() if k in eleven and k != 'CONFIG_LOCALVERSION'})
        script = (ROOT / 'scripts/build-mainline-kernel.sh').read_text()
        self.assertIn("s33_glob='ath11k-s33-0[023]*.patch'", script)
        self.assertTrue(list((ROOT / 'kernel/patches').glob('ath11k-s33-03*.patch')))


if __name__ == '__main__':
    unittest.main()
