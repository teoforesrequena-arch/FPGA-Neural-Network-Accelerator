# Contributing

Short version: **simulate before you synthesise, build up rather than down, and
leave a commit history someone can read.**

## The six rules

1. **Simulate before you synthesise.** On a laptop you can see every wire; on
   the board you're nearly blind — it works or it doesn't, and finding out why
   is slow. *If a module has no testbench, it does not exist.*
2. **Fixed-point from day one.** Integers, never floating point — it eats a
   month on a small FPGA and teaches nothing extra. Start at Q4.4; the final
   design tunes the format per tensor (W1 Q1.7, W2 Q2.6, activations Q4.4),
   which recovered what Q4.4-everywhere lost. See the README's number-format table.
3. **Commit daily, write the README as you go.** The repo is the artifact.
4. **Build up, never down.** One MAC cell, then 4×4, then 8×8. Never start by
   writing the whole array and debugging it whole.
5. **Log what broke and what the synthesis report said.**
6. **Don't read ahead of the build.** Theory gets pulled in when a phase asks
   for it.

## Workflow

```bash
git checkout -b <yourname>/<what-it-does>
# ... work, with a testbench ...
make sim TOP=<your_module>        # must pass before you push
git commit -m "uart_tx: baud counter, tb covers 3 baud rates"
git push -u origin <yourname>/<what-it-does>
```

Then open a pull request. `main` stays green — CI runs every self-checking
testbench on each push and PR.

### What a good PR looks like

- One module or one idea per PR.
- A testbench that fails before your change and passes after it.
- The PR description says what you'd expect to see on the board, if it touches
  hardware behaviour.
- Numbers from `make timing` pasted in, if you changed anything on a critical path.

## House style

- Verilog-2001/2005 with `iverilog -g2012`. `always @(posedge clk)` for
  sequential, `always @(*)` for combinational, never both in one block.
- Every combinational `always @(*)` starts with a default assignment. That's the
  whole content of `src/latch_trap.v` — run `make latch` once and you'll never
  forget it.
- Active-low LEDs: the inversion lives in exactly one place per design, next to
  the pin, not sprinkled through the logic.
- Parameters over magic numbers, so the testbench can shrink them (`TICK` in
  `blink.v` is the pattern).
- `snake_case` for signals, `_n` suffix for active-low, `rst_n` for reset.

## Testbenches

Three kinds, use the cheapest one that actually checks something:

1. **Eyeball** (`tb_blink.v`) — you read the waveform. Fine for five vectors.
2. **Self-checking** (`tb_traffic.v`) — `$display` on mismatch, silence means
   pass. This is the default; write this one.
3. **File-driven** (`tb_add8.v` + `tb/gen_vectors.py`) — a Python reference
   model generates vectors, the testbench replays them. Use it once the input
   space is bigger than you can enumerate by hand. This is the Phase 2 pattern.

A testbench must print either `PASS` or a specific failure. Never "done".

## No board? Still plenty to do

Everything except `make flash`, `make flash-perm` and the board-detect half of
`make check` runs with no hardware: all simulation, `make latch`, and
`make timing` (which is synthesis + place-and-route, laptop only). Most of
Phase 2 is board-free.

## Build artifacts

`build/` is gitignored and regenerable. Don't commit `.vvp`, `.vcd`, `.fs`, or
place-and-route JSON. If a number from a log matters, paste the number into the
README or the PR, not the log file into the repo.
