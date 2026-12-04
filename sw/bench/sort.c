// sort.c - iterative quicksort over a ~2KB array

#define N 512                 // 512 ints = 2048 bytes (fits in 4KB cache)

int arr[N];

static unsigned rng_state = 0x1234567u;
static unsigned xorshift32(void) {
    unsigned x = rng_state;
    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
    rng_state = x;
    return x;
}

static void quicksort(int *a, int n) {
    int lo_stack[64], hi_stack[64];
    int sp = 0;
    lo_stack[sp] = 0; hi_stack[sp] = n - 1; sp++;

    while (sp > 0) {
        sp--;
        int lo = lo_stack[sp], hi = hi_stack[sp];
        if (lo >= hi) continue;

        int pivot = a[hi];
        int i = lo - 1;
        for (int j = lo; j < hi; j++) {
            if (a[j] <= pivot) {        // <-- data-dependent branch
                i++;
                int tmp = a[i]; a[i] = a[j]; a[j] = tmp;
            }
        }
        int tmp = a[i+1]; a[i+1] = a[hi]; a[hi] = tmp;
        int p = i + 1;

        // push the two sub-ranges (larger first so the stack stays small)
        if (p - 1 - lo > hi - (p + 1)) {
            lo_stack[sp] = lo;    hi_stack[sp] = p - 1; sp++;
            lo_stack[sp] = p + 1; hi_stack[sp] = hi;    sp++;
        } else {
            lo_stack[sp] = p + 1; hi_stack[sp] = hi;    sp++;
            lo_stack[sp] = lo;    hi_stack[sp] = p - 1; sp++;
        }
    }
}

int main(void) {
    // fill with a fixed pseudo-random permutation-ish sequence
    unsigned long sum_before = 0;
    for (int i = 0; i < N; i++) {
        arr[i] = (int)(xorshift32() & 0xFFFF);   // 0..65535
        sum_before += (unsigned)arr[i];
    }

    quicksort(arr, N);

    // verify: non-decreasing AND sum preserved
    unsigned long sum_after = 0;
    for (int i = 0; i < N; i++) sum_after += (unsigned)arr[i];
    for (int i = 1; i < N; i++)
        if (arr[i-1] > arr[i]) return 1;         // not sorted
    if (sum_after != sum_before) return 2;       // lost/gained elements

    return 0;
}
