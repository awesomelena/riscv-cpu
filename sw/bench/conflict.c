// conflict.c 

#define LINES   5                 // > 4 ways: forces conflict
#define STRIDE  256               // ints; 256*4 = 1024 B = SETS*LINE_BYTES
#define ITERS   40

volatile int buf[LINES * STRIDE]; // volatile: keep every access real

int main(void) {
    // seed each line's first word
    for (int l = 0; l < LINES; l++)
        buf[l * STRIDE] = l + 1;

    int acc = 0;
    for (int it = 0; it < ITERS; it++)
        for (int l = 0; l < LINES; l++)
            acc += buf[l * STRIDE];   // same-set, different-line touches

    // expected: each iter adds (1+2+3+4+5)=15, times ITERS=40 -> 600
    if (acc != 15 * ITERS) return 1;
    return 0;
}
