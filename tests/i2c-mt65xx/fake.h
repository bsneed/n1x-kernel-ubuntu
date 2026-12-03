/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * n1x-kernel-ubuntu - a fake MediaTek I2C controller and its APDMA channel, behind readw,
 * writew, readl and writel, for tests/i2c-mt65xx/harness.c. Included after the extracted
 * types (core-types.h): it uses the driver's own register offsets and bits.
 *
 * Per message, a scripted outcome (struct outcome) says what the device and the bus do: answer
 * (OK), NACK, stop answering (HANG, optionally after some bytes), lose arbitration (ARB), or
 * end the read early (SHORT: TRANSAC_COMP before every byte reached the FIFO). The FIFO has a
 * read pointer and holds 16 bytes; the controller fills it while the read runs and stalls when
 * it is full. A DMA channel can lag (the last chunk of a read reaches memory only after more
 * polls of its enable bit), hang owing bytes, and resist a warm or a hard reset. A write the
 * channel still owes lands when the channel stops: a warm reset lets it finish, a hard reset
 * may complete it. Landing in memory that was unmapped or handed back is recorded in bads.
 */
#define FIFO_SIZE 16
/* What 0003 names, for the build against stock */
#ifndef I2C_DMA_INT_FLAG_RX
#define I2C_DMA_INT_FLAG_RX		0x0002
#define I2C_FIFO_STAT_CNT_MASK		0x001f
#define I2C_FIFO_STAT_RD_PTR_SHIFT	10
#endif
#define LAG_FOREVER (-1)
enum { OK, NACK, HANG, ARB, SHORT };
struct outcome {
	int kind;
	int deliver;		/* HANG, SHORT: bytes the device sends first; DMA HANG: bytes owed */
	int chunk;		/* bytes per tick into the FIFO (0: as many as fit) */
	int delay;		/* ticks before the first byte */
	int extra;		/* bytes past the asked length (a broken controller) */
	int lag;		/* DMA read: enable-bit reads before the last chunk lands */
	bool warm_stuck, hard_stuck;
	int warm_reads;		/* a warm reset of a running channel: RST reads until it is done */
};

static u8 i2c_mem[0x1000], dma_mem[0x100];
static struct fake {
	struct mtk_i2c *i2c;
	u16 reg[OFFSET_SDA_TIMING + 1];
	u32 dma[0x100 / 4];
	u8 fifo[FIFO_SIZE]; int fcount, rdptr;
	struct outcome out[8]; int msg;		/* the script; the message on the bus */
	bool busy, stalled, dma_mode, held, broken, start_mul;
	int txlen, rxlen, sent, delivered, target, delay;
	bool en; int owed; dma_addr_t owed_iova; int owed_off, lag, warm_left;
	u8 tx[256]; int ntx;			/* the first bytes the device received */
	int resets, starts, en_reads;
} F;

static u8 pattern(int msg, int i) { return (u8)(0x5a ^ (i * 13 + msg * 101)); }
static int reg_of(size_t off)
{
	for (int r = 0; r <= OFFSET_SDA_TIMING; r++)
		if (F.i2c->dev_comp->regs[r] == off)
			return r;
	bad("unknown-register");
	return OFFSET_RSV_DEBUG;
}
static dma_addr_t dma_addr(int lo, int hi) { return ((dma_addr_t)F.dma[hi / 4] << 32) | F.dma[lo / 4]; }

static void complete_msg(u16 bits)
{
	F.reg[OFFSET_INTR_STAT] |= bits | I2C_TRANSAC_COMP | (F.start_mul ? I2C_RS_TRANSFER : 0);
	F.busy = false;
	F.held = !(bits & I2C_ACKERR) && (F.start_mul || ((F.reg[OFFSET_CONTROL] & I2C_CONTROL_RS) &&
						       !(F.reg[OFFSET_CONTROL] & I2C_CONTROL_DIR_CHANGE)));
}

/* The channel stops: the write it owes lands (in memory that must still be mapped) */
static void dma_stop(void)
{
	if (F.owed) {
		struct mapping *m = mapping_of(F.owed_iova);

		if (!m || !m->live)
			bad("late-dma-write-to-unmapped-memory");
		else
			for (int i = 0; i < F.owed; i++)
				m->cpu[F.owed_off + i] = pattern(F.msg, F.owed_off + i);
		F.owed = 0;
	}
	if (F.en)
		EVENT("stopped ");
	F.en = false;
	F.dma[OFFSET_INT_FLAG / 4] |= I2C_DMA_INT_FLAG_RX;
}

