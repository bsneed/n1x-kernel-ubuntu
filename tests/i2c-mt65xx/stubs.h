/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * n1x-kernel-ubuntu - the kernel API that i2c-mt65xx.c's transfer code uses, faked for
 * tests/i2c-mt65xx/harness.c: types, errno values, time (jiffies, usleep_range, udelay), the
 * completion, clocks, the I2C message helpers and DMA mapping. MMIO (readw, writew, readl,
 * writel) goes to the fake controller in fake.h. Every fake records what it was asked to do,
 * and a misuse that would corrupt memory in a real kernel is recorded in W.bad.
 */
#define _GNU_SOURCE
#include <stdarg.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* Linux's errno values (the host's can differ: macOS has ETIMEDOUT 60) */
#define EIO		5
#define ENXIO		6
#define EAGAIN		11
#define ENOMEM		12
#define EINVAL		22
#define ETIMEDOUT	110

typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
typedef uint64_t u64;
typedef uint64_t dma_addr_t;
typedef unsigned long kernel_ulong_t;
typedef int irqreturn_t;
#define IRQ_HANDLED 1
#define __iomem

#define I2C_MAX_STANDARD_MODE_FREQ	100000
#define I2C_MAX_FAST_MODE_FREQ		400000
#define I2C_MAX_FAST_MODE_PLUS_FREQ	1000000
#define upper_32_bits(n) ((u32)(((u64)(n)) >> 32))
#define MODULE_DEVICE_TABLE(type, name)
#define CONFIG_ACPI 1

/* --- the record --------------------------------------------------------------------------- */
static void addf(char *buf, size_t size, const char *fmt, ...) __attribute__((format(printf, 3, 4)));
static void addf(char *buf, size_t size, const char *fmt, ...)
{
	size_t len = strlen(buf);
	va_list ap;

	if (len + 1 >= size)
		return;
	va_start(ap, fmt);
	vsnprintf(buf + len, size - len, fmt, ap);
	va_end(ap);
}
static char bads[1024];		/* misuses, comma-separated */
static char events[8192];	/* what the driver did to the hardware and the memory, in order */
static char regtrace[65536];	/* every register write, for the comparison with stock */
#define EVENT(...) addf(events, sizeof(events), __VA_ARGS__)
#define REGW(...) addf(regtrace, sizeof(regtrace), __VA_ARGS__)
static void bad(const char *what)
{
	if (!strstr(bads, what))
		addf(bads, sizeof(bads), "%s,", what);
}
#define dev_dbg(d, ...) ((void)(d))
#define dev_err(d, ...) ((void)(d), EVENT("err "))
#define pr_debug(...) ((void)0)

/* --- time ----------------------------------------------------------------------------------- */
#define HZ 250
static unsigned long jiffies, now_us, base_jiffies;
static void fake_tick(void);
static void time_pass(unsigned long us)
{
	now_us += us;
	jiffies = base_jiffies + now_us / (1000000 / HZ);
}
#define time_after(a, b) ((long)((b) - (a)) < 0)
static inline unsigned long msecs_to_jiffies(unsigned int ms) { return (ms * (unsigned long)HZ + 999) / 1000; }
static inline void udelay(unsigned long us) { time_pass(us); }
static unsigned long usleeps;
static inline void usleep_range(unsigned long min, unsigned long max)
{
	(void)max;
	usleeps++;
	time_pass(min);
	fake_tick();
}

/* --- the completion: the fake controller raises its IRQ while the driver waits ---------- */
struct completion { unsigned int done; };
static inline void reinit_completion(struct completion *c) { c->done = 0; }
static inline void complete(struct completion *c) { c->done++; }
static bool fake_irq(void);
static bool fake_can_progress(void);
static inline bool try_wait_for_completion(struct completion *c)
{
	fake_tick();
	fake_irq();
	if (!c->done)
		return false;
	c->done--;
	return true;
}
static inline unsigned long wait_for_completion_timeout(struct completion *c, unsigned long timeout)
{
	unsigned long start = jiffies;

	for (;;) {
		fake_irq();
		if (c->done) {
			c->done--;
			return timeout > jiffies - start ? timeout - (jiffies - start) : 1;
		}
		if (!fake_can_progress())
			break;
		time_pass(100);
		fake_tick();
	}
	time_pass(timeout * (1000000 / HZ));
	return 0;
}

