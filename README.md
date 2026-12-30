# FPGA Neural Network Accelerator

**A small chip that recognises handwritten digits — not by running software, but
because the network runs as a circuit, described in Verilog.**

Board: **Sipeed Tang Nano 9K** (Gowin GW1NR-9C, 27 MHz crystal, six active-low LEDs, ~$25).
Toolchain: fully open — yosys, nextpnr, apicula, openFPGALoader, iverilog.

Draw a digit in the browser, or send a 28x28 picture over USB, and the chip answers which digit it is.
A 784 -> 64 -> 10 network runs on a 4x4 systolic array, in 8-bit integers.

**Status:** working on the physical board since 30 December 2026. 200 test images, 200 correct, no
difference from the Python model. In simulation, all 10,000 test images match it on all 10 raw scores.

| At a glance | |
|---|---|
| Accuracy, 10,000 test images | **97.61%** in 8-bit integers (float32: 97.60%), in simulation |
| On the physical board | **200 of 200** correct, identical to the Python model |
| Speed, compute only | **2,081 images/s** at 27 MHz |
| Speed, end to end | **14 images/s**, limited by the serial cable |
| Laptop CPU, one image at a time | 145,000 images/s, about 70x faster than the board |
| Chip used | 16 of 40 multipliers, 37% of the logic, **100% of the block RAM** |
| Power | not measured |

