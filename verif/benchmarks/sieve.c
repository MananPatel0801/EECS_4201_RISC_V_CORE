/* Sieve of Eratosthenes. */
#define N 100
static char composite[N];

int main(void) {
    int primes = 0;
    for (int i = 0; i < N; i++) composite[i] = 0;
    for (int i = 2; i < N; i++) {
        if (composite[i]) continue;
        primes++;
        for (int j = i + i; j < N; j += i) composite[j] = 1;
    }
    return primes == 25;
}
