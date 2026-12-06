/* One small helper called from five call sites: its return target keeps
 * changing, which a BTB alone predicts badly. */
__attribute__((noipa)) static int step(int x) {
    return x + 3;
}

int main(void) {
    int a = 0;
    for (int i = 0; i < 44; i++) {
        a = step(a);
        a = step(a) ^ 1;
        a = step(a);
        a = step(a) ^ 1;
        a = step(a);
    }
    int want = 0;
    for (int i = 0; i < 44; i++) want = ((((want + 6) ^ 1) + 6) ^ 1) + 3;
    return a == want;
}
