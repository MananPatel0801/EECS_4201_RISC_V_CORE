/* Recursion 32 deep, repeated, so small return-address stacks overflow.
 * Two call sites, picked in an irregular order: the BTB cannot guess which one
 * a return goes back to, so every stack entry lost to overflow costs. */
#define DEPTH 32
#define SITES 0xB2D4A659u   /* bit n picks the call site at depth n */

/* work after the calls keeps gcc from turning this into a loop */
__attribute__((noipa)) static unsigned down(unsigned n) {
    if (n == 0) return 1;
    unsigned r;
    if ((SITES >> (n - 1)) & 1) {
        r = down(n - 1);
        r = (r ^ (r << 1)) + n;
    } else {
        r = down(n - 1);
        r = (r ^ (r >> 3)) + n + 7;
    }
    return r;
}

int main(void) {
    unsigned want = 1;
    for (unsigned n = 1; n <= DEPTH; n++)
        want = ((SITES >> (n - 1)) & 1) ? (want ^ (want << 1)) + n : (want ^ (want >> 3)) + n + 7;
    for (int i = 0; i < 4; i++) {
        if (down(DEPTH) != want) return 0;
    }
    return 1;
}
