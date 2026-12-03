// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - the MT8901's FIFO path: a read emptied while it runs (data late, in
 * pieces, never; the last bytes with TRANSAC_COMP; more bytes than asked), a read cut short
 * (F1: -ETIMEDOUT, which 0002 retries), and a write-then-read that must wait for the write's
 * bytes to leave the FIFO first.
 */

static void fifo_case(const char *name, const char *shape, struct outcome o, int ret, const char *data)
{
	struct xfer x;
	int got;

	snprintf(scenario, sizeof(scenario), "MT8901 FIFO, %s (%s)", name, shape);
	setup(mt8901());
	for (int i = 0; i < 8; i++)
		F.out[i] = o;
	xfer_parse(&x, shape);
	got = run(&x);
	checki("returns", ret, got);
	check("data", data, got > 0 ? data_ok(&x) : "-");
	check("guards intact", "ok", strcmp(data_ok(&x), "guard") ? "ok" : "guard");
	check("no DMA", "fifo", paths());
	check("nothing held, nothing misused", "bounces=0 maps=0 bad=", leftovers());
	/* After an error init_hw resets it again, and CONTROL is as it left it: DMA on */
	checki("controller resets", got < 0 ? 2 : 1, F.resets);
	if (got < 0)
		check("CONTROL as init_hw left it", "yes", F.reg[OFFSET_CONTROL] == control_after_init ? "yes" : "no");
	xfer_free(&x);
}

static void cases_fifo(void)
{
	/* The polled read (more than 16 bytes) */
	fifo_case("bytes as fast as they fit", "r40", (struct outcome){ OK }, 1, "ok");
	fifo_case("first byte late", "r40", (struct outcome){ OK, .delay = 50 }, 1, "ok");
	fifo_case("one byte at a time", "r40", (struct outcome){ OK, .chunk = 1 }, 1, "ok");
	fifo_case("three at a time", "r41", (struct outcome){ OK, .chunk = 3 }, 1, "ok");
	fifo_case("seven at a time, late", "r300", (struct outcome){ OK, .chunk = 7, .delay = 9 }, 1, "ok");
	fifo_case("the longest read", "r65535", (struct outcome){ OK, .chunk = 5 }, 1, "ok");
	/* the fake raises TRANSAC_COMP in the tick that brings the last bytes: they are read after it */
	fifo_case("last 8 bytes with TRANSAC_COMP", "r24", (struct outcome){ OK }, 1, "ok");
	fifo_case("more bytes than asked", "r40", (struct outcome){ OK, .extra = 5 }, 1, "ok");
	fifo_case("more bytes than asked, one at a time", "r17", (struct outcome){ OK, .chunk = 1, .extra = 16 }, 1, "ok");
	fifo_case("no byte ever", "r40", (struct outcome){ HANG }, -ETIMEDOUT, "-");
	fifo_case("stops after 20 bytes", "r40", (struct outcome){ HANG, 20 }, -ETIMEDOUT, "-");
	fifo_case("stops one byte short", "r40", (struct outcome){ HANG, 39, .chunk = 1 }, -ETIMEDOUT, "-");
	/* F1: TRANSAC_COMP before every byte came: a timeout, as on the DMA path */
	fifo_case("TRANSAC_COMP 10 bytes short", "r40", (struct outcome){ SHORT, 30 }, -ETIMEDOUT, "-");
	fifo_case("TRANSAC_COMP 1 byte short", "r17", (struct outcome){ SHORT, 16, .chunk = 1 }, -ETIMEDOUT, "-");
	fifo_case("TRANSAC_COMP with nothing read", "r17", (struct outcome){ SHORT, 0 }, -ETIMEDOUT, "-");
	fifo_case("write-then-read, TRANSAC_COMP short", "w2 r40", (struct outcome){ SHORT, 39 }, -ETIMEDOUT, "-");

	/* Write-then-read: nothing is read before the write's bytes have left the FIFO */
	fifo_case("write 16, read 40 in pieces", "w16 r40", (struct outcome){ OK, .chunk = 4, .delay = 3 }, 2, "ok");
	fifo_case("write 1, read 17", "w1 r17", (struct outcome){ OK, .chunk = 1 }, 2, "ok");
	fifo_case("write 16, read 16", "w16 r16", (struct outcome){ OK, .delay = 20 }, 2, "ok");
	fifo_case("write 4, never an answer", "w4 r30", (struct outcome){ HANG }, -ETIMEDOUT, "-");

	/* Reads of up to 16 bytes wait for TRANSAC_COMP, then empty the FIFO */
	fifo_case("16 bytes, late", "r16", (struct outcome){ OK, .delay = 30, .chunk = 2 }, 1, "ok");
	fifo_case("1 byte", "r1", (struct outcome){ OK }, 1, "ok");
	fifo_case("16 bytes, never", "r16", (struct outcome){ HANG, 8 }, -ETIMEDOUT, "-");
	fifo_case("a write that never ends", "w8", (struct outcome){ HANG }, -ETIMEDOUT, "-");

	/*
	 * Known limit, not changed: a read of up to 16 bytes doesn't check FIFO_STAT, so if
	 * TRANSAC_COMP came with fewer bytes in the FIFO it would read past them. Through the FIFO
	 * the bytes are there before TRANSAC_COMP; it has not been seen.
	 */
	{
		struct xfer x;

		snprintf(scenario, sizeof(scenario), "MT8901 FIFO, known limit: r16 with TRANSAC_COMP 6 bytes short");
		setup(mt8901());
		F.out[0] = (struct outcome){ SHORT, 10 };
		xfer_parse(&x, "r16");
		checki("returns", 1, run(&x));
		check("reads the empty FIFO", "read-of-an-empty-fifo,", bads);
		xfer_free(&x);
	}

	/* The polled read gives up at the adapter's timeout (2 s), not before */
	{
		struct xfer x;
		unsigned long t0;

		snprintf(scenario, sizeof(scenario), "MT8901 FIFO, timeout of a polled read");
		setup(mt8901());
		F.out[0] = (struct outcome){ HANG, 3 };
		xfer_parse(&x, "r40");
		t0 = jiffies;
		run(&x);
		check("waited 2 s", "yes", jiffies - t0 > 2 * HZ && jiffies - t0 <= 2 * HZ + 1 ? "yes" : "no");
		xfer_free(&x);
	}
}
