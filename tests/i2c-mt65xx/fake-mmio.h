/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * n1x-kernel-ubuntu - the fake controller of fake.h behind readw, writew, readl and writel:
 * the controller's registers (DATA_PORT, FIFO_STAT, INTR_STAT, SOFTRESET, START, ...) and the
 * DMA channel's (EN, RST, ...), each write recorded in regtrace. Included after fake.h.
 */
/* --- MMIO ------------------------------------------------------------------------------------ */
static u32 dma_read(size_t off)
{
	if (off == OFFSET_EN) {
		F.en_reads++;
		if (F.en && F.owed && !F.busy && F.lag > 0 && !--F.lag)
			dma_stop();
		return F.en ? I2C_DMA_START_EN : 0;
	}
	if (off == OFFSET_RST && F.warm_left > 0 && !--F.warm_left) {
		dma_stop();
		F.dma[OFFSET_RST / 4] &= ~I2C_DMA_WARM_RST;
	}
	return F.dma[off / 4];
}
static void dma_write(u32 v, size_t off)
{
	REGW("d%zx=%x ", off, v);
	if (off == OFFSET_EN) {
		F.en = v & I2C_DMA_START_EN;
		if (F.en)
			F.dma[OFFSET_INT_FLAG / 4] &= ~I2C_DMA_INT_FLAG_RX;
		return;
	}
	if (off != OFFSET_RST) {
		F.dma[off / 4] = v;
		return;
	}
	F.dma[OFFSET_RST / 4] = v;
	if (v & I2C_DMA_WARM_RST) {
		EVENT("dma-warm ");
		if (F.en && F.out[F.msg].warm_reads) {
			/* the channel finishes its burst, then stops: WARM_RST stays set till then */
			if (!F.warm_left)
				F.warm_left = F.out[F.msg].warm_reads;
		} else if (!(F.en && F.out[F.msg].warm_stuck)) {
			dma_stop();
			F.dma[OFFSET_RST / 4] &= ~I2C_DMA_WARM_RST;
		}
	}
	if (v & I2C_DMA_HARD_RST) {
		EVENT("dma-hard ");
		if (!(F.en && F.out[F.msg].hard_stuck)) {
			dma_stop();
			F.warm_left = 0;
			F.dma[OFFSET_RST / 4] &= ~I2C_DMA_WARM_RST;
		}
	}
}

static u16 i2c_read(size_t off)
{
	int r = reg_of(off);

	switch (r) {
	case OFFSET_DATA_PORT:
		if (!F.fcount) {
			bad("read-of-an-empty-fifo");
			return 0;
		}
		{
			u8 b = F.fifo[0];

			memmove(F.fifo, F.fifo + 1, --F.fcount);
			return b;
		}
	case OFFSET_FIFO_STAT:
		return (F.fcount & I2C_FIFO_STAT_CNT_MASK) | (F.rdptr << I2C_FIFO_STAT_RD_PTR_SHIFT);
	default:
		return F.reg[r];
	}
}
static void i2c_write(u16 v, size_t off)
{
	int r = reg_of(off);

	if (r != OFFSET_DATA_PORT)
		REGW("w%zx=%x ", off, v);
	switch (r) {
	case OFFSET_DATA_PORT:
		if (F.fcount >= FIFO_SIZE)
			bad("fifo-overflow");
		else
			F.fifo[F.fcount++] = v;
		return;
	case OFFSET_INTR_STAT:
		F.reg[r] &= ~v;
		return;
	case OFFSET_FIFO_ADDR_CLR:
		if (v & I2C_FIFO_ADDR_CLR)
			F.fcount = F.rdptr = 0;
		return;
	case OFFSET_SOFTRESET:
		if (v & I2C_SOFT_RST)
			soft_reset();
		return;
	case OFFSET_START:
		F.reg[r] = v;
		if (v & I2C_TRANSAC_START)
			start(v);
		return;
	default:
		F.reg[r] = v;
	}
}

static bool in(const volatile void *a, const u8 *mem, size_t size)
{
	return (const u8 *)a >= mem && (const u8 *)a < mem + size;
}
static inline u16 readw(const volatile void *a)
{
	return in(a, dma_mem, sizeof(dma_mem)) ? (u16)dma_read((const u8 *)a - dma_mem)
					       : i2c_read((const u8 *)a - i2c_mem);
}
static inline u32 readl(const volatile void *a)
{
	if (!in(a, dma_mem, sizeof(dma_mem)))
		bad("readl-of-the-controller");
	return dma_read((const u8 *)a - dma_mem);
}
static inline void writew(u16 v, volatile void *a)
{
	if (in(a, dma_mem, sizeof(dma_mem)))
		dma_write(v, (u8 *)a - dma_mem);
	else
		i2c_write(v, (u8 *)a - i2c_mem);
}
static inline void writel(u32 v, volatile void *a)
{
	if (!in(a, dma_mem, sizeof(dma_mem)))
		bad("writel-to-the-controller");
	dma_write(v, (u8 *)a - dma_mem);
}
/* The driver's warm-reset wait, as include/linux/iopoll.h's, bounded in polls */
#define readw_poll_timeout(addr, val, cond, delay_us, timeout_us) ({		\
	int __polls = 0;							\
	for (;;) {								\
		(val) = readw(addr);						\
		if ((cond) || ++__polls > 100)					\
			break;							\
	}									\
	(cond) ? 0 : -ETIMEDOUT; })

/* What memory the channel owes a write to must not go back early */
static void fake_dma_unmap(dma_addr_t iova)
{
	if (F.owed && iova == F.owed_iova)
		bad("unmap-while-the-dma-owes-a-write");
}
static void fake_dma_buf_put(u8 *buf, struct i2c_msg *msg)
{
	struct mapping *m = F.owed ? mapping_of(F.owed_iova) : NULL;

	(void)msg;
	if (m && buf && m->cpu == buf)
		bad("buffer-returned-while-the-dma-owes-a-write");
}
