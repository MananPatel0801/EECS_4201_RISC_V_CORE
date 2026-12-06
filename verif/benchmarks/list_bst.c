/* Linked-list walk, then recursive BST insert and in-order traversal. */
#define N 16
struct node { int key; struct node *next; struct node *left, *right; };
static struct node pool[N];
static int out[N];
static int count;

static struct node *insert(struct node *root, struct node *n) {
    if (!root) return n;
    if (n->key < root->key) root->left = insert(root->left, n);
    else root->right = insert(root->right, n);
    return root;
}

static void inorder(const struct node *n) {
    if (!n) return;
    inorder(n->left);
    out[count++] = n->key;
    inorder(n->right);
}

int main(void) {
    int sum = 0;
    for (int i = 0; i < N; i++) {
        pool[i].key = ((i << 4) + i + 7) & 63;          /* distinct below 64 */
        pool[i].left = pool[i].right = 0;
        pool[i].next = (i + 1 < N) ? &pool[i + 1] : 0;
        sum += pool[i].key;
    }
    for (int pass = 0; pass < 2; pass++) {
        int walked = 0;
        for (const struct node *p = pool; p; p = p->next) walked += p->key;
        if (walked != sum) return 0;
    }
    struct node *root = 0;
    for (struct node *p = pool; p; p = p->next) root = insert(root, p);
    inorder(root);
    if (count != N) return 0;
    for (int i = 0; i < N; i++) {
        if (i && out[i - 1] >= out[i]) return 0;
        sum -= out[i];
    }
    return sum == 0;
}
