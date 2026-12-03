// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - what each failure returns on the MT8901, what a DMA transfer leaves when
 * its RX channel finishes late, and stock's order of unmap and reset on another compatible.
 */

static int err_case(const struct mtk_i2c_compatible *comp, const char *name, const char *shape,
		    struct outcome o, int ret)
{
	struct xfer x;
	int got;

	snprintf(scenario, sizeof(scenario), "%s, %s (%s)", comp == mt8901() ? "MT8901" : "mt8192",
		 name, shape);
	setup(comp);
	for (int i = 0; i < 8; i++)
		F.out[i] = o;
	xfer_parse(&x, shape);
	got = run(&x);
	checki("returns", ret, got);
	xfer_free(&x);
	return got;
}

static void cases_errors(void)
{
	const struct mtk_i2c_compatible *mt8192 = NULL;

	for (const struct of_device_id *m = mtk_i2c_of_match; m->compatible; m++)
		if (!strcmp(m->compatible, "mediatek,mt8192-i2c"))
			mt8192 = m->data;

	/* Every error code, by path: timeout -110, ACK error -6, no buffer -12 */
	err_case(mt8901(), "FIFO read timeout", "r4", (struct outcome){ HANG }, -ETIMEDOUT);
	err_case(mt8901(), "FIFO polled read timeout", "r40", (struct outcome){ HANG }, -ETIMEDOUT);
	err_case(mt8901(), "FIFO write timeout", "w4", (struct outcome){ HANG }, -ETIMEDOUT);
	err_case(mt8901(), "FIFO short read (F1)", "r40", (struct outcome){ SHORT, 1 }, -ETIMEDOUT);
	err_case(mt8901(), "FIFO read NACK", "r4", (struct outcome){ NACK }, -ENXIO);
	err_case(mt8901(), "FIFO polled read NACK", "r40", (struct outcome){ NACK }, -ENXIO);
	err_case(mt8901(), "FIFO write NACK", "w4", (struct outcome){ NACK }, -ENXIO);
	err_case(mt8901(), "FIFO write-then-read NACK", "w16 r40", (struct outcome){ NACK }, -ENXIO);
	check("the read's bytes never waited for", "", strstr(bads, "empty") ? bads : "");
	err_case(mt8901(), "DMA write NACK", "w17", (struct outcome){ NACK }, -ENXIO);
	err_case(mt8901(), "DMA write-then-read NACK", "w17 r4", (struct outcome){ NACK }, -ENXIO);
	check("nothing held after a NACK", "bounces=0 maps=0 bad=", leftovers());
	err_case(mt8901(), "DMA write timeout", "w17", (struct outcome){ HANG }, -ETIMEDOUT);
	err_case(mt8901(), "zero-length read", "r0", (struct outcome){ OK }, -ENOMEM);
	{
		struct xfer x;

		snprintf(scenario, sizeof(scenario), "MT8901, DMA mapping fails (w17 r17)");
		for (int at = 0; at < 2; at++) {
			setup(mt8901());
			map_fail_at = at;
			xfer_parse(&x, "w17 r17");
			checki(at ? "rx mapping fails" : "tx mapping fails", -ENOMEM, run(&x));
			check("nothing held", "bounces=0 maps=0 bad=", leftovers());
			xfer_free(&x);
		}
	}
	/* Arbitration loss: the driver doesn't report it (stock doesn't either); 0003 changes nothing */
	err_case(mt8901(), "arbitration lost, FIFO", "r4", (struct outcome){ ARB }, 1);
	err_case(mt8901(), "arbitration lost, DMA", "w17", (struct outcome){ ARB }, 1);
	err_case(mt8192, "arbitration lost, stock", "w17", (struct outcome){ ARB }, 1);
	/* A failure in the middle of a chain ends it: no later message, one reset more */
	{
		struct xfer x;

		snprintf(scenario, sizeof(scenario), "MT8901, chain w2 r4 w3, the read times out");
		setup(mt8901());
		F.out[1] = (struct outcome){ HANG };
		xfer_parse(&x, "w2 r4 w3");
		checki("returns", -ETIMEDOUT, run(&x));
		check("paths", "fifo fifo", paths());
		checki("controller resets", 2, F.resets);
		xfer_free(&x);
	}

	/* A channel that finishes late within the wait: the read succeeds, whole */
	{
		struct xfer x;

		snprintf(scenario, sizeof(scenario), "MT8901, RX DMA finishes 3 polls late");
		setup(mt8901());
		F.out[0] = (struct outcome){ OK, .lag = 3 };
		xfer_parse(&x, "w17 r17");
		checki("returns", 2, run(&x));
		check("data", "ok", data_ok(&x));
		check("order", "stopped unmap-tx unmap-rx put-wr put-rd", memory_order());
		checki("controller resets", 1, F.resets);
		xfer_free(&x);
	}

	/* Other compatibles keep stock's order: unmap, put, then the reset (traces.c: all of it) */
	err_case(mt8192, "timeout owing 8 bytes, stock order", "w17 r17", (struct outcome){ HANG, 8 }, -ETIMEDOUT);
	check("stock's order", "unmap-tx unmap-rx put-wr put-rd stopped", memory_order());
	checki("no RX DMA wait", 0, F.en_reads);
}
