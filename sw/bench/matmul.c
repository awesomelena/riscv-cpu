// matmul.c - 16x16 Matrix Multiplication
// Tests loops, stride accesses, and temporal reuse. Highly cacheable.

#define N 16

// Globals (will go in .bss and be zeroed by crt0)
int A[N][N];
int B[N][N];
int C[N][N];

int main() {
    // 1. Initialize matrices
    for (int i = 0; i < N; i++) {
        for (int j = 0; j < N; j++) {
            A[i][j] = i + j;
            B[i][j] = i - j;
        }
    }

    // 2. Multiply A * B
    for (int i = 0; i < N; i++) {
        for (int j = 0; j < N; j++) {
            int sum = 0;
            for (int k = 0; k < N; k++) {
                sum += A[i][k] * B[k][j];
            }
            C[i][j] = sum;
        }
    }

    // 3. Simple verification check to ensure no silent failures
    // C[0][0] = sum_k A[0][k]*B[k][0] = sum_k (k)*(k) = sum_{k=0..15} k^2 = 1240
    if (C[0][0] != 1240) return 1; // verified against host reference

    return 0; // Success
}