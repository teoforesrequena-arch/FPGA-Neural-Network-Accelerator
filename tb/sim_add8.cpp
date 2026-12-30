// sim_add8.cpp -- Verilator harness for add8.
// SPEC: "Phase 1 Verilator lab" section 5; walkthrough in "Verilator testbench line by line".
//
// Build and run:  make verilate          (from the repo root)
//
// Reads the same vector file as tb_add8.v. Each line of tb/add8_vectors.txt is
// 25 binary digits: a[8] b[8] expected_sum[9], no spaces -- exactly what
// tb_add8.v loads with $readmemb. (The line-by-line note's draft parsed hex
// with spaces; that would read zero vectors and, without the checks==0 rule,
// print PASS.)

#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vadd8.h"
#include <cstdio>
#include <fstream>
#include <string>

static vluint64_t sim_time = 0;
double sc_time_stamp() { return sim_time; }     // what $time means inside the model

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    Vadd8* dut = new Vadd8;                     // the generated class: one member per port

    Verilated::traceEverOn(true);
    VerilatedVcdC* tfp = new VerilatedVcdC;
    dut->trace(tfp, 99);                        // 99 = every level of hierarchy
    tfp->open("build/add8_verilator.vcd");

    std::ifstream vec("tb/add8_vectors.txt");
    if (!vec) { std::printf("FAIL -- cannot open tb/add8_vectors.txt (run from the repo root)\n"); return 1; }

    int checks = 0, errors = 0;
    std::string line;
    while (std::getline(vec, line)) {
        if (line.size() < 25 || line[0] == '#' || line[0] == '/') continue;   // skip blanks and comments
        unsigned long bits = std::stoul(line.substr(0, 25), nullptr, 2);     // parse 25 binary digits
        unsigned a      = (bits >> 17) & 0xFF;     // top 8 bits
        unsigned b      = (bits >> 9)  & 0xFF;     // next 8
        unsigned expect =  bits        & 0x1FF;    // bottom 9

        dut->a = a;
        dut->b = b;
        dut->eval();                               // "run the circuit" until it settles
        tfp->dump(sim_time++);

        ++checks;
        if (dut->sum != expect) {
            ++errors;
            std::printf("FAIL: %u + %u -> %u, expected %u\n", a, b, (unsigned)dut->sum, expect);
        }
    }

    tfp->close();
    dut->final();
    delete dut;

    if (checks == 0)      { std::printf("FAIL sim_add8 (verilator): no checks ran\n");                 return 1; }
    else if (errors == 0) { std::printf("PASS sim_add8 (verilator): %d vectors\n", checks);           return 0; }
    else                  { std::printf("FAIL sim_add8 (verilator): %d of %d\n", errors, checks);      return 1; }
}
