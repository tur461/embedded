/* Bare-metal AArch64 demo for the Raspberry Pi 4 (BCM2711), no OS, no libc.
 * Uses the mini UART (already set up at 115200 by the firmware/U-Boot), reads CPU
 * system registers, the 1 MHz system timer and the GPIO level register, then resets
 * the board with the PM watchdog so the netboot setup brings Linux back. */
typedef unsigned long u64;
typedef unsigned int u32;

#define PERI        0xfe000000UL                    /* ARM-side peripheral base (low-peripheral mode) */
#define AUX_MU_IO   (*(volatile u32 *)(PERI + 0x215040))
#define AUX_MU_LSR  (*(volatile u32 *)(PERI + 0x215054))
#define SYST_CLO    (*(volatile u32 *)(PERI + 0x003004))
#define GPLEV0      (*(volatile u32 *)(PERI + 0x200034))
#define PM_RSTC     (*(volatile u32 *)(PERI + 0x10001c))
#define PM_WDOG     (*(volatile u32 *)(PERI + 0x100024))
#define PM_PASSWORD 0x5a000000

static void putc(char c)
{
    if (c == '\n') putc('\r');
    while (!(AUX_MU_LSR & 0x20)) ;                  /* wait: TX FIFO can accept a byte */
    AUX_MU_IO = c;
}
static void puts(const char *s) { while (*s) putc(*s++); }
static void puthex(u64 v)
{
    puts("0x");
    for (int i = 60; i >= 0; i -= 4) putc("0123456789abcdef"[(v >> i) & 0xf]);
}
static void line(const char *name, u64 v) { puts(name); puthex(v); putc('\n'); }

#define READ_SYSREG(r) ({ u64 v_; __asm__ volatile("mrs %0, " #r : "=r"(v_)); v_; })

int main(void)
{
    puts("\n=== bare metal on BCM2711 ===\n");
    line("CurrentEL   = ", READ_SYSREG(CurrentEL) >> 2);   /* exception level (2 = EL2 under U-Boot) */
    line("MIDR_EL1    = ", READ_SYSREG(midr_el1));         /* 0x410fd083 = Cortex-A72 r0p3 */
    line("MPIDR_EL1   = ", READ_SYSREG(mpidr_el1));
    line("CNTFRQ_EL0  = ", READ_SYSREG(cntfrq_el0));       /* generic-timer frequency, Hz */
    line("GPLEV0      = ", GPLEV0);                         /* levels of GPIO 0..31 */

    u32 t0 = SYST_CLO;
    u64 c0 = READ_SYSREG(cntpct_el0);
    while (SYST_CLO - t0 < 1000000) ;                       /* 1 s on the 1 MHz system timer */
    u64 c1 = READ_SYSREG(cntpct_el0);
    line("ARM timer ticks in 1 s of system timer = ", c1 - c0);

    puts("resetting via PM watchdog...\n");
    while (!(AUX_MU_LSR & 0x40)) ;                          /* wait until TX is completely idle */
    PM_WDOG = PM_PASSWORD | 10;
    PM_RSTC = PM_PASSWORD | 0x20;                           /* full reset */
    for (;;) __asm__ volatile("wfe");
}
