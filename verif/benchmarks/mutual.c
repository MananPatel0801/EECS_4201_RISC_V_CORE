/* Two mutually recursive functions. */
__attribute__((noipa)) static unsigned pong(unsigned n);

__attribute__((noipa)) static unsigned ping(unsigned n) {
    if (n == 0) return 1;
    unsigned r = pong(n - 1);
    return (r ^ (r << 1)) + n;
}

__attribute__((noipa)) static unsigned pong(unsigned n) {
    if (n == 0) return 2;
    unsigned r = ping(n - 1);
    return (r ^ (r >> 1)) + 3;
}

int main(void) {
    unsigned sum = 0, want = 0;
    for (unsigned n = 1; n <= 13; n++) sum += ping(n);
    for (unsigned n = 1; n <= 13; n++) {
        unsigned v = (n & 1) ? 2 : 1;            /* value at depth 0 */
        for (unsigned k = 1; k <= n; k++)
            v = ((n - k) & 1) ? (v ^ (v >> 1)) + 3 : (v ^ (v << 1)) + k;
        want += v;
    }
    return sum == want;
}
