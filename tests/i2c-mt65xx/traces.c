// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - what every compatible does with every message shape and outcome: the
 * return value, the data, the events and every register write. Built against stock
 * (-DSTOCK) and against 0003, the two must match for every compatible but the MT8901's.
 */

/* Every shape the cases use, and some longer chains */
static const char *const shapes[] = {
	"r0", "r1", "r15", "r16", "r17", "r65535", "w0", "w1", "w15", "w16", "w17", "w65535",
	"r40s", "w20s", "w16 r17", "w17 r17", "w16 r16", "w1 r1", "w16 r0", "w0 r4", "w16s r300s",
	"w2 w3", "r4 w2", "w2 @r4", "w2 r4 w3", "w17 w2 r20", "r20 r20",
};

static const struct { const char *name; struct outcome o; } outcomes[] = {
	{ "ok", { OK } },
	{ "nack", { NACK } },
	{ "hang", { HANG } },
	{ "hang-owing", { HANG, 8 } },
	{ "arb", { ARB } },
	{ "short", { SHORT, 10 } },
	{ "lag", { OK, .lag = 3 } },
	{ "busy", { OK, .lag = LAG_FOREVER } },
	{ "busy-warm-stuck", { OK, .lag = LAG_FOREVER, .warm_stuck = true } },
	{ "busy-stuck", { OK, .lag = LAG_FOREVER, .warm_stuck = true, .hard_stuck = true } },
};

static void trace_one(const char *compat, const struct mtk_i2c_compatible *comp, const char *shape,
		      int oi)
{
	struct xfer x;
	int ret;

	setup(comp);
	for (int i = 0; i < 8; i++)
		F.out[i] = outcomes[oi].o;
	xfer_parse(&x, shape);
	ret = run(&x);
	printf("%s\t%s\t%s\tret=%d data=%s %s\t%s\t%s\n", compat, shape, outcomes[oi].name, ret,
	       ret == x.n ? data_ok(&x) : "-", leftovers(), events, regtrace);
	xfer_free(&x);
}

static void traces(void)
{
	for (size_t s = 0; s < sizeof(shapes) / sizeof(*shapes); s++) {
		for (size_t o = 0; o < sizeof(outcomes) / sizeof(*outcomes); o++) {
			for (const struct of_device_id *m = mtk_i2c_of_match; m->compatible; m++)
				trace_one(m->compatible, m->data, shapes[s], o);
			trace_one(mtk_i2c_acpi_match[0].id,
				  (const struct mtk_i2c_compatible *)mtk_i2c_acpi_match[0].driver_data,
				  shapes[s], o);
		}
	}
}
