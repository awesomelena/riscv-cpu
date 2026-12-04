// histogram.c - scattered writes into bins

#define NBINS  64            // 64 ints = 256 bytes - easily fits in cache
#define NELEMS 4000          // input elements (drives write volume)

int bins[NBINS];

static unsigned rng_state = 0xC0FFEEu;
static unsigned xorshift32(void) {
    unsigned x = rng_state;
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    rng_state = x;
    return x;
}

int main(void) {
    for (int i = 0; i < NBINS; i++) bins[i] = 0;

    for (int e = 0; e < NELEMS; e++) {
        unsigned b = xorshift32() % NBINS;
        bins[b] += 1;
    }

    unsigned long total = 0;
    for (int i = 0; i < NBINS; i++) total += (unsigned)bins[i];
    if (total != NELEMS) return 1;

    return 0;
}
