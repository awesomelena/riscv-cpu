// bsearch.c - repeated binary search over a sorted array larger than the
// cache; real algorithm with a realistic, explainable reuse gradient

#define N       4096          // 16KB sorted array > cache
#define QUERIES 2000          // many lookups -> the top-of-tree gets hammered

int arr[N];

static unsigned rng_state = 0x2468ACEu;
static unsigned xorshift32(void) {
    unsigned x = rng_state;
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    rng_state = x;
    return x;
}

// returns index of key if present, else -1
static int bsearch_idx(const int *a, int n, int key) {
    int lo = 0, hi = n - 1;
    while (lo <= hi) {
        int mid = lo + ((hi - lo) >> 1);   // <-- top mids are hot
        int v = a[mid];
        if (v == key) return mid;
        if (v < key)  lo = mid + 1;
        else          hi = mid - 1;
    }
    return -1;
}

int main(void) {
    // sorted array: arr[i] = 2*i, so keys are even; we query a mix of
    // present (even) and absent (odd) keys to exercise full-depth probes.
    for (int i = 0; i < N; i++) arr[i] = 2 * i;

    unsigned long acc = 0;
    for (int q = 0; q < QUERIES; q++) {
        int key = (int)(xorshift32() % (2 * N));   // 0..2N-1, ~half present
        int idx = bsearch_idx(arr, N, key);
        acc += (unsigned)(idx + 1);                 // +1 so -1 -> 0 contributes
    }

    // recompute expected with the identical PRNG sequence
    rng_state = 0x2468ACEu;
    unsigned long expect = 0;
    for (int q = 0; q < QUERIES; q++) {
        int key = (int)(xorshift32() % (2 * N));
        int idx = (key % 2 == 0 && key / 2 < N) ? key / 2 : -1;
        expect += (unsigned)(idx + 1);
    }
    if (acc != expect) return 1;

    return 0;
}
