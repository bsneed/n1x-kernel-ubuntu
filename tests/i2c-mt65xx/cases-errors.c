// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - what each failure returns on the MT8901, and (F2) in which order a DMA
 * transfer that timed out stops its channel and gives its buffers back: the channel must have
 * stopped before any buffer is unmapped or returned, on every timeout path, and a channel that
 * doesn't stop keeps its buffers. Other compatibles keep stock's order.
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

/* A DMA timeout on the MT8901: the order of stop, unmaps and puts, and what is left */
static void f2_case(const char *name, const char *shape, struct outcome o, const char *order, const char *left)
{
	err_case(mt8901(), name, shape, o, -ETIMEDOUT);
	check("the channel stops before its buffers go back", order, memory_order());
	check("what is left", left, leftovers());
	check("CONTROL as init_hw left it", "yes", F.reg[OFFSET_CONTROL] == control_after_init ? "yes" : "no");
	checki("no reset after the buffers go back", 0, count_after("reset", "unmap-"));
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

	/* F2: the channel stops before its buffers are unmapped and returned, on every timeout */
	f2_case("RX DMA never finishes", "w17 r17", (struct outcome){ OK, .lag = LAG_FOREVER },
		"stopped unmap-tx unmap-rx put-wr put-rd", "bounces=0 maps=0 bad=");
	f2_case("RX DMA never finishes, DMA_SAFE", "w17s r40s", (struct outcome){ OK, .lag = LAG_FOREVER },
		"stopped unmap-tx unmap-rx put-wr put-rd", "bounces=0 maps=0 bad=");
	f2_case("timeout owing 8 bytes", "w17 r17", (struct outcome){ HANG, 8 },
		"stopped unmap-tx unmap-rx put-wr put-rd", "bounces=0 maps=0 bad=");
	f2_case("timeout owing nothing", "w17 r17", (struct outcome){ HANG },
		"stopped unmap-tx unmap-rx put-wr put-rd", "bounces=0 maps=0 bad=");
	f2_case("write timeout", "w40", (struct outcome){ HANG },
		"stopped unmap-tx put-wr", "bounces=0 maps=0 bad=");
	f2_case("warm reset doesn't stop it, the hard reset does", "w17 r17",
		(struct outcome){ OK, .lag = LAG_FOREVER, .warm_stuck = true },
		"stopped unmap-tx unmap-rx put-wr put-rd", "bounces=0 maps=0 bad=");
	check("warm reset first", "dma-warm", first_of("dma-warm", "dma-hard"));
	/* The warm reset takes a while: the hard one waits for it, so the owed write lands first */
	f2_case("warm reset done after 3 polls", "w17 r17", (struct outcome){ HANG, 8, .warm_reads = 3 },
		"stopped unmap-tx unmap-rx put-wr put-rd", "bounces=0 maps=0 bad=");
	checki("the hard reset only after the warm one is done", 1, count_after("dma-hard", "stopped"));
	f2_case("warm reset done after 100 polls", "w17 r17", (struct outcome){ HANG, 8, .warm_reads = 100 },
		"stopped unmap-tx unmap-rx put-wr put-rd", "bounces=0 maps=0 bad=");
	checki("the hard reset only after the warm one is done", 1, count_after("dma-hard", "stopped"));
	f2_case("warm reset not done in 100 polls", "w17 r17", (struct outcome){ HANG, 8, .warm_reads = 101 },
		"stopped unmap-tx unmap-rx put-wr put-rd", "bounces=0 maps=0 bad=");
	checki("then the hard reset stops it", 0, count_after("dma-hard", "stopped"));
	/* Nothing stops it: its buffers stay mapped and allocated, on purpose */
	f2_case("the channel never stops", "w17 r17",
		(struct outcome){ OK, .lag = LAG_FOREVER, .warm_stuck = true, .hard_stuck = true },
		"err", "bounces=2 maps=2 bad=");
	f2_case("the channel never stops, owing 8 bytes", "w17 r17",
		(struct outcome){ HANG, 8, .warm_stuck = true, .hard_stuck = true }, "err", "bounces=2 maps=2 bad=");

	/* The RX DMA wait: 1000 polls of 20-30 us, so at least 20 ms, then the stop */
	{
		struct xfer x;

		snprintf(scenario, sizeof(scenario), "MT8901, how long the RX DMA wait lasts");
		setup(mt8901());
		F.out[0] = (struct outcome){ OK, .lag = LAG_FOREVER };
		xfer_parse(&x, "w17 r17");
		run(&x);
		checki("polls of the enable bit (and one after the stop)", 1001, F.en_reads);
		checki("ms waited (sleeps at their minimum)", 20, now_us / 1000);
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