How each number was obtained: [Results](#results). What does not work: [Limitations](#limitations).

![The drawing page: a hand-drawn 3 on the left, the answer 3 and the ten scores on the right](docs/draw.png)

*`make draw`. This screenshot was taken with the simulated board; the page is the same with the real one.*

---

## Draw a digit yourself

```bash
make board      # once: installs what is needed, builds the design and tests the board
make draw       # opens the page; stop with Ctrl-C
```

Draw with a mouse, trackpad or finger. Each time you lift the pen:

1. The laptop turns the strokes into a 28x28 picture the way MNIST's were made: scaled to fit 20x20, centred by its centre of mass.
2. The board classifies it and sends back the digit and its 10 raw scores.
3. The page shows the answer, the picture the chip received, and the scores as percentages (the laptop does that last conversion).
   It also checks the scores against the Python model and says so if a single bit differs.

No board? `pip3 install numpy pyserial`, then `python3 host/draw.py --model` runs the same page with the Python model answering.

It always names a digit, even for a letter or a scribble, because the network has no "none of these" output.

## How it works

```mermaid
flowchart LR
    PC["laptop"] -- "image, 784 bytes" --> RX["uart_rx"] --> CMD["mnist_top\ncommands"]
    CMD --> DR["data RAM\n1 block\npixels, activations, biases"]
    CMD --> WR["weight RAM\n25 blocks\n50,944 weights"]
    WR -- "4 weights / clock" --> ARR["4x4 systolic array\n16 multipliers"]
    DR -- "4 inputs / tile" --> ARR
    ARR --> ACC["4 accumulators\n26 bits"]
    ACC -- "layer 1: shift, saturate, ReLU" --> DR
    ACC -- "layer 2: largest score" --> CMD
    CMD --> TX["uart_tx"] -- "digit, 1 byte" --> PC
```

The weight matrix is cut into 4x4 tiles. A new tile starts every 4 clocks. Its weights follow the
previous tile's inputs through the array, one cell per clock, so nothing waits while they load. The
partial sums collect in 4 accumulators outside the array until a group of 4 neurons is finished.

## Run it

```bash
pip3 install numpy
make testset LIMIT=500                    # no board needed: the whole design in Verilator
make board                                # board plugged in: flash and test everything, in order
make draw                                 # draw a digit in the browser, the board answers
.venv/bin/python host/classify.py 10000   # the whole test set on the board, about 12 minutes
```

If `gowin_pack` stops with `KeyError: 'IRBY_IREG0BL_0'`, your apycula is 0.33, which crashes on multipliers.
`make board` installs 0.36 in `.venv`, and the Makefile then uses that one.

`mnist_top` keeps its weights in block RAM, so the scripts load them each time they start (about 5 s).

## Results

**Data.** [MNIST](https://en.wikipedia.org/wiki/MNIST_database): 55,000 images to train, 5,000 held out to compare
settings, and the separate 10,000-image test set, never used for training, for the numbers below.

**Accuracy and number format** (`make train`). Test set, 10,000 images:

| Format | Bits | Accuracy | Against float32 |
|---|---|---|---|
| float32 | 32 | 97.60% | |
| Q8.8 everywhere | 16 | 97.62% | +0.02 |
| Q4.4 everywhere | 8 | 97.39% | -0.21 |
| Q2.6 everywhere | 8 | 94.11% | -3.49 |
| Q1.7 everywhere | 8 | 80.70% | -16.90 |
| **per tensor: W1 Q1.7, W2 Q2.6, activations Q4.4 (used)** | 8 | **97.61%** | +0.01 |

Differences of a few hundredths are one or two images: noise. Weights are small (at most 0.56 in layer 1)
and want fraction bits; hidden activations reach 9 and want integer bits. One format cannot serve both,
but giving each its own costs nothing in hardware: it only changes one shift.

**Speed**

| | Images/s | How |
|---|---|---|
| Board, compute only | 2,081 | 12,973 clocks at 27 MHz. Counted on the board, identical to the simulation |
| Board, end to end, 115,200 baud | 14 | Measured: 786 bytes on the wire take 68 ms, computing takes 0.5 ms |
| Laptop CPU, one image at a time | 145,000 | same integers, float32 BLAS, median of 20 runs, on a MacBook Pro |
| Laptop CPU, batches of 1000 | 3,630,000 | same |

The CPU is about 70x faster on single images and 1,700x faster in batches. This is a demonstration of the architecture, not a faster computer.

**Resources** (yosys 0.72, nextpnr 0.11.1, `mnist_top`)

| | Used | Available | |
|---|---|---|---|
| LUT4 | 3,206 | 8,640 | 37% |
| DFF | 1,409 | 6,480 | 22% |
| MULT9X9 | 16 | 40 | 40% |
| BSRAM | 26 | 26 | **100%** |
| f_max, post-route | 54 to 62 MHz over 3 seeds | needs 27 | see limitations |

**Power:** not measured. With an inline USB meter, `host/measure.py --watts <reading>` turns it into energy per image.

## Why 4x4 and not 8x8

The 8x8 array is written and passes its testbench (`N` is a parameter), but it does not fit the board:

- It needs 64 multipliers. The chip has 40.
- It reads 8 weights per clock. At that width the weights need all 26 block RAMs, leaving none for the image.
- It would only be about 2x faster for 4x the multipliers, because a tile takes N clocks just to load its weights.

## Limitations

- **The array is busy 24% of the time.** 50,816 useful multiplications in 12,973 clocks x 16 multipliers.
  Loading a tile takes 4 clocks and, with one image at a time, it is used for one. The weight RAM's width sets
  that limit; only processing several images per tile would beat it, and there is no RAM left to hold them.
  (The first version loaded weights through a shift chain and had to wait for the array to empty: 11 clocks
  per tile, 35,185 per image.)
- **The serial link is the end-to-end bottleneck**, by about 140 to 1. `DIV=29` (921,600 baud) helps.
- **The f_max is not trustworthy.** nextpnr's critical path never passes through a multiplier, in this design
  or in `uart_array`, so multiplier delay appears to be missing from its timing data. 27 MHz leaves 37 ns per
  clock, which should be ample, but do not quote 60 MHz as the speed of the array.
- **Weights are lost at power-off** and have to be sent again.
- **MNIST is an easy data set.** 97.6% says the arithmetic is right, not that the network is good. Expect more
  mistakes on your own drawings, whose style it has never seen.

---

## The idea, for anyone joining

An FPGA ships blank — a few thousand logic blocks with a switchboard between
them. You hand it a description of a circuit and it rewires itself to *become*
that circuit. **We are not writing a program that runs on the chip. We are
describing a circuit, and the chip turns into it.** Verilog looks vaguely like
code and behaves nothing like it: everything happens at once, because it is all
wires existing simultaneously, not steps in a list. That is the biggest mental
adjustment here.

A neural network, underneath, is "multiply two numbers, add to a running total",
millions of times. A CPU does those roughly one after another. A **systolic
array** — a grid of multiply-accumulate cells, numbers pumped in from the left
and the top, each cell passing results to its neighbours — does hundreds at
once. Google's TPU packs 16,384 multipliers into this structure. This one has 16.

---

## Getting set up

You need the board to flash anything, but **everything up to `make flash` runs
on a laptop with no hardware at all** — that's most of the work.

```bash
git clone <this repo>
cd FPGA-Neural-Network-Accelerator
make check      # tells you exactly which tools are missing
make sim TOP=traffic
```

Toolchain, all from [oss-cad-suite](https://github.com/YosysHQ/oss-cad-suite-build)
(one download, one PATH line): yosys, nextpnr-himbaechel, gowin_pack/apicula,
openFPGALoader, iverilog, verilator. Plus `brew install surfer` for waveforms
(or gtkwave). `make check` verifies all of it and tries to detect the board.

Two device strings matter, and mixing them up is the classic time sink:

- yosys / nextpnr `--device` → `GW1NR-LV9QN88PC6/I5`
- nextpnr `--vopt family=` and `gowin_pack -d` → `GW1N-9C`

The `C` is part of the date code, not the device ID — which is why the two
strings disagree and why copying one into the other's slot fails confusingly.

`make flash` loads into SRAM and is gone at the next power cycle.
`make flash-perm` writes the SPI flash and survives. Use SRAM while iterating.

---

## Order of operations

```bash
make check                 # 1. is the toolchain really installed
make sim   TOP=blink       # 2. fast loop works (seconds)
make flash TOP=blink       # 3. first light — LEDs walk
make latch                 # 4. latch inference, in the Yosys log
make sim   TOP=traffic     # 5. FSM, self-checking
make timing W=8            # 6. timing — then W=32, W=64
make flash TOP=button_demo # 7. metastability, on hardware
make sim   TOP=add8        # 8. verification, file-based vectors
```

Live in the fast loop. `sim` is seconds; `bit` is minutes.

## What's here

| File | What it's for |
|---|---|
| `src/blink.v` | First light. A one-hot pattern walks the LEDs. `TICK` is a parameter so the testbench can shrink it. |
| `src/latch_trap.v` | Two near-identical modules; one asks for a latch. Run `make latch` and read the difference. |
| `src/traffic.v` | The three-block FSM — state register, next-state logic, output logic. |
| `src/sync2.v` | Two flip-flop synchroniser + edge detector. Goes on the UART line in Phase 1. |
| `src/button_demo.v` | The synchroniser on real hardware. `SAFE=0` bypasses it and miscounts. |
| `src/timing_probe.v` | A W-bit ripple-carry adder between two registers. Change W, watch f_max move. |
| `src/add8.v` | Boring on purpose — the interesting part is `tb/tb_add8.v`. |
| `tb/gen_vectors.py` | Python reference model → test vector file. The Phase 2 pattern in miniature. |
| `src/uart_tx.v`, `src/uart_rx.v` | One byte out, one byte in. |
| `src/pe.v`, `src/delay_line.v`, `src/array.v` | One cell, the staircases, the N x N array. |
| `src/uart_array.v` | Board test: a 4x4 matrix multiply over serial. |
| `src/ram_sdp.v`, `src/mnist_core.v`, `src/mnist_top.v` | Block RAM, the accelerator, the command interface. |
| `nn/` | Train, quantise, export the weights. |
| `tb/fixed_point_model.py`, `nn/quantise.py` | The integer models the hardware must match bit for bit. |
| `tb/sim_mnist.cpp` | The whole board in Verilator, driven through its serial pins. |
| `host/` | The laptop side: the drawing page (`draw.py`), board tests and measurements. |
| `tangnano9k*.cst` | Pin constraints. LEDs are **active low**; the inversion lives in one place per design. |

### The three testbench kinds, in order

1. `tb_blink.v` — you look at the waveform. Fine for five vectors, useless past that.
2. `tb_traffic.v` — self-checking. Silence means success. Run after every edit.
3. `tb_add8.v` — vectors from a file, generated by a Python model. Scales.

**Rule 1 of the project: if a module has no testbench, it does not exist.**

---

## Phase 1 measurements

| Measurement | Number | When |
|---|---|---|
| f_max, ripple-carry adder W=8 | 281.37 MHz | 2026-09-03 |
| f_max, W=32 | 203.17 MHz | 2026-09-03 |
| f_max, W=64 | 153.42 MHz | 2026-09-03 |
| f_max, W=64 pipelined (two stages) | 200.84 MHz | 2026-09-03 |
| `button_demo` SAFE=0 (no synchroniser) | swallowed a press, 19/20 | 2026-09-03 |
| `button_demo` SAFE=1 | 20/20 clean | 2026-09-03 |

The SAFE=0 failure turned out to be a setup violation on a combinational enable
rather than deep metastability — worth knowing before anyone re-runs it.

---

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) first — it's short, and the rules in it
are the ones that decide whether this project finishes.

Licensed MIT, see [LICENSE](LICENSE).