/* --- devices, clocks, regulators -------------------------------------------------------------- */
struct device { int unused; };
struct regulator;
struct clk;
struct clk_bulk_data { const char *id; struct clk *clk; };
static inline int clk_bulk_enable(int n, struct clk_bulk_data *c) { (void)n; (void)c; return 0; }
static inline void clk_bulk_disable(int n, struct clk_bulk_data *c) { (void)n; (void)c; }
static inline int regulator_enable(struct regulator *r) { (void)r; return 0; }
static inline int regulator_disable(struct regulator *r) { (void)r; return 0; }
struct i2c_timings { u32 bus_freq_hz; };
struct of_device_id { const char *compatible; const void *data; };
struct acpi_device_id { const char *id; kernel_ulong_t driver_data; };

/* --- I2C --------------------------------------------------------------------------------------- */
#define I2C_M_RD	0x0001
#define I2C_M_DMA_SAFE	0x0200
#define I2C_AQ_COMB_WRITE_THEN_READ	0x0f
#define I2C_AQ_NO_ZERO_LEN		0x0c00
struct i2c_msg { u16 addr, flags, len; u8 *buf; };
struct i2c_adapter_quirks {
	u64 flags;
	int max_num_msgs;
	u16 max_write_len, max_read_len, max_comb_1st_msg_len, max_comb_2nd_msg_len;
};
struct i2c_adapter {
	unsigned long timeout;
	struct regulator *bus_regulator;
	void *algo_data;
};
static inline void *i2c_get_adapdata(struct i2c_adapter *a) { return a->algo_data; }
static inline u8 i2c_8bit_addr_from_msg(const struct i2c_msg *msg)
{
	return (msg->addr << 1) | (msg->flags & I2C_M_RD);
}

/* 7.3.6's i2c-core-base.c, as it is; the bounce buffer of a message that isn't DMA_SAFE */
static int bounces_live;
static u8 *i2c_get_dma_safe_msg_buf(struct i2c_msg *msg, unsigned int threshold)
{
	u8 *b;

	if (msg->len < threshold || msg->len == 0)
		return NULL;
	if (msg->flags & I2C_M_DMA_SAFE)
		return msg->buf;
	b = msg->flags & I2C_M_RD ? calloc(1, msg->len) : malloc(msg->len);
	if (!(msg->flags & I2C_M_RD))
		memcpy(b, msg->buf, msg->len);
	bounces_live++;
	return b;
}
static void fake_dma_buf_put(u8 *buf, struct i2c_msg *msg);
static void i2c_put_dma_safe_msg_buf(u8 *buf, struct i2c_msg *msg, bool xferred)
{
	EVENT("put-%s ", msg->flags & I2C_M_RD ? "rd" : "wr");
	fake_dma_buf_put(buf, msg);
	if (!buf || buf == msg->buf)
		return;
	if (xferred && msg->flags & I2C_M_RD)
		memcpy(msg->buf, buf, msg->len);
	bounces_live--;
	free(buf);
}

/* --- DMA mapping: IOVAs above 4 GB, so the 4G-mode registers matter ---------------------------- */
enum dma_data_direction { DMA_TO_DEVICE = 1, DMA_FROM_DEVICE = 2 };
#define NMAPS 8
static struct mapping { dma_addr_t iova; u8 *cpu; size_t len; int dir; bool live; } maps[NMAPS];
static int nmaps, map_fail_at = -1;
static dma_addr_t dma_map_single(struct device *dev, void *cpu, size_t len, enum dma_data_direction dir)
{
	(void)dev;
	EVENT("map-%s ", dir == DMA_FROM_DEVICE ? "rx" : "tx");
	if (nmaps == map_fail_at || nmaps >= NMAPS)
		return ~(dma_addr_t)0;
	maps[nmaps] = (struct mapping){ 0x100000000ULL + 0x10000ULL * (nmaps + 1), cpu, len, dir, true };
	return maps[nmaps++].iova;
}
static inline int dma_mapping_error(struct device *dev, dma_addr_t a) { (void)dev; return a == ~(dma_addr_t)0; }
static void fake_dma_unmap(dma_addr_t iova);
static void dma_unmap_single(struct device *dev, dma_addr_t iova, size_t len, enum dma_data_direction dir)
{
	(void)dev;
	EVENT("unmap-%s ", dir == DMA_FROM_DEVICE ? "rx" : "tx");
	for (int i = 0; i < nmaps; i++) {
		if (maps[i].iova == iova && maps[i].live) {
			if (maps[i].len != len || maps[i].dir != (int)dir)
				bad("unmap-mismatch");
			fake_dma_unmap(iova);
			maps[i].live = false;
			return;
		}
	}
	bad("unmap-of-nothing");
}
static struct mapping *mapping_of(dma_addr_t iova)
{
	for (int i = 0; i < nmaps; i++)
		if (maps[i].iova == iova)
			return &maps[i];
	return NULL;
}
