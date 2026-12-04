// llist.c 
#define STRIDE_BYTES 4096
#define STRIDE_WORDS (STRIDE_BYTES / 4)

#define NODES_PER_SET 6     // > 4 ways: forces eviction decisions
#define NUM_SETS      4     // hammer 4 distinct sets
#define ITERS         50    // revisit the whole structure many times

#define NUM_NODES (NODES_PER_SET * NUM_SETS)

#define BASE_WORD 0   // relative to the array below

int pool[NODES_PER_SET * STRIDE_WORDS];  

static inline int node_at(int s, int k) { return k * STRIDE_WORDS + s; }

int main(void) {
   
    for (int s = 0; s < NUM_SETS; s++)
        for (int k = 0; k < NODES_PER_SET; k++)
            pool[node_at(s, k)] = s * NODES_PER_SET + k;

    unsigned long acc = 0;
    for (int it = 0; it < ITERS; it++)
        for (int k = 0; k < NODES_PER_SET; k++)
            for (int s = 0; s < NUM_SETS; s++)
                acc += (unsigned)pool[node_at(s, k)];

    unsigned long one_pass = (unsigned long)NUM_NODES * (NUM_NODES - 1) / 2;
    if (acc != one_pass * ITERS) return 1;

    return 0;
}
