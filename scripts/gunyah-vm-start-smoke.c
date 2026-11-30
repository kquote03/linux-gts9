// SPDX-License-Identifier: GPL-2.0-only
/*
 * Minimal guest-launch probe for the Linux Gunyah VM manager.
 *
 * Unlike gunyah-smoke.c, this DOES call GH_VM_START. The "guest" is 16
 * bytes of raw AArch64 machine code (no ELF, no DTB content, no Linux
 * boot protocol): mov x0,#0x84000008 (PSCI SYSTEM_OFF function id);
 * hvc #0; b . -- so a successful boot proves Gunyah/RM accepted and
 * scheduled a completely bare, unsigned guest, without needing any real
 * kernel image. If the RM rejects VM_CONFIGURE/VM_INIT (as documented for
 * the sibling Tab S9 Ultra's firmware), that failure is reported here with
 * Linux's errno and is also visible as a dev_warn() in dmesg from
 * gh_vm_start() in drivers/virt/gunyah/vm_mgr.c ("Failed to configure VM"
 * / "Failed to initialize VM" / "Failed to start VM").
 *
 * This DOES start a VM (unlike gunyah-smoke.c) -- kept as a separate,
 * distinctly-named program on purpose so nobody runs it by accident
 * expecting the non-destructive probe's guarantees.
 */

#define _GNU_SOURCE

#include <errno.h>
#include <fcntl.h>
#include <getopt.h>
#include <inttypes.h>
#include <linux/ioctl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>

#define GH_IOCTL_TYPE 'G'
#define GH_CREATE_VM _IO(GH_IOCTL_TYPE, 0x0)

enum gh_mem_flags {
	GH_MEM_ALLOW_READ = 1UL << 0,
	GH_MEM_ALLOW_WRITE = 1UL << 1,
	GH_MEM_ALLOW_EXEC = 1UL << 2,
};

struct gh_userspace_memory_region {
	uint32_t label;
	uint32_t flags;
	uint64_t guest_phys_addr;
	uint64_t memory_size;
	uint64_t userspace_addr;
};

#define GH_VM_SET_USER_MEM_REGION \
	_IOW(GH_IOCTL_TYPE, 0x1, struct gh_userspace_memory_region)

#define GH_ANDROID_IOCTL_TYPE 'A'
#define GH_VM_ANDROID_LEND_USER_MEM \
	_IOW(GH_ANDROID_IOCTL_TYPE, 0x11, struct gh_userspace_memory_region)

struct gh_vm_dtb_config {
	uint64_t guest_phys_addr;
	uint64_t size;
};

#define GH_VM_SET_DTB_CONFIG _IOW(GH_IOCTL_TYPE, 0x2, struct gh_vm_dtb_config)
#define GH_VM_START _IO(GH_IOCTL_TYPE, 0x3)

enum gh_fn_type {
	GH_FN_VCPU = 1,
};

struct gh_fn_vcpu_arg {
	uint32_t id;
};

struct gh_fn_desc {
	uint32_t type;
	uint32_t arg_size;
	uint64_t arg;
};

#define GH_VM_ADD_FUNCTION _IOW(GH_IOCTL_TYPE, 0x4, struct gh_fn_desc)
#define GH_VCPU_RUN _IO(GH_IOCTL_TYPE, 0x5)
#define GH_VCPU_MMAP_SIZE _IO(GH_IOCTL_TYPE, 0x6)

enum gh_vm_status {
	GH_VM_STATUS_LOAD_FAILED = 1,
	GH_VM_STATUS_EXITED = 2,
	GH_VM_STATUS_CRASHED = 3,
};

#define GH_VM_MAX_EXIT_REASON_SIZE 8u

struct gh_vm_exit_info {
	uint16_t type;
	uint16_t padding;
	uint32_t reason_size;
	uint8_t reason[GH_VM_MAX_EXIT_REASON_SIZE];
};

enum gh_vcpu_exit {
	GH_VCPU_EXIT_UNKNOWN,
	GH_VCPU_EXIT_MMIO,
	GH_VCPU_EXIT_STATUS,
};

struct gh_vcpu_run {
	uint8_t immediate_exit;
	uint8_t padding[7];
	uint32_t exit_reason;
	union {
		struct {
			uint64_t phys_addr;
			uint8_t data[8];
			uint32_t len;
			uint8_t is_write;
		} mmio;
		struct {
			enum gh_vm_status status;
			struct gh_vm_exit_info exit_info;
		} status;
	};
};

/* mov x0, #0x84000008 (PSCI SYSTEM_OFF); hvc #0; b . */
static const uint8_t guest_payload[] = {
	0x00, 0x01, 0x80, 0xd2, 0x00, 0x80, 0xb0, 0xf2,
	0x02, 0x00, 0x00, 0xd4, 0x00, 0x00, 0x00, 0x14,
};

