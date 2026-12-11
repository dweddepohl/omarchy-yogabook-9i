// SPDX-License-Identifier: GPL-2.0
// Yoga Book 9 (17ef:6161, touch interface): declare the undocumented report 80 that the
// MCU sends while its touchpad mode (OSKP 0x25 01) is on, so hid-core passes it to hidraw
// instead of dropping it. Appends one vendor collection; nothing else changes.
#include "vmlinux.h"
#include <bpf/bpf_helpers.h>
#include <bpf/bpf_tracing.h>

#ifndef HID_ID
#define HID_ID 0
#endif

extern __u8 *hid_bpf_get_data(struct hid_bpf_ctx *ctx, unsigned int offset, const size_t sz) __ksym;

static const __u8 extra[] = {
	0x06, 0x00, 0xff,       // Usage Page (Vendor 0xFF00)
	0x09, 0x50,             // Usage (0x50)
	0xa1, 0x01,             // Collection (Application)
	0x85, 0x50,             //   Report ID (80)
	0x09, 0x51,             //   Usage (0x51)
	0x15, 0x00,             //   Logical Minimum (0)
	0x26, 0xff, 0x00,       //   Logical Maximum (255)
	0x75, 0x08,             //   Report Size (8)
	0x95, 0x1f,             //   Report Count (31)
	0x81, 0x02,             //   Input (Data,Var,Abs)
	0xc0,                   // End Collection
};

SEC("struct_ops/hid_rdesc_fixup")
int BPF_PROG(yb9_rdesc_fixup, struct hid_bpf_ctx *hctx)
{
	__u8 *data = hid_bpf_get_data(hctx, 0, 4096);
	unsigned int size = hctx->size;

	if (!data || size < 16 || size > 4096 - sizeof(extra))
		return 0;
	/* already patched? the last item would be our End Collection after Input */
	if (data[size - 1] == 0xc0 && size >= 3 && data[size - 3] == 0x81 && data[size - 4] == 0x1f)
		return 0;
	for (int i = 0; i < sizeof(extra); i++)
		data[(size + i) & 4095] = extra[i];
	return size + sizeof(extra);
}

SEC(".struct_ops.link")
struct hid_bpf_ops yb9_report80 = {
	.hid_id = HID_ID,
	.hid_rdesc_fixup = (void *)yb9_rdesc_fixup,
};

char _license[] SEC("license") = "GPL";
