// reuse.c

#define HOT_WORDS  256            // 1KB hot set - revisited every iter
#define COLD_WORDS 2048           // 8KB streaming tail - no reuse (>4KB cache)
#define ITERS      6

int hot[HOT_WORDS];
int cold[COLD_WORDS];

int main(void) {
    for (int i = 0; i < HOT_WORDS;  i++) hot[i]  = i + 1;
    for (int i = 0; i < COLD_WORDS; i++) cold[i] = (i & 7) + 1;

    unsigned long acc = 0;
    for (int it = 0; it < ITERS; it++) {
        for (int c = 0; c < COLD_WORDS; c++) {
            acc += (unsigned)cold[c];
            if ((c & 127) == 0) {     
                for (int h = 0; h < HOT_WORDS; h++)
                    acc += (unsigned)hot[h];  
            }
        }
    }

  
    unsigned long cold_sum = 0;
    for (int i = 0; i < COLD_WORDS; i++) cold_sum += (unsigned)((i & 7) + 1);
    unsigned long hot_sum = 0;
    for (int i = 0; i < HOT_WORDS; i++) hot_sum += (unsigned)(i + 1);
    
    unsigned long hot_reads_per_iter = COLD_WORDS / 128;
    unsigned long expect = (cold_sum + hot_sum * hot_reads_per_iter) * ITERS;
    if (acc != expect) return 1;

    return 0;
}
