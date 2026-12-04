/* Recursion 32 deep, repeated, so small return-address stacks overflow. */
#define DEPTH 32

/* work after the call keeps gcc from turning this into a loop */
__attribute__((noipa)) static unsigned down(unsigned n) {
    if (n == 0) return 1;
    unsigned r = down(n - 1);
    return (r ^ (r << 1)) + n;
}

int main(void) {
    unsigned want = 1;
    for (unsigned n = 1; n <= DEPTH; n++) want = (want ^ (want << 1)) + n;
    for (int i = 0; i < 5; i++) {
        if (down(DEPTH) != want) return 0;
    }
    return 1;
}