static void usage(FILE *stream, const char *name)
{
	fprintf(stream,
		"Usage: %s --i-will-start-a-vm [--device PATH] [--memory-mib N]\n"
		"\n"
		"Creates a VM, loads a 16-byte bare AArch64 payload (PSCI\n"
		"SYSTEM_OFF via hvc #0) at a free GPA, and calls GH_VM_START.\n"
		"Prints the exact ioctl failure point and errno if the resource\n"
		"manager rejects the guest.\n",
		name);
}

static int fail_errno(const char *operation)
{
	fprintf(stderr, "FAIL %-24s errno=%d (%s)\n", operation, errno,
		strerror(errno));
	return EXIT_FAILURE;
}

int main(int argc, char **argv)
{
	static const struct option options[] = {
		{ "device", required_argument, NULL, 'd' },
		{ "memory-mib", required_argument, NULL, 'r' },
		{ "i-will-start-a-vm", no_argument, NULL, 'y' },
		{ "help", no_argument, NULL, 'h' },
		{ NULL, 0, NULL, 0 },
	};
	/*
	 * 0x80000000 (the conventional ARM64 guest RAM base copied from the
	 * sibling Ultra port's smoke test) collides with this device's own
	 * SoC-reserved hypervisor carveout (`80000000-80dfffff : reserved`
	 * in /proc/iomem, matching sm8550.dtsi's hyp_mem reservation) --
	 * lending/sharing that range to a guest is expected to be denied
	 * regardless of any VMID policy. Use a GPA inside a large free
	 * "System RAM" window instead (confirmed via /proc/iomem on this
	 * device: bab00000-d4a7ffff).
	 */
	const uint64_t guest_phys_addr = UINT64_C(0xc0000000);
	const char *device = "/dev/gunyah";
	uint64_t memory_mib = 16;
	uint64_t memory_size;
	void *memory = MAP_FAILED;
	void *run_page = MAP_FAILED;
	long run_size = 0;
	int confirmed = 0;
	int manager_fd = -1;
	int vm_fd = -1;
	int vcpu_fd = -1;
	int option;
	int result = EXIT_FAILURE;

	while ((option = getopt_long(argc, argv, "d:r:yh", options, NULL)) != -1) {
		char *end = NULL;
		uint64_t value;

		switch (option) {
		case 'd':
			device = optarg;
			break;
		case 'r':
			errno = 0;
			value = strtoull(optarg, &end, 0);
			if (errno || !end || *end) {
				fprintf(stderr, "invalid numeric argument: %s\n", optarg);
				return EXIT_FAILURE;
			}
			memory_mib = value;
			break;
		case 'y':
			confirmed = 1;
			break;
		case 'h':
			usage(stdout, argv[0]);
			return EXIT_SUCCESS;
		default:
			usage(stderr, argv[0]);
			return EXIT_FAILURE;
		}
	}

	if (!confirmed) {
		fprintf(stderr, "refusing to run without --i-will-start-a-vm\n");
		usage(stderr, argv[0]);
		return EXIT_FAILURE;
	}
	if (optind != argc || memory_mib == 0 || memory_mib > 4096) {
		usage(stderr, argv[0]);
		return EXIT_FAILURE;
	}
	memory_size = memory_mib * UINT64_C(1024) * 1024;

	manager_fd = open(device, O_RDWR | O_CLOEXEC);
	if (manager_fd < 0)
		return fail_errno("open manager");
	printf("PASS %-24s %s fd=%d\n", "open manager", device, manager_fd);

	vm_fd = ioctl(manager_fd, GH_CREATE_VM, 0UL);
	if (vm_fd < 0) {
		fail_errno("GH_CREATE_VM");
		goto out;
	}
	printf("PASS %-24s vmfd=%d\n", "GH_CREATE_VM", vm_fd);

	memory = mmap(NULL, memory_size, PROT_READ | PROT_WRITE,
		      MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
	if (memory == MAP_FAILED) {
		fail_errno("mmap guest RAM");
		goto out;
	}
	memcpy(memory, guest_payload, sizeof(guest_payload));

	{
		struct gh_userspace_memory_region region = {
			.label = 0,
			.flags = GH_MEM_ALLOW_READ | GH_MEM_ALLOW_WRITE |
				 GH_MEM_ALLOW_EXEC,
			.guest_phys_addr = guest_phys_addr,
			.memory_size = memory_size,
			.userspace_addr = (uintptr_t)memory,
		};

		/*
		 * Try an exclusive lend first (single ACL entry, host loses
		 * access once the guest owns it) and fall back to a shared
		 * mapping (host keeps access) only if the RM refuses lend --
		 * some firmware policies allow one but not the other.
		 */
		if (ioctl(vm_fd, GH_VM_ANDROID_LEND_USER_MEM, &region) == 0) {
			printf("PASS %-24s gpa=0x%" PRIx64 " size=%" PRIu64 " MiB (lend)\n",
			       "register guest RAM", guest_phys_addr, memory_mib);
		} else {
			fprintf(stderr, "lend failed (errno=%d %s), trying share\n",
				errno, strerror(errno));
			if (ioctl(vm_fd, GH_VM_SET_USER_MEM_REGION, &region) < 0) {
				fail_errno("GH_VM_SET_USER_MEM_REGION");
				goto out;
			}
			printf("PASS %-24s gpa=0x%" PRIx64 " size=%" PRIu64 " MiB (share)\n",
			       "register guest RAM", guest_phys_addr, memory_mib);
		}
	}

	{
		/*
		 * The RM protocol requires a DTB region even for a payload
		 * that never reads one; point it at a page of the same
		 * lent region, right after the 16-byte payload.
		 */
		struct gh_vm_dtb_config dtb = {
			.guest_phys_addr = guest_phys_addr + 0x1000,
			.size = 0x1000,
		};

		if (ioctl(vm_fd, GH_VM_SET_DTB_CONFIG, &dtb) < 0) {
			fail_errno("GH_VM_SET_DTB_CONFIG");
			goto out;
		}
	}
	printf("PASS %-24s\n", "GH_VM_SET_DTB_CONFIG");

	{
		struct gh_fn_vcpu_arg vcpu = { .id = 0 };
		struct gh_fn_desc function = {
			.type = GH_FN_VCPU,
			.arg_size = sizeof(vcpu),
			.arg = (uintptr_t)&vcpu,
		};

		vcpu_fd = ioctl(vm_fd, GH_VM_ADD_FUNCTION, &function);
		if (vcpu_fd < 0) {
			fail_errno("GH_VM_ADD_FUNCTION(vCPU)");
			goto out;
		}
	}
	printf("PASS %-24s vcpufd=%d\n", "create vCPU", vcpu_fd);

	run_size = ioctl(vcpu_fd, GH_VCPU_MMAP_SIZE, 0UL);
	if (run_size <= 0) {
		if (run_size == 0)
			errno = EPROTO;
		fail_errno("GH_VCPU_MMAP_SIZE");
		goto out;
	}

	run_page = mmap(NULL, (size_t)run_size, PROT_READ | PROT_WRITE,
			MAP_SHARED, vcpu_fd, 0);
	if (run_page == MAP_FAILED) {
		fail_errno("mmap vCPU run area");
		goto out;
	}

	/*
	 * GH_VM_START internally drives gh_rm_alloc_vmid -> gh_rm_vm_configure
	 * -> gh_rm_vm_init -> gh_rm_vm_start synchronously; a failure at any
	 * of those RM RPCs surfaces here as this ioctl's errno, and as a
	 * dev_warn() naming the exact stage in dmesg.
	 */
	if (ioctl(vm_fd, GH_VM_START, 0UL) < 0) {
		fail_errno("GH_VM_START");
		fprintf(stderr,
			"see `dmesg` for which RM stage rejected the guest "
			"(configure/init/start)\n");
		goto out;
	}
	printf("PASS %-24s\n", "GH_VM_START");

	for (int i = 0; i < 5; i++) {
		struct gh_vcpu_run *run = run_page;

		if (ioctl(vcpu_fd, GH_VCPU_RUN, 0UL) < 0) {
			fail_errno("GH_VCPU_RUN");
			goto out;
		}
		printf("PASS %-24s iteration=%d exit_reason=%u\n", "GH_VCPU_RUN",
		       i, run->exit_reason);
		if (run->exit_reason == GH_VCPU_EXIT_STATUS) {
			printf("     vm status=%u\n", run->status.status);
			break;
		}
		if (run->exit_reason == GH_VCPU_EXIT_MMIO) {
			printf("     mmio phys_addr=0x%" PRIx64 " is_write=%u len=%u\n",
			       run->mmio.phys_addr, run->mmio.is_write, run->mmio.len);
			break;
		}
	}

	printf("PASS %-24s guest was scheduled and ran\n", "vm-start-smoke");
	result = EXIT_SUCCESS;

out:
	if (run_page != MAP_FAILED)
		munmap(run_page, (size_t)run_size);
	if (vcpu_fd >= 0)
		close(vcpu_fd);
	if (vm_fd >= 0)
		close(vm_fd);
	if (memory != MAP_FAILED)
		munmap(memory, memory_size);
	if (manager_fd >= 0)
		close(manager_fd);
	return result;
}
