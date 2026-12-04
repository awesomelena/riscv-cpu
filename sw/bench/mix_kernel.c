// mix_kernel.c

#define SIZE   256
#define PASSES 10

volatile int data[SIZE];

int main(void) {
    int i, pass;
    int sum = 0;

    for (i = 0; i < SIZE; i++)
        data[i] = i % 17;

    for (pass = 0; pass < PASSES; pass++)
        for (i = 0; i < SIZE; i++) {
            int val = data[i];
            val = (val * 3) + 7;          // arithmetic mix
            if (val % 2 == 0) {           // data-dependent branch
                sum += val;
            } else {
                sum -= val;
                if (val > 100)            // second-level branch
                    sum += 1;
            }
            data[i] = val;                // store back
        }

    if (sum != 7795404) return 1;
    return 0;
}
