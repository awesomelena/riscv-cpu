// scanmix.c - the SLRU showcase

#define HOT_INTS   256               /* 1 KB  */
#define SCAN_INTS  4096              /* 16 KB */
#define ITERS      6

volatile int hot[HOT_INTS];
volatile int scan[SCAN_INTS];

int main(void) {
    int i, it;
    int acc_hot = 0, acc_scan = 0;

    for (i = 0; i < HOT_INTS; i++)  hot[i]  = 1;      // seed
    for (i = 0; i < SCAN_INTS; i++) scan[i] = 2;

    for (it = 0; it < ITERS; it++) {
       
        for (i = 0; i < HOT_INTS; i++) acc_hot += hot[i];
        for (i = 0; i < HOT_INTS; i++) acc_hot += hot[i];
        
        for (i = 0; i < SCAN_INTS; i += 8) acc_scan += scan[i];
    }

    if (acc_hot  != 2 * ITERS * HOT_INTS)  return 1;
    if (acc_scan != 2 * ITERS * (SCAN_INTS / 8)) return 2;
    return 0;
}
