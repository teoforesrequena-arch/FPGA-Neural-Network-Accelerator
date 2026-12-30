# tnn9k-lab — working agreement

A Tang Nano 9K (Gowin GW1N-9C) lab: the Phase 0–1 exercises for an FPGA neural
network accelerator. Read `CONTRIBUTING.md` first — it is the source of truth
for the six project rules, the branch/PR workflow, the Verilog house style and
the three kinds of testbench. This file is the short version plus the things an
AI assistant specifically gets wrong here.

## The design specs are not in this repo

They live in the author's Obsidian vault, in `LINKS/labs/`. This repo holds the
code, the build and the house rules; it does not hold the per-module
specifications. A session that reads only this repo is missing them.

| Module | Spec |
|---|---|
| `uart_tx` | "Phase 1 UART lab" section 6 — interface, the two counters, the shift-register frame, three traps, the `DIV` trick, testbench checklist, test byte values |
| `uart_rx` | Same note, section 7 (sketch only until `uart_tx` works) |
| MAC cell, array | "The MAC cell", "Systolic arrays" (`LINKS/theory/`) |

If you do not have access to those notes, **say so and ask** rather than
inventing a specification. A restated spec is worse than none: `tb/tb_uart_tx.v`
once carried its own copy of the section 6.5 checklist and the two drifted apart within
a week.

## Non-negotiables

1. **Simulate before you synthesise.** If a module has no testbench, it does not
   exist. `make sim TOP=<module>` must pass before anything is pushed.
2. **A testbench that runs zero checks is a failure, not a pass.** `iverilog`
   and `vvp` exit 0 even when a testbench prints a mismatch — which is why CI
   greps the logs for `FAIL|ERROR|MISMATCH` as a separate step. Count the checks
   performed and fail the run if the count is zero, and give every testbench a
   watchdog so a hung DUT is a red X rather than a stuck job.
3. **Build up, never down.** One cell, then 2x2, then 4x4, then 8x8. Never write
   the whole array and debug it whole.
4. **Fixed-point, no floating point.** See `LINKS/theory/Fixed-point arithmetic`.
5. **Default assignment at the top of every `always @(*)`.** `make latch` exists
   to make this reflex permanent — and note the defence is the default
   assignment, not the tool: Yosys 0.68 ships an inferred latch as a `DLN` with
   zero errors, while 0.33 refuses the same code.

## Board facts worth not rediscovering

- 27 MHz crystal. `nextpnr` must be run with `--freq 27` or every timing report
  is measured against its 12 MHz default and means nothing.
- Read the **post-route** f_max, not the post-placement estimate. `nextpnr`
  prints two and they have disagreed by 14%.
- Placement is seed-dependent; a ~4% f_max spread between runs is normal. Do not
  read significance into a single number.
- Resource ceiling: 8640 LUT4, 6480 DFF, 26 BSRAM, and **40 multipliers**
  (20 MULT18X18 that each split into two MULT9X9 — the same silicon counted
  twice, not additive). An 8x8 array needs 64. This is a known open problem.
- `rst_n` is active-low on S1, pin 4. LEDs are active-low, and the inversion
  lives in exactly one place per design, next to the pin.

## Known toolchain bug

`get_pll_bels` in apycula's `gowin_pack.py` (`class GW1N_9C`) assigns `offx`
only inside the `bel.x > 27` branch with no `else`, so any rPLL placed at
x <= 27 — where nextpnr puts it by default — crashes `gowin_pack` with
`UnboundLocalError`. The sibling `GW1N_9` class has the correct
`else: offx = 1`. Not on the critical path: the UART needs no PLL, since
27 MHz / 115200 = 234.375 and a divisor of 234 gives 0.16% error.
