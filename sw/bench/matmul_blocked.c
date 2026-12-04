// matmul_blocked.c

#define N   24
#define BLK 8   

volatile int A[N][N];
volatile int B_mat[N][N];
volatile int C[N][N];

int main(void) {
    int i, j, k, ii, jj, kk, iter;

    for (i = 0; i < N; i++)
        for (j = 0; j < N; j++) {
            A[i][j] = i + j;
            B_mat[i][j] = i - j;
            C[i][j] = 0;
        }

    for (iter = 0; iter < 4; iter++)
        for (i = 0; i < N; i += BLK)
            for (j = 0; j < N; j += BLK)
                for (k = 0; k < N; k += BLK)
                    for (ii = i; ii < i + BLK; ii++)
                        for (jj = j; jj < j + BLK; jj++) {
                            int sum = C[ii][jj];
                            for (kk = k; kk < k + BLK; kk++)
                                sum += A[ii][kk] * B_mat[kk][jj];
                            C[ii][jj] = sum;
                        }

    if (C[0][0] != 17296)      return 1;
    if (C[N-1][N-1] != -33488) return 2;
    {
        long cksum = 0;
        for (i = 0; i < N; i++)
            for (j = 0; j < N; j++)
                cksum += C[i][j];
        if (cksum != 2649600)  return 3;
    }
    return 0;
}
