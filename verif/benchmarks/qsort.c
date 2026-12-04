/* Recursive quicksort of pseudo-random values. */
#define N 18
static int a[N];

static void quicksort(int lo, int hi) {
    if (lo >= hi) return;
    int pivot = a[hi], i = lo;
    for (int j = lo; j < hi; j++) {
        if (a[j] < pivot) {
            int t = a[i]; a[i] = a[j]; a[j] = t;
            i++;
        }
    }
    int t = a[i]; a[i] = a[hi]; a[hi] = t;
    quicksort(lo, i - 1);
    quicksort(i + 1, hi);
}

int main(void) {
    unsigned s = 0x2545F491u, sum = 0, mix = 0;
    for (int i = 0; i < N; i++) {
        s ^= s << 13; s ^= s >> 17; s ^= s << 5;
        a[i] = (int)(s & 1023);
        sum += a[i];
        mix ^= a[i];
    }
    quicksort(0, N - 1);
    for (int i = 0; i < N; i++) {
        if (i && a[i - 1] > a[i]) return 0;
        sum -= a[i];
        mix ^= a[i];
    }
    return sum == 0 && mix == 0;
}
