#include <support.h>

extern volatile unsigned int tohost;
static unsigned int c0, i0;

static void
con_putc (char c)
{
  tohost = ((unsigned int) (unsigned char) c << 8) | 2u;
}

static void
con_puts (const char *s)
{
  while (*s)
    con_putc (*s++);
}

static void
con_putu (unsigned int v)
{
  char b[11];
  int n = 0;
  do
    {
      b[n++] = (char) ('0' + v % 10u);
      v /= 10u;
    }
  while (v);
  while (n)
    con_putc (b[--n]);
}

void
initialise_board (void)
{
  extern char __tls_base[];
  __asm__ volatile ("mv tp, %0" : : "r" (__tls_base));
}

void __attribute__ ((noreturn))
_exit (int code)
{
  tohost = ((unsigned int) code << 1) | 1u;
  for (;;)
    ;
}

void __attribute__ ((noinline)) __attribute__ ((externally_visible))
start_trigger (void)
{
  __asm__ volatile ("csrr %0, mcycle" : "=r" (c0));
  __asm__ volatile ("csrr %0, minstret" : "=r" (i0));
}

void __attribute__ ((noinline)) __attribute__ ((externally_visible))
stop_trigger (void)
{
  unsigned int c, i;
  __asm__ volatile ("csrr %0, mcycle" : "=r" (c));
  __asm__ volatile ("csrr %0, minstret" : "=r" (i));
  con_puts ("EMBENCH cycles ");
  con_putu (c - c0);
  con_puts (" instret ");
  con_putu (i - i0);
  con_putc ('\n');
}
