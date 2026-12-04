#include "demo.h"

int paint_main(void);
int demo_irq_main(void);
int hello_main(void);
int charset_main(void);

#define PEND_BTN   0x7u
#define PEND_ALL   0x3Fu
#define LEVEL_SW0  (1u << 16)

int main(void) {
    vid_clear();
    vid_puts(0, 0, "LENAS CPU  -  RV32IM, 5-STAGE PIPELINE, 100 MHZ");
    vid_puts(1, 0, "I$ 16 KB DIRECT-MAPPED  D$ 4 KB 4-WAY WB LRU + STREAM BUFFER  TAGE + BTB 256");
    vid_puts(3, 0, "CHOOSE A PROGRAM:");
    vid_puts(5, 2, "BTN0           PAINT + LIVE COUNTERS");
    vid_puts(6, 2, "BTN1           COUNTERS + INTERRUPT LOG");
    vid_puts(7, 2, "BTN2           HELLO: THE CPU MEASURES ITS OWN CPI");
    vid_puts(8, 2, "SW0 UP + BTN2  FONT TEST");
    vid_puts(10, 2, "BTN3           RESET (BACK TO THIS MENU)");
    MMIO_LED = 0x4u;

    uint32_t pend;
    do {
        pend = MMIO_IRQ & PEND_BTN;
    } while (pend == 0u);
    uint32_t sw0 = MMIO_IRQ & LEVEL_SW0;
    MMIO_IRQ = PEND_ALL;

    if (pend & 0x1u) return paint_main();
    if (pend & 0x2u) return demo_irq_main();
    if (sw0)         return charset_main();
    return hello_main();
}
