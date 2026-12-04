#include "demo.h"

#define CANVAS_TOP 2
#define CANVAS_ROWS 28
#define BLOCK 127
#define APP_PAINT   (1u << 17)
#define AXIS_VERT   (1u << 16)

static volatile uint32_t traps;
static volatile uint32_t app_cur = 0xFFFFFFFFu;

static uint8_t canvas[CANVAS_ROWS][COLS];
static volatile uint32_t cx = COLS / 2, cy = CANVAS_ROWS / 2;
static volatile uint32_t brush;
static const char *brushname[3] = { "OFF  ", "PAINT", "ERASE" };

static const uint32_t palette[4] = {0xFFFFFF, 0x00FF00, 0xFFFF00, 0x00FFFF};
static volatile uint32_t pal_idx;
static cpi_meter cpi;

static void draw_cell(uint32_t y, uint32_t x) {
    vid_putc((int)(CANVAS_TOP + y), (int)x, (char)canvas[y][x]);
}

static void draw_cursor(void) {
    vid_putc((int)(CANVAS_TOP + cy), (int)cx, '+');
}

static void apply_brush(void) {
    if (brush == 1u) canvas[cy][cx] = BLOCK;
    if (brush == 2u) canvas[cy][cx] = ' ';
}

static void paint_status(void) {
    char num[12];
    vid_puts(1, 0, "BRUSH ");
    vid_puts(1, 6, brushname[brush]);
    vid_puts(1, 14, "POS ");
    vid_puts(1, 18, "      ");
    u32_dec(cx, num); vid_puts(1, 18, num);
    vid_putc(1, 21, ',');
    u32_dec(cy, num); vid_puts(1, 22, num);
}

static void move_cursor(int dir) {
    draw_cell(cy, cx);
    if (MMIO_IRQ & AXIS_VERT) {
        cy = (cy + (uint32_t)(CANVAS_ROWS + dir)) % CANVAS_ROWS;
    } else {
        cx = (cx + (uint32_t)(COLS + dir)) % COLS;
    }
    apply_brush();
    if (brush) draw_cell(cy, cx);
    draw_cursor();
    paint_status();
}

static __attribute__((used, noinline)) void irq_body(void) {
    uint32_t pend = MMIO_IRQ & 0x3Fu;
    uint32_t in_paint = MMIO_IRQ & APP_PAINT;
    traps++;

    if (in_paint) {
        if (pend & 0x1u) move_cursor(+1);
        if (pend & 0x2u) move_cursor(-1);
        if (pend & 0x4u) {
            brush = (brush + 1u) % 3u;
            apply_brush();
            if (brush) draw_cell(cy, cx);
            draw_cursor();
            paint_status();
        }
    } else {
        if (pend & 0x1u) {
            pal_idx = (pal_idx + 1u) & 3u;
            MMIO_FG = palette[pal_idx];
        }
        if (pend & 0x4u)
            __asm__ volatile ("csrw mcycle, zero; csrw minstret, zero");
    }
    MMIO_IRQ = pend;
}

static __attribute__((naked, aligned(4))) void irq_entry(void) {
    __asm__ volatile (
        "addi sp, sp, -64\n"
        "sw ra, 0(sp)\n  sw t0, 4(sp)\n  sw t1, 8(sp)\n  sw t2, 12(sp)\n"
        "sw a0, 16(sp)\n sw a1, 20(sp)\n sw a2, 24(sp)\n sw a3, 28(sp)\n"
        "sw a4, 32(sp)\n sw a5, 36(sp)\n sw a6, 40(sp)\n sw a7, 44(sp)\n"
        "sw t3, 48(sp)\n sw t4, 52(sp)\n sw t5, 56(sp)\n sw t6, 60(sp)\n"
        "call irq_body\n"
        "lw ra, 0(sp)\n  lw t0, 4(sp)\n  lw t1, 8(sp)\n  lw t2, 12(sp)\n"
        "lw a0, 16(sp)\n lw a1, 20(sp)\n lw a2, 24(sp)\n lw a3, 28(sp)\n"
        "lw a4, 32(sp)\n lw a5, 36(sp)\n lw a6, 40(sp)\n lw a7, 44(sp)\n"
        "lw t3, 48(sp)\n lw t4, 52(sp)\n lw t5, 56(sp)\n lw t6, 60(sp)\n"
        "addi sp, sp, 64\n"
        "mret\n");
}

static void enter_counters(void) {
    vid_clear();
    vid_puts(0, 0, "LENAS CPU - LIVE COUNTERS   (SW1: PAINT)");
    vid_puts(1, 0, "SW0 DISPLAY  BTN0 COLOR  BTN2 ZERO");
}

static void enter_paint(void) {
    vid_clear();
    vid_puts(0, 0, "PAINT  SW0 AXIS  BTN0/1 MOVE  BTN2 BRUSH  (SW1: COUNTERS)");
    for (uint32_t y = 0; y < CANVAS_ROWS; y++)
        for (uint32_t x = 0; x < COLS; x++)
            if (canvas[y][x] != ' ') draw_cell(y, x);
    draw_cursor();
    paint_status();
}

int main(void) {
    for (uint32_t y = 0; y < CANVAS_ROWS; y++)
        for (uint32_t x = 0; x < COLS; x++) canvas[y][x] = ' ';

    __asm__ volatile ("csrw mtvec, %0" :: "r"(irq_entry));
    __asm__ volatile ("csrw mie, %0"   :: "r"(1u << 11));
    __asm__ volatile ("csrsi mstatus, 8");

#ifdef SIM
    __asm__ volatile ("csrw mcycle, %0; csrw minstret, %1"
                      :: "r"(0xFFFF0000u), "r"(0xC0000000u));
#endif

    char num[12];
    for (;;) {
        uint32_t app = (MMIO_IRQ & APP_PAINT) ? 1u : 0u;
        if (app != app_cur) {
            app_cur = app;
            if (app) enter_paint(); else enter_counters();
        }

        if (!app) {
            uint32_t val, sel = (MMIO_IRQ & AXIS_VERT) ? 1u : 0u;
            uint32_t c100 = cpi_update(&cpi);
            if (sel == 0u) {
                vid_puts(3, 0, "CPI       ");
                cpi_str(c100, num);
            } else {
                val = rd_mcycle();
                vid_puts(3, 0, "MCYCLE    ");
                u32_dec(val, num);
            }
            vid_puts_pad(3, 10, num, 10);
            vid_puts(5, 0, "TRAPS ");
            u32_dec(traps, num);
            vid_puts_pad(5, 6, num, 6);
        }
        MMIO_LED = 0x8u | (app << 2) | (brush & 3u);

#ifdef SIM
        if (traps >= 6u) return 0;
#endif
    }
}
