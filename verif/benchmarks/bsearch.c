/* Many binary searches over a sorted array, half hits and half misses. */
#define N 64
static int a[N];

static int bsearch_idx(int key) {
    int lo = 0, hi = N - 1;
    while (lo <= hi) {
        int mid = (lo + hi) >> 1;
        if (a[mid] == key) return mid;
        if (a[mid] < key) lo = mid + 1;
        else hi = mid - 1;
    }
    return -1;
}

int main(void) {
    for (int i = 0; i < N; i++) a[i] = i + i + i + 1;   /* 1, 4, 7, ... */
    int hits = 0, k = 5;
    for (int i = 0; i < 18; i++) {
        int want = (i & 1) ? a[k] : a[k] + 1;           /* a[k] + 1 is never present */
        int got = bsearch_idx(want);
        if (got != ((i & 1) ? k : -1)) return 0;
        hits += got >= 0;
        k = (k + 29) & (N - 1);
    }
    return hits == 9;
}
