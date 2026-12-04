/* A small bytecode interpreter: one dense switch in a dispatch loop. */
enum { LOADI, ADD, SUB, XOR, AND, SHL, DEC, JNZ, MOV, HALT };
struct insn { unsigned char op, dst, src, imm; };

/* r0 = sum of (i ^ 5) + (i & 3) for i = n down to 1 */
static const struct insn prog[] = {
    {LOADI, 0, 0, 0},  {LOADI, 1, 0, 9}, {LOADI, 4, 0, 5},  {LOADI, 5, 0, 3},
    {MOV, 2, 1, 0},    {XOR, 2, 4, 0},    {ADD, 0, 2, 0},    {MOV, 3, 1, 0},
    {AND, 3, 5, 0},    {ADD, 0, 3, 0},    {SHL, 2, 0, 1},    {SUB, 2, 3, 0},
    {DEC, 1, 0, 0},    {JNZ, 1, 0, 4},    {HALT, 0, 0, 0},
};

static int run(void) {
    int r[8] = {0, 0, 0, 0, 0, 0, 0, 0};
    for (int pc = 0;;) {
        struct insn in = prog[pc++];
        switch (in.op) {
        case LOADI: r[in.dst] = in.imm; break;
        case ADD:   r[in.dst] += r[in.src]; break;
        case SUB:   r[in.dst] -= r[in.src]; break;
        case XOR:   r[in.dst] ^= r[in.src]; break;
        case AND:   r[in.dst] &= r[in.src]; break;
        case SHL:   r[in.dst] <<= in.imm; break;
        case DEC:   r[in.dst]--; break;
        case JNZ:   if (r[in.dst]) pc = in.imm; break;
        case MOV:   r[in.dst] = r[in.src]; break;
        case HALT:  return r[0];
        default:    return -1;
        }
    }
}

int main(void) {
    int expected = 0;
    for (int i = 9; i; i--) expected += (i ^ 5) + (i & 3);
    return run() == expected;
}