static void dma_run(const struct outcome *o)
{
	if (F.txlen) {
		struct mapping *m = mapping_of(dma_addr(OFFSET_TX_MEM_ADDR, OFFSET_TX_4G_MODE));

		if (!m || !m->live || (int)F.dma[OFFSET_TX_LEN / 4] != F.txlen)
			bad("dma-tx-from-a-wrong-buffer");
		else
			for (int i = 0; i < F.txlen; i++)
				if (F.ntx < (int)sizeof(F.tx))
					F.tx[F.ntx++] = m->cpu[i];
	}
	if (o->kind == NACK || o->kind == HANG) {
		if (o->kind == HANG && o->deliver && F.rxlen) {
			F.owed = o->deliver;
			F.owed_iova = dma_addr(OFFSET_RX_MEM_ADDR, OFFSET_RX_4G_MODE);
			F.owed_off = 0;
		}
		if (o->kind == NACK)
			complete_msg(I2C_ACKERR);
		else
			F.stalled = true;
		return;
	}
	if (F.rxlen) {
		struct mapping *m = mapping_of(dma_addr(OFFSET_RX_MEM_ADDR, OFFSET_RX_4G_MODE));
		int now = F.rxlen;

		if (!m || !m->live || (int)F.dma[OFFSET_RX_LEN / 4] != F.rxlen) {
			bad("dma-rx-to-a-wrong-buffer");
		} else {
			if (o->lag)
				now -= F.rxlen % 16 ? F.rxlen % 16 : 16;
			for (int i = 0; i < now; i++)
				m->cpu[i] = pattern(F.msg, i);
			F.owed = F.rxlen - now;
			F.owed_iova = m->iova;
			F.owed_off = now;
			F.lag = o->lag;
		}
	}
	if (!F.owed)
		dma_stop();
	complete_msg(o->kind == ARB ? I2C_ARB_LOST : 0);
}

static void start(u16 v)
{
	const struct outcome *o;
	u16 ctl = F.reg[OFFSET_CONTROL];
	bool wrrd = ctl & I2C_CONTROL_DIR_CHANGE;
	bool rd = F.reg[OFFSET_SLAVE_ADDR] & 1;
	u16 len = F.reg[OFFSET_TRANSFER_LEN];

	if (F.busy)
		bad("start-while-busy");
	if (F.broken)
		bad("transaction-continued-after-a-reset");
	F.msg = F.starts++;
	o = &F.out[F.msg];
	F.dma_mode = ctl & I2C_CONTROL_DMA_EN;
	F.start_mul = v & I2C_RS_MUL_CNFG;
	F.txlen = wrrd ? len : rd ? 0 : len;
	F.rxlen = wrrd ? F.reg[OFFSET_TRANSFER_LEN_AUX] : rd ? len : 0;
	F.sent = F.delivered = 0;
	F.target = o->kind == HANG || o->kind == SHORT ? o->deliver : F.rxlen + o->extra;
	F.delay = o->delay;
	F.busy = true;
	F.stalled = false;
	EVENT("start-%s ", F.dma_mode ? "dma" : "fifo");
	if (F.dma_mode) {
		if (!F.en)
			bad("dma-transfer-without-the-channel");
		dma_run(o);
	} else if (F.fcount != F.txlen) {
		bad("fifo-holds-the-wrong-bytes");
	}
}

/* Time passes on the bus: the FIFO path's bytes move */
static void fake_tick(void)
{
	const struct outcome *o = &F.out[F.msg];

	if (!F.busy || F.dma_mode || F.stalled)
		return;
	if (F.sent < F.txlen) {
		if (o->kind == NACK) {
			complete_msg(I2C_ACKERR);
			return;
		}
		for (int i = 0; i < F.fcount; i++)
			if (F.ntx < (int)sizeof(F.tx))
				F.tx[F.ntx++] = F.fifo[i];
		F.sent = F.txlen;
		F.rdptr = F.txlen;
		F.fcount = 0;
		return;
	}
	if (o->kind == NACK) {
		complete_msg(I2C_ACKERR);
		return;
	}
	if (F.delay && F.delay--)
		return;
	for (int n = o->chunk ? o->chunk : FIFO_SIZE; n && F.delivered < F.target && F.fcount < FIFO_SIZE; n--)
		F.fifo[F.fcount++] = pattern(F.msg, F.delivered++);
	if (F.delivered < F.target)
		return;
	if (o->kind == HANG)
		F.stalled = true;
	else
		complete_msg(o->kind == ARB ? I2C_ARB_LOST : 0);
}

static bool fake_can_progress(void) { return F.busy && !F.stalled; }

static irqreturn_t mtk_i2c_irq(int irqno, void *dev_id);
static bool fake_irq(void)
{
	if (!(F.reg[OFFSET_INTR_STAT] & F.reg[OFFSET_INTR_MASK]))
		return false;
	mtk_i2c_irq(0, F.i2c);
	return true;
}

static void soft_reset(void)
{
	EVENT("reset ");
	F.resets++;
	if (F.held)
		F.broken = true;
	F.busy = F.held = false;
	F.fcount = F.rdptr = 0;
	F.reg[OFFSET_INTR_STAT] = 0;
}
