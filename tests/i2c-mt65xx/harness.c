// SPDX-License-Identifier: GPL-2.0-only
/*
 * n1x-kernel-ubuntu - runs i2c-mt65xx's transfer code, as patches/ubuntu/0003 leaves it in
 * Canonical's linux-nvidia-bos 7.0, against a fake controller, with the host's C compiler.
 *
 * Why: which path a message takes (FIFO or DMA), what each failure returns, and in which order
 * a failed DMA transfer resets the channel and gives its buffers back decide whether the
 * P16's keyboard comes back and whether a late DMA write lands in freed memory; none of that
 * is visible to a grep of the source, and none of the error paths can be forced on hardware.
 *
 * tests/t-i2c-mt65xx.sh extracts the driver's types (core-types.h) and functions
 * (core-funcs.h) from the fixture with 0003 applied, and builds this file:
 *   stubs.h       the kernel API, faked (time, completion, I2C helpers, DMA mapping)
 *   core-types.h  extracted: defines, enums, structs, register maps, compatibles, match tables
 *   fake.h        the controller and its DMA channel; fake-mmio.h puts them behind
 *                 readw/writew/readl/writel
 *   core-funcs.h  extracted: the transfer path, init_hw and the IRQ handler
 *   cases-*.c     the scenarios
 * Each check prints "CHECK<US>name<US>expected<US>actual" (US: the 0x1f separator); the script
 * compares them. With "traces" it prints, instead, what every compatible does for every message
 * shape and outcome; built with -DSTOCK against the fixture without 0003 it prints the same for
 * stock, and the script compares the two for every compatible but the MT8901's.
 */
#include "stubs.h"
#include "core-types.h"
#include "fake.h"
#include "fake-mmio.h"
#include "core-funcs.h"

#define US "\x1f"
static struct mtk_i2c I2C;
static char scenario[200];
static int checks;
static u16 control_after_init;

static void check(const char *name, const char *expected, const char *actual)
{
	checks++;
	printf("CHECK" US "%s: %s" US "%s" US "%s\n", scenario, name, expected, actual);
}
static void checki(const char *name, long expected, long actual)
{
	char e[32], a[32];

	snprintf(e, sizeof(e), "%ld", expected);
	snprintf(a, sizeof(a), "%ld", actual);
	check(name, e, a);
}

/* A probed controller with compatible COMP: init_hw done, nothing recorded yet */
static void setup(const struct mtk_i2c_compatible *comp)
{
	memset(&F, 0, sizeof(F));
	memset(maps, 0, sizeof(maps));
	nmaps = 0;
	map_fail_at = -1;
	bounces_live = 0;
	memset(&I2C, 0, sizeof(I2C));
	I2C.dev_comp = comp;
	I2C.base = i2c_mem;
	I2C.pdmabase = dma_mem;
	I2C.speed_hz = 400000;
	I2C.adap.timeout = 2 * HZ;
	I2C.adap.algo_data = &I2C;
	F.i2c = &I2C;
	base_jiffies = jiffies = 100000;
	now_us = usleeps = 0;
	mtk_i2c_init_hw(&I2C);
	control_after_init = F.reg[OFFSET_CONTROL];
	F.resets = 0;
	F.en_reads = 0;
	events[0] = bads[0] = regtrace[0] = 0;
}

/*
 * A transfer, written as tokens: [@]{w,r}LEN[s] (@: address 0x16, not 0x15; s: DMA_SAFE,
 * so no bounce buffer). Buffers have a guard after them.
 */
#define GUARD 16
struct xfer { struct i2c_msg m[8]; int n; u8 *wrote[8]; };
static void xfer_parse(struct xfer *x, const char *spec)
{
	const char *p = spec;

	memset(x, 0, sizeof(*x));
	while (*p) {
		struct i2c_msg *m = &x->m[x->n];
		char *end;

		m->addr = 0x15;
		if (*p == '@') {
			m->addr = 0x16;
			p++;
		}
		m->flags = *p++ == 'r' ? I2C_M_RD : 0;
		m->len = strtoul(p, &end, 10);
		p = end;
		if (*p == 's') {
			m->flags |= I2C_M_DMA_SAFE;
			p++;
		}
		m->buf = malloc(m->len + GUARD);
		memset(m->buf, 0xee, m->len + GUARD);
		if (!(m->flags & I2C_M_RD))
			for (int i = 0; i < m->len; i++)
				m->buf[i] = (u8)(i * 3 + x->n);
		x->n++;
		while (*p == ' ')
			p++;
	}
}
static void xfer_free(struct xfer *x)
{
	for (int i = 0; i < x->n; i++)
		free(x->m[i].buf);
}

