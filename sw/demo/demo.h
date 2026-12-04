#ifndef DEMO_H
#define DEMO_H

#include <stdint.h>

#define MMIO_UART   (*(volatile uint32_t *)0x40000000u)
#define MMIO_IRQ    (*(volatile uint32_t *)0x40000004u)
#define MMIO_LED    (*(volatile uint32_t *)0x40000008u)
#define MMIO_FG     (*(volatile uint32_t *)0x4000000Cu)
#define MMIO_BG     (*(volatile uint32_t *)0x40000010u)
#define CHAR_BASE   ((volatile uint8_t *)0x40001000u)

#define COLS 80
#define ROWS 30

static inline void uart_putc(char c) {
    while (!(MMIO_UART & 1u)) ;
    MMIO_UART = (uint32_t)(uint8_t)c;
}

static inline void uart_puts(const char *s) {
    while (*s) uart_putc(*s++);
}

static inline void vid_putc(int row, int col, char c) {
    CHAR_BASE[row * COLS + col] = (uint8_t)c;
}

static inline void vid_puts(int row, int col, const char *s) {
    while (*s && col < COLS) vid_putc(row, col++, *s++);
}

static inline void vid_puts_pad(int row, int col, const char *s, int width) {
    int i = 0;
    while (s[i] && i < width && col + i < COLS) { vid_putc(row, col + i, s[i]); i++; }
    for (; i < width && col + i < COLS; i++) vid_putc(row, col + i, ' ');
}

static inline void vid_clear(void) {
    for (int i = 0; i < COLS * ROWS; i++) CHAR_BASE[i] = ' ';
}

static inline uint32_t rd_mcycle(void)   { uint32_t v; __asm__ volatile ("csrr %0, mcycle"   : "=r"(v)); return v; }
static inline uint32_t rd_minstret(void) { uint32_t v; __asm__ volatile ("csrr %0, minstret" : "=r"(v)); return v; }

#ifdef SIM
#define CPI_WINDOW 5000u
#else
#define CPI_WINDOW 10000000u
#endif
typedef struct { uint32_t c0, i0, cpi100; } cpi_meter;

static inline uint32_t cpi_update(cpi_meter *m) {
    uint32_t c = rd_mcycle(), i = rd_minstret();
    uint32_t dc = c - m->c0, di = i - m->i0;
    if (dc >= CPI_WINDOW) {
        if (dc < 40000000u && di != 0u && di <= dc)
            m->cpi100 = (dc * 100u) / di;
        m->c0 = c;
        m->i0 = i;
    }
    return m->cpi100;
}

static inline void cpi_str(uint32_t cpi100, char *buf) {
    int p = 0;
    uint32_t w = cpi100 / 100u;
    if (w >= 10u) buf[p++] = (char)('0' + (w / 10u) % 10u);
    buf[p++] = (char)('0' + w % 10u);
    buf[p++] = '.';
    buf[p++] = (char)('0' + (cpi100 / 10u) % 10u);
    buf[p++] = (char)('0' + cpi100 % 10u);
    buf[p] = 0;
}

static inline int u32_dec(uint32_t v, char *buf) {
    char tmp[10];
    int n = 0;
    if (v == 0) { buf[0] = '0'; buf[1] = 0; return 1; }
    while (v) { tmp[n++] = (char)('0' + v % 10u); v /= 10u; }
    for (int i = 0; i < n; i++) buf[i] = tmp[n - 1 - i];
    buf[n] = 0;
    return n;
}

#endif
