/* strlen and strcmp style byte loops over several strings. */
static const char *const words[] = {
    "branch", "branches", "predict", "predictor", "return", "ret", "stack", "stall",
};
#define N 8

__attribute__((noipa)) static int slen(const char *s) {
    int n = 0;
    while (s[n]) n++;
    return n;
}

__attribute__((noipa)) static int scmp(const char *a, const char *b) {
    while (*a && *a == *b) { a++; b++; }
    return (unsigned char)*a - (unsigned char)*b;
}

int main(void) {
    int total = 0, less = 0, equal = 0;
    for (int i = 0; i < N; i++) total += slen(words[i]);
    for (int i = 0; i < N; i++) {
        for (int j = i; j < N; j++) {
            int c = scmp(words[i], words[j]);
            less += c < 0;
            equal += c == 0;
        }
    }
    return total == 49 && equal == N && less == 27;
}
