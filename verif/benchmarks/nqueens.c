/* Recursive backtracking: first solution of 6 queens, attacks kept as bitmasks.
 * (All four solutions would not fit the testbench's 10000-cycle limit at -O0.) */
#define N 6
static int col[N];

static int place(int row, unsigned cols, unsigned diag, unsigned anti) {
    if (row == N) return 1;
    unsigned used = cols | diag | anti;
    for (int c = 0; c < N; c++) {
        unsigned bit = 1u << c;
        if (used & bit) continue;
        col[row] = c;
        if (place(row + 1, cols | bit, (diag | bit) << 1, (anti | bit) >> 1)) return 1;
    }
    return 0;
}

int main(void) {
    static const int want[N] = {1, 3, 5, 0, 2, 4};
    if (!place(0, 0, 0, 0)) return 0;
    for (int i = 0; i < N; i++) {
        if (col[i] != want[i]) return 0;
    }
    return 1;
}
