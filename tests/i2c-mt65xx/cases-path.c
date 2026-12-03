// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - which path each message shape takes on the MT8901 (FIFO or DMA), that the
 * data arrives whole, and what the FIFO path leaves in the registers. Also: every other
 * compatible sends everything by DMA, with no reset (traces.c compares them with stock).
 */

static const struct { const char *shape; int ret; const char *paths; } mt8901_shapes[] = {
	/* zero length: the DMA path, where i2c_get_dma_safe_msg_buf() gives no buffer */
	{ "r0", -ENOMEM, "none" },
	{ "w0", -ENOMEM, "none" },
	{ "w16 r0", -ENOMEM, "none" },
	{ "w0 r4", -ENOMEM, "none" },
	/* reads of any length: the FIFO */
	{ "r1", 1, "fifo" }, { "r15", 1, "fifo" }, { "r16", 1, "fifo" }, { "r17", 1, "fifo" },
	{ "r65535", 1, "fifo" }, { "r40s", 1, "fifo" },
	/* writes: the FIFO up to 16 bytes, DMA above */
	{ "w1", 1, "fifo" }, { "w15", 1, "fifo" }, { "w16", 1, "fifo" }, { "w17", 1, "dma" },
	{ "w65535", 1, "dma" }, { "w20s", 1, "dma" },
	/* write-then-read: one bus message, by what it writes */
	{ "w1 r1", 2, "fifo" }, { "w16 r16", 2, "fifo" }, { "w16 r17", 2, "fifo" },
	{ "w16s r300s", 2, "fifo" }, { "w17 r17", 2, "dma" }, { "w17 r1", 2, "dma" },
};

/* The DMA channel's registers, but RST (init_hw's), before and after a FIFO-only transfer */
static bool dma_untouched(const u32 *before)
{
	for (size_t i = 0; i < sizeof(F.dma) / sizeof(*F.dma); i++)
		if (i != OFFSET_RST / 4 && F.dma[i] != before[i])
			return false;
	return !F.en;
}

static void cases_path(void)
{
	for (size_t i = 0; i < sizeof(mt8901_shapes) / sizeof(*mt8901_shapes); i++) {
		struct xfer x;
		u32 dma_before[sizeof(F.dma) / sizeof(*F.dma)];
		int ret;

		snprintf(scenario, sizeof(scenario), "MT8901, %s", mt8901_shapes[i].shape);
		setup(mt8901());
		memcpy(dma_before, F.dma, sizeof(dma_before));
		xfer_parse(&x, mt8901_shapes[i].shape);
		ret = run(&x);
		checki("returns", mt8901_shapes[i].ret, ret);
		check("path of each bus message", mt8901_shapes[i].paths, paths());
		check("data", ret > 0 ? "ok" : "-", ret > 0 ? data_ok(&x) : "-");
		check("nothing held, nothing misused", "bounces=0 maps=0 bad=", leftovers());
		/* one reset, before the message */
		checki("controller resets", 1, F.resets);
		check("the reset comes before any message", "reset", first_of("reset", "start"));
		if (!strstr(paths(), "dma") && ret > 0) {
			check("DMA channel untouched", "yes", dma_untouched(dma_before) ? "yes" : "no");
			check("CONTROL as init_hw left it, DMA on (but RS and DIR_CHANGE)", "yes",
			      (F.reg[OFFSET_CONTROL] & ~(I2C_CONTROL_RS | I2C_CONTROL_DIR_CHANGE)) == control_after_init ?
			      "yes" : "no");
			/* as the DMA path writes it: RS_TRANSFER stays set where it wasn't enabled */
			checki("interrupts masked again", 0, F.reg[OFFSET_INTR_MASK] &
			       (I2C_TRANSAC_COMP | I2C_ACKERR | I2C_HS_NACKERR | I2C_ARB_LOST |
				(x.n == 2 && !strcmp(paths(), "fifo") ? 0 : I2C_RS_TRANSFER)));
		}
		xfer_free(&x);
	}

	/* Every other compatible: DMA for everything, no reset before a transfer */
	for (const struct of_device_id *m = mtk_i2c_of_match; m->compatible; m++) {
		char got[64] = "";

		snprintf(scenario, sizeof(scenario), "%s, every shape", m->compatible);
		for (size_t i = 0; i < sizeof(mt8901_shapes) / sizeof(*mt8901_shapes); i++) {
			struct xfer x;

			setup(m->data);
			xfer_parse(&x, mt8901_shapes[i].shape);
			run(&x);
			if (strstr(paths(), "fifo"))
				snprintf(got, sizeof(got), "fifo for %s", mt8901_shapes[i].shape);
			else if (F.resets)
				snprintf(got, sizeof(got), "a reset for %s", mt8901_shapes[i].shape);
			xfer_free(&x);
		}
		check("DMA only, no reset", "", got);
	}
}