/* Run X with an outcome per message (bus messages: a write-then-read is one) */
static int run(struct xfer *x)
{
	return mtk_i2c_transfer(&I2C.adap, x->m, x->n);
}

/* Which path each bus message took, "fifo dma ...", from the record */
static const char *paths(void)
{
	static char s[256];
	const char *p = events;

	s[0] = 0;
	while ((p = strstr(p, "start-"))) {
		p += 6;
		addf(s, sizeof(s), "%s%.*s", s[0] ? " " : "", (int)strcspn(p, " "), p);
	}
	return s[0] ? s : "none";
}

/* The events whose order matters for memory: the channel stopping, unmaps, buffers returned */
static const char *memory_order(void)
{
	static char s[512];
	const char *p = events;

	s[0] = 0;
	while (*p) {
		int n = strcspn(p, " ");

		if (!strncmp(p, "stopped", 7) || !strncmp(p, "unmap-", 6) || !strncmp(p, "put-", 4) ||
		    !strncmp(p, "err", 3))
			addf(s, sizeof(s), "%s%.*s", s[0] ? " " : "", n, p);
		p += n;
		while (*p == ' ')
			p++;
	}
	return s;
}

/* Did each read get the device's bytes, each write reach it, and every guard stay intact? */
static const char *data_ok(struct xfer *x)
{
	int sent = 0;

	for (int i = 0, bus = 0; i < x->n; i++) {
		struct i2c_msg *m = &x->m[i];

		for (int j = 0; j < GUARD; j++)
			if (m->buf[m->len + j] != 0xee)
				return "guard";
		if (m->flags & I2C_M_RD) {
			for (int j = 0; j < m->len; j++)
				if (m->buf[j] != pattern(bus, j))
					return "read";
		} else {
			for (int j = 0; j < m->len && sent < (int)sizeof(F.tx); j++)
				if (F.tx[sent++] != m->buf[j])
					return "write";
		}
		/* a write followed by a read of the same address is one bus message */
		if (!(i + 1 < x->n && !(m->flags & I2C_M_RD) && (x->m[i + 1].flags & I2C_M_RD) &&
		      x->n == 2 && x->m[0].addr == x->m[1].addr))
			bus++;
	}
	return "ok";
}

/* What is left held: bounce buffers, live mappings, misuses */
static const char *leftovers(void)
{
	static char s[1100];
	int live = 0;

	for (int i = 0; i < nmaps; i++)
		live += maps[i].live;
	snprintf(s, sizeof(s), "bounces=%d maps=%d bad=%s", bounces_live, live, bads);
	return s;
}

/* Which of the events A and B comes first ("" if neither happened) */
static const char *first_of(const char *a, const char *b)
{
	const char *pa = strstr(events, a), *pb = strstr(events, b);

	if (!pa && !pb)
		return "";
	return !pb || (pa && pa < pb) ? a : b;
}
/* How many events E follow the first event AFTER */
static int count_after(const char *e, const char *after)
{
	const char *p = strstr(events, after);
	int n = 0;

	while (p && (p = strstr(p, e))) {
		n++;
		p += strlen(e);
	}
	return n;
}

static const struct mtk_i2c_compatible *mt8901(void)
{
	return (const struct mtk_i2c_compatible *)mtk_i2c_acpi_match[0].driver_data;
}

#include "traces.c"
#ifndef STOCK
#include "cases-path.c"
#include "cases-fifo.c"
#include "cases-errors.c"
#endif

int main(int argc, char **argv)
{
	if (argc > 1 && !strcmp(argv[1], "traces")) {
		traces();
		return 0;
	}
#ifndef STOCK
	cases_path();
	cases_fifo();
	cases_errors();
#endif
	printf("DONE" US "%d\n", checks);
	return 0;
}
