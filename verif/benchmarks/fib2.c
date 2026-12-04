/* Recursive Fibonacci: returns go to two different call sites. */
__attribute__((noipa)) static int fib(int n) {
    if (n < 2) return n;
    int a = fib(n - 1);
    int b = fib(n - 2);
    return a + b;
}

int main(void) {
    return fib(10) == 55;
}
