# Roadmap

Four phases after the foundations. Timeline is a target, not a promise; the
milestone that matters is **first correct digit classified on hardware**.

## Phase 0 — Foundations ✅ *(closed 2026-09-09)*

Digital design theory (Mutlu's DDCA lectures 1–6) and HDLBits through the whole
"Verilog Language" section. Board ordered day one — shipping is the long pole.

## Phase 1 — Toolchain and first light *(in progress)*

- [x] yosys / nextpnr / apicula installed, blink synthesised and flashed
- [x] Three f_max numbers from `make timing` at W=8, 32, 64, plus the pipelined W=64
- [x] `button_demo` flashed both ways — synchroniser on and off
- [x] Verilator running one trivial testbench with a readable waveform
- [ ] **UART working both directions** — laptop → board → laptop
  - [x] `uart_tx` — baud counter + shift-out FSM, testbench first
  - [x] Flash it sending one byte on a timer; `screen /dev/cu.usbserial-* 115200` sees it
  - [x] `uart_rx` — start-bit detect, mid-bit sample, **RX pin through `sync2.v` first**
  - [ ] Loopback: type a character, get the same character back

> UART needs no PLL and no second clock domain. 27 MHz ÷ 115200 = 234.375, so a
> plain counter with divisor **234** gives 0.16% baud error — an order of
> magnitude inside the ~2% a UART tolerates.

Expect most of this phase to be installation rather than logic. Everyone
underestimates it; nobody skips it successfully.

## Phase 2 — The array *(~6 weeks)*

- [ ] Read the Telesens systolic-array article properly
- [x] One fixed-point multiply-accumulate cell, with a passing testbench
- [x] 4×4 array *(simulated; on the board: `host/array_test.py`)*
- [x] 8×8 array *(passes in simulation; does not fit the board, see README)* with correct data staging — getting the skewed input timing right
      is the actual difficulty
- [x] Every module has a passing testbench *before* it touches the board

## Phase 3 — Real weights, real inference *(~8 weeks)*

- [x] Train an MNIST network (plain numpy in the end) — 784 → 64 → 10 is plenty
- [x] Quantisation script: float32 → fixed-point, **measure the accuracy lost**
- [ ] Weights loaded into the board's on-chip memory *(works in simulation)*
- [ ] Image streamed in over UART, prediction streamed back *(works in simulation)*
- [ ] **First correct digit classified on hardware** ← the milestone that matters
- [ ] Tiny CNN as a stretch goal, if the space allows

## Phase 4 — Measure and write up *(~4 weeks)*

- [ ] Throughput — inferences per second
- [x] Resource usage — LUTs, DSP blocks, memory
- [ ] Power estimate
- [ ] **Comparison table against the same network on a laptop CPU**
- [ ] README: architecture diagram, the numbers, an honest list of limitations

> **The numbers are the deliverable.** "I built an accelerator" is a hobby
> claim. "3.2× the throughput at a fortieth of the power — here's the table and
> here's the methodology" is an engineering claim.
