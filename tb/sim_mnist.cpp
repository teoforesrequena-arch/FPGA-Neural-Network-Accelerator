// sim_mnist.cpp -- the whole board in Verilator, driven through its serial pins.
//
// 1. Loads all 51,248 bytes of weights over the wire and compares the checksum.
// 2. Classifies the first 20 test images over the wire, comparing all 10 scores.
// 3. Then every image in build/testset.bin, written straight into the data RAM so the
//    simulation does not spend its time on the serial link. All 10 scores, every bit.
//
// Run with: make testset          (LIMIT=500 for a quick one)
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include "Vmnist_top.h"
#include "Vmnist_top___024root.h"
#include "verilated.h"

static const int DIV = 8;                       // must match -GDIV in the Makefile
static Vmnist_top* top;
static uint64_t cycles = 0;
static std::vector<uint8_t> inbox;              // bytes the board has sent
static int rx_state = -1, rx_byte = 0;          // our receiver: clocks into the frame, bits so far

static void tick() {
    top->clk = 0; top->eval();
    top->clk = 1; top->eval();
    cycles++;
    if (rx_state < 0) { if (!top->tx) { rx_state = 0; rx_byte = 0; } }
    else {
        rx_state++;
        if (rx_state % DIV == DIV / 2) {
            int bit = rx_state / DIV;
            if (bit >= 1 && bit <= 8) rx_byte |= top->tx << (bit - 1);
            if (bit == 9) { inbox.push_back((uint8_t)rx_byte); rx_state = -1; }
        }
    }
}
static void put(uint8_t b) {
    int frame = (1 << 9) | (b << 1);            // stop, 8 data bits, start
    for (int i = 0; i < 10; i++) { top->rx = (frame >> i) & 1; for (int k = 0; k < DIV; k++) tick(); }
}
static bool get(uint8_t* out, size_t n) {
    for (long guard = 0; inbox.size() < n; guard++) { if (guard > 5000000) return false; tick(); }
    memcpy(out, inbox.data(), n); inbox.erase(inbox.begin(), inbox.begin() + n);
    return true;
}
static std::vector<uint32_t> hex(const char* path) {
    std::vector<uint32_t> v; unsigned x;
    FILE* f = fopen(path, "r"); if (!f) { printf("FAIL cannot open %s\n", path); exit(1); }
    while (fscanf(f, "%x", &x) == 1) v.push_back(x);
    fclose(f); return v;
}

int main(int argc, char** argv) {
    long limit = argc > 1 ? atol(argv[1]) : 10000;
    top = new Vmnist_top;
    top->rx = 1; top->btn = 1; top->rst_n = 0; for (int i = 0; i < 4; i++) tick();
    top->rst_n = 1; for (int i = 0; i < 50; i++) tick();

    // 1. the weights, over the wire
    std::vector<uint32_t> w = hex("nn/weights.mem"), b = hex("nn/bias.mem");
    if (w.size() != 12736 || b.size() != 76) { printf("FAIL wrong file sizes\n"); return 1; }
    w.insert(w.end(), b.begin(), b.end());
    uint32_t sum = 0, got = 0;
    put(3);
    for (uint32_t v : w) { sum += v; for (int k = 0; k < 4; k++) put(v >> (8 * k)); }
    if (!get((uint8_t*)&got, 4) || got != sum) { printf("FAIL checksum %08x want %08x\n", got, sum); return 1; }
    printf("weights loaded over serial, checksum %08x\n", got);

    // one record per image: 784 pixels, 10 scores (int32), predicted digit, label
    struct Rec { uint8_t px[784]; int32_t score[10]; uint8_t pred, label, pad[2]; };
    static_assert(sizeof(Rec) == 828, "record layout");
    FILE* f = fopen("build/testset.bin", "rb");
    if (!f) { printf("FAIL no build/testset.bin -- run python3 nn/testset.py\n"); return 1; }

    long n = 0, wrong = 0, correct = 0, minc = 1L << 60, maxc = 0;
    Rec r;
    auto* core = top->rootp;
    while (n < limit && fread(&r, sizeof r, 1, f) == 1) {
        int32_t s[10]; uint8_t d = 255;
        if (n < 20) {                           // 2. the honest way
            put(2); for (int i = 0; i < 784; i++) put(r.px[i]);
            if (!get(&d, 1)) { printf("FAIL no answer\n"); return 1; }
            put(4); if (!get((uint8_t*)s, 40)) { printf("FAIL no scores\n"); return 1; }
        } else {                                // 3. the quick way
            for (int i = 0; i < 196; i++) {
                uint32_t v; memcpy(&v, r.px + 4 * i, 4);
                core->mnist_top__DOT__u_core__DOT__u_dram__DOT__g_bank__BRA__0__KET____DOT__mem[i] = (v >> 1) & 0x7F7F7F7Fu;
            }
            uint8_t c[4]; uint32_t used;
            put(1); put(1); put(0);
            if (!get(c, 4)) { printf("FAIL no answer\n"); return 1; }
            memcpy(&used, c, 4);
            if ((long)used < minc) minc = used;
            if ((long)used > maxc) maxc = used;
            for (int i = 0; i < 10; i++) s[i] = (int32_t)core->mnist_top__DOT__u_core__DOT__u_dram__DOT__g_bank__BRA__0__KET____DOT__mem[384 + i];
            d = core->mnist_top__DOT__digit;
        }
        bool ok = d == r.pred && memcmp(s, r.score, 40) == 0;
        if (!ok && wrong++ < 5) printf("FAIL image %ld: hardware says %d, model says %d\n", n, d, r.pred);
        correct += d == r.label;
        n++;
    }
    if (n == 0) { printf("FAIL no images checked\n"); return 1; }
    printf("%ld images, %ld differ from the model, accuracy %.2f%%", n, wrong, 100.0 * correct / n);
    if (maxc) printf(", %ld..%ld clocks per image", minc, maxc);
    printf("\n%s sim_mnist: %ld images, all 10 scores each\n", wrong ? "FAIL" : "PASS", n);
    return wrong ? 1 : 0;
}
