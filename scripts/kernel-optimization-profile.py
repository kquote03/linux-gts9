#!/usr/bin/env python3
"""Emit a fully verifiable comparison profile with a unique module release."""
from pathlib import Path
import sys

PROFILES = ('baseline', 'hz1000', 'slice400', 'hz1000-slice400', 'opt10', 'opt11', 'opt11b')

# Kernel #10 "optimized" (Session 32): idle/RCU/preemption/topology changes on
# top of the #9 baseline. Everything else (HZ=250, PREEMPT full by default,
# CFI/BTI/PAC/SCS, LTO_NONE, all patches) is inherited unchanged. Every line
# lands in optimization.fragment, so verify-kernel-fragments.py checks each
# one against the resolved .config. The build script also appends
# -mtune=cortex-a715 to KCFLAGS for this profile.
#
# opt11 (Session 33): identical to opt10 except the module release
# (-x716-opt-11), so a kernel carrying extra patches (GTS9_WIFI_S33=1) gets
# its own /usr/lib/modules directory next to #10's.
#
# opt11b (Session 33, kernel #11b): opt11 plus cfg80211 user country hints
# for ath11k. ath11k's phy is self-managed and ignores "iw reg set" unless
# ATH_REG_DYNAMIC_USER_REG_HINTS is set; that symbol depends on
# CFG80211_CERTIFICATION_ONUS, which depends on EXPERT (EXPERT only makes
# prompts visible, defaults are unchanged). With it, gts9-wifi-country sets
# the country from the timezone at boot, so the firmware no longer starts on
# the board-file default (US) and switches by 11d mid-connection
# (docs/porting-log.md, Session 33). CERTIFICATION_ONUS's other options
# (REG_CELLULAR_HINTS, REG_RELAX_NO_IR) stay off.
WIFI_USER_REG = """
# opt11b: ath11k accepts cfg80211 user country hints
CONFIG_EXPERT=y
CONFIG_CFG80211_CERTIFICATION_ONUS=y
CONFIG_ATH_REG_DYNAMIC_USER_REG_HINTS=y
CONFIG_ATH_REG_DYNAMIC_USER_CERT_TESTING=n
CONFIG_CFG80211_REG_CELLULAR_HINTS=n
CONFIG_CFG80211_REG_RELAX_NO_IR=n
"""

OPT10 = """
# opt10: kernel #10 optimized profile
CONFIG_CPU_IDLE_GOV_MENU=y
CONFIG_CPU_IDLE_GOV_TEO=y
CONFIG_RCU_EXPERT=y
CONFIG_RCU_NOCB_CPU=y
CONFIG_RCU_NOCB_CPU_DEFAULT_ALL=y
CONFIG_RCU_LAZY=y
CONFIG_NR_CPUS=8
CONFIG_NUMA=n
CONFIG_TRANSPARENT_HUGEPAGE=y
CONFIG_TRANSPARENT_HUGEPAGE_ALWAYS=n
CONFIG_TRANSPARENT_HUGEPAGE_MADVISE=y
"""

profile, source, output = sys.argv[1:]
if profile not in PROFILES:
    sys.exit('unknown KERNEL_PROFILE')
s = Path(source).read_text()
release = {'opt10': '10', 'opt11': '11', 'opt11b': '11b'}.get(profile, profile)
s = s.replace('CONFIG_LOCALVERSION="-x716-opt"', f'CONFIG_LOCALVERSION="-x716-opt-{release}"')
if 'hz1000' in profile:
    s = s.replace('CONFIG_HZ_250=y', 'CONFIG_HZ_250=n').replace('CONFIG_HZ_1000=n', 'CONFIG_HZ_1000=y')
if 'slice400' in profile:
    s = s.replace('CONFIG_X716_SCHED_BASE_SLICE_NS=700000', 'CONFIG_X716_SCHED_BASE_SLICE_NS=400000')
if profile in ('opt10', 'opt11', 'opt11b'):
    s = s.replace('CONFIG_PREEMPT_DYNAMIC=n', 'CONFIG_PREEMPT_DYNAMIC=y') + OPT10
if profile == 'opt11b':
    s += WIFI_USER_REG
Path(output).write_text(s)
