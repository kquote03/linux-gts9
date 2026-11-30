// SPDX-License-Identifier: GPL-2.0-only
/*
 * Read-only probe: does any layer of the SM-X716B firmware (Gunyah/"hypx"
 * at EL2, or QTEE at EL3) claim to implement the Qualcomm "EL2 switch /
 * exit Gunyah" SiP call that U-Boot's CONFIG_QCOM_EL2_GUNYAH_EXIT_SUPPORT
 * issues (TZ_EL2_SWITCH_SMC_ID = 0x02000121, w1 = 0x23, w2 = w3 = 0,
 * w4 = 1 "exit Gunyah")?
 *
 * This module NEVER issues 0x02000121 itself.  It only asks the standard
 * Qualcomm SCM "is call available" service (SVC_INFO 0x06 / cmd 0x01,
 * SMC ID 0x02000601) about it, exactly the query Linux's own qcom_scm
 * driver already makes at boot for other IDs (__qcom_scm_is_call_available).
 *
 * Static analysis of this device's hyp image (sha256 1e6e87c7...) shows the
 * hypervisor's SiP dispatcher answers 0x02000601 from its own 44-entry SMC
 * table (0x02000121 is not in it) and, when the queried ID is not in that
 * table, forwards the unmodified query to TZ.  So the answer printed here
 * is "hyp table OR TZ" and covers both places the call could live.
 *
 * Controls, so the result is interpretable:
 *   0x0200010f  TZ milestone / 32-bit switch (EnvDxe issues it)    expect 1
 *   0x02000c16  hyp_assign (answered from the hypervisor's table)  expect 1
 *   0x020001ff  unassigned SVC_BOOT command                        expect 0
 *
 * Why the real call is not tried from Linux: even if it existed it must be
 * made by a bootloader with one CPU online and before any HLOS state
 * depends on Gunyah (public Gunyah's boot_hypervisor_handover panics with
 * more than one CPU on); Linux cannot adopt EL2 after boot anyway, KVM is
 * decided by the EL the kernel was entered at.  A boot.img shim would be
 * the only sane place, and only if this probe prints available=1.
 *
 * Build/sign/load: same recipe as kernel/modules/gunyah-identify-probe
 * (docs/porting-log.md Session 28): make -C <kernel build dir> M=$PWD
 * LLVM=1 ARCH=arm64 modules; scripts/sign-file sha512 signing_key.pem
 * signing_key.x509 x716_gunyah_el2_exit_probe.ko; insmod; dmesg | grep
 * x716-el2exit; rmmod.
 */

#include <linux/arm-smccc.h>
#include <linux/kernel.h>
#include <linux/module.h>

#define X716_SCM_IS_CALL_AVAIL						\
	ARM_SMCCC_CALL_VAL(ARM_SMCCC_STD_CALL, ARM_SMCCC_SMC_64,	\
			   ARM_SMCCC_OWNER_SIP, 0x0601)
/* QCOM_SCM_ARGS(1): one value argument. */
#define X716_SCM_ARGINFO_1_VAL		0x1UL
/* qcom_scm-smc.c: yielding call was preempted, re-issue with a0 = 1. */
#define X716_SCM_INTERRUPTED		1UL
#define X716_SCM_MAX_RESUMES		64

/* 32-bit SMC ID form, as qcom_scm passes it to IS_CALL_AVAIL. */
#define X716_SIP_ID(svc, cmd)						\
	((ARM_SMCCC_OWNER_SIP << ARM_SMCCC_OWNER_SHIFT) |		\
	 (((svc) & 0xff) << 8) | ((cmd) & 0xff))

static const struct {
	u32 id;
	const char *what;
} x716_queries[] = {
	{ X716_SIP_ID(0x01, 0x21), "EL2 switch / exit Gunyah (target)" },
	{ X716_SIP_ID(0x01, 0x0f), "TZ milestone 32/64 switch (expect 1)" },
	{ X716_SIP_ID(0x0c, 0x16), "hyp_assign (expect 1)" },
	{ X716_SIP_ID(0x01, 0xff), "unassigned (expect 0)" },
};

static_assert(X716_SIP_ID(0x01, 0x21) == 0x02000121);

static void x716_is_call_available(u32 id, struct arm_smccc_res *res)
{
	struct arm_smccc_quirk quirk = { .id = ARM_SMCCC_QUIRK_QCOM_A6 };
	unsigned long a0 = X716_SCM_IS_CALL_AVAIL;
	int resumes = 0;

	quirk.state.a6 = 0;
	do {
		arm_smccc_smc_quirk(a0, X716_SCM_ARGINFO_1_VAL, id, 0, 0, 0,
				    quirk.state.a6, 0, res, &quirk);
		if (res->a0 != X716_SCM_INTERRUPTED)
			break;
		a0 = res->a0;
	} while (++resumes < X716_SCM_MAX_RESUMES);
}

static int __init x716_el2exit_probe_init(void)
{
	struct arm_smccc_res res;
	unsigned int i;

	if (arm_smccc_1_1_get_conduit() != SMCCC_CONDUIT_SMC) {
		pr_warn("x716-el2exit: SMCCC conduit is not SMC; not probing\n");
		return -ENODEV;
	}

	for (i = 0; i < ARRAY_SIZE(x716_queries); i++) {
		memset(&res, 0, sizeof(res));
		x716_is_call_available(x716_queries[i].id, &res);
		pr_info("x716-el2exit: IS_CALL_AVAIL(%#010x) %s: ret=%#lx available=%#lx (a2=%#lx a3=%#lx)\n",
			x716_queries[i].id, x716_queries[i].what,
			res.a0, res.a1, res.a2, res.a3);
	}
	pr_info("x716-el2exit: done; 0x02000121 was only queried, never called\n");
	return 0;
}

static void __exit x716_el2exit_probe_exit(void)
{
}

module_init(x716_el2exit_probe_init);
module_exit(x716_el2exit_probe_exit);

MODULE_DESCRIPTION("Read-only SM-X716B probe for the Qualcomm EL2-switch (Gunyah exit) SMC");
MODULE_LICENSE("GPL");
