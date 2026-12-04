// stream.c 

#define WORDS 1536            // 1536 ints = 6144 bytes > 4KB cache
#define PASSES 30

int buf[WORDS];

int main(void) {
    // init: buf[i] = i (mod something small to keep sums bounded)
    for (int i = 0; i < WORDS; i++)
        buf[i] = i & 0xFF;

    unsigned long acc = 0;
    for (int p = 0; p < PASSES; p++)
        for (int i = 0; i < WORDS; i++)
            acc += (unsigned)buf[i];

    // expected: (sum of i&0xFF for i in 0..WORDS-1) * PASSES
    unsigned long one_pass = 0;
    for (int i = 0; i < WORDS; i++) one_pass += (unsigned)(i & 0xFF);
    if (acc != one_pass * PASSES) return 1;

    return 0;
}
