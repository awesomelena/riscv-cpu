#include "demo.h"

int main(void) {
    vid_clear();
    vid_puts(0, 0, "FONT ROM TEST - ASCII 32..127");

    for (int r = 0; r < 6; r++) {
        char lbl[4];
        lbl[0] = (char)('2' + r / 2);
        int base = 32 + r * 16;
        lbl[0] = (char)(base >= 0x60 ? '6' + (base - 0x60) / 16 : '2' + (base - 0x20) / 16);
        lbl[1] = '0';
        lbl[2] = ':';
        lbl[3] = 0;
        vid_puts(3 + 2 * r, 0, lbl);
        for (int c = 0; c < 16; c++)
            vid_putc(3 + 2 * r, 5 + 3 * c, (char)(base + c));
    }

    vid_puts(17, 0, "EACH GLYPH DISTINCT AND SHARP = ROM + ADDRESSING OK");
    MMIO_LED = 0xF;

#ifdef SIM
    return 0;
#else
    for (;;) ;
#endif
}
