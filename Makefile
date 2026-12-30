# Tang Nano 9K lab -- Makefile
#
#   make sim   TOP=traffic      simulate + self-check (fast loop, seconds)
#   make wave  TOP=traffic      same, then open the waveform
#   make latch                  show the latch-inference trap in the Yosys log
#   make bit   TOP=blink        synthesise -> place & route -> bitstream
#   make flash TOP=blink        load into SRAM (gone at power cycle)
#   make flash TOP=button_demo SAFE=0   same, but bypass the synchroniser (the broken one)
#   make flash-perm TOP=blink   write to SPI flash (survives power cycle)
#   make flash TOP=uart_tx_top  send 'A' over USB serial -- picks tangnano9k_uart.cst automatically
#   make sim   TOP=uart_rx      receiver: 5 test bytes, broken frame, glitch, 256-byte tx->rx loopback
#   make flash TOP=uart_loopback  echo: type in screen, get the same character back (tx + rx pins)
#   make lint                   verilator --lint-only -Wall over every module in src/
#   make verilate               add8 through Verilator, checked against tb/add8_vectors.txt
#
#   make model                  regenerate the array test vectors from the Python reference model
#   make sim   TOP=array        2x2, 4x4 and 8x8 systolic arrays against those vectors
#   make flash TOP=uart_array   4x4 matrix multiply over serial, then: python3 host/array_test.py
#   make train                  train the network and export its quantised weights (nn/)
#   make sim   TOP=mnist_core   the accelerator on 4 test images, bit-exact
#   make testset                the whole board in Verilator on all 10,000 test images (LIMIT=500 for a quick one)
#   make flash TOP=mnist_top    the real thing, then: python3 host/classify.py
#   make flash TOP=mnist_top DIV=29     same at 921600 baud, then: BAUD=921600 python3 host/classify.py
#
#   make board                  ALL the board tests in one go, results in board-results.txt
#   make draw                   draw a digit in the browser, the board classifies it
#
#   make timing W=32            report max frequency for a W-bit adder path
#   make check                  is the toolchain actually installed
#   make clean
#
# Live in the fast loop. `sim` is seconds; `bit` is minutes.

# The toolchain sits next to this repo. Added last, so tools you installed yourself win.
export PATH := $(PATH):$(CURDIR)/../oss-cad-suite/bin

TOP    ?= blink
W      ?= 8
PIPE   ?= 0          # timing_probe only: 0 = one-cycle adder, 1 = two-stage split
SAFE   ?= 1          # button_demo only: 1 = two-flop synchroniser, 0 = raw pin (the broken one)

DIV    ?=             # serial designs only: clocks per bit. Empty = the module's own 234 (115200 baud)
LIMIT  ?= 10000        # testset only: how many images

DEVICE := GW1NR-LV9QN88PC6/I5
FAMILY := GW1N-9C
# Any TOP starting uart_ gets the constraint file with the serial pin enabled.
# The others keep the four-port file -- nextpnr objects to a .cst naming a port the design lacks.
# Designs that also listen need the receive pin, so they get their own file.
LISTENS := uart_loopback uart_array mnist_top
CST    := $(if $(filter $(LISTENS),$(TOP)),tangnano9k_loopback.cst,$(if $(filter uart_%,$(TOP)),tangnano9k_uart.cst,tangnano9k.cst))
BOARD  := tangnano9k
FREQ   := 27          # the onboard crystal. Without this nextpnr checks against its 12 MHz default and every report lies.
BUILD  := build
# `make board` installs a working gowin_pack here; see the note in host/run_board.sh
PACK   := $(firstword $(wildcard .venv/bin/gowin_pack) gowin_pack)

# Yosys gets every module and throws away what TOP does not use.
SRC := $(wildcard src/*.v)
TB  := tb/tb_$(TOP).v

.PHONY: sim wave synth pnr bit flash flash-perm timing latch check clean vectors lint verilate model train testset board draw

$(BUILD):
	@mkdir -p $(BUILD)

# ---- fast loop: simulation ------------------------------------------------

sim: | $(BUILD)
	iverilog -g2012 -y src -Isrc -o $(BUILD)/$(TOP).vvp $(TB) src/$(TOP).v $(wildcard src/sync2.v)
	vvp $(BUILD)/$(TOP).vvp

wave: sim
	@surfer $(BUILD)/$(TOP).vcd 2>/dev/null || gtkwave $(BUILD)/$(TOP).vcd 2>/dev/null || \
	  echo "No waveform viewer found. brew install surfer"

vectors:
	python3 tb/gen_vectors.py

# ---- Verilator: lint and the fast simulator ---------------------------------

# Every module in src/ linted as its own top. -Wno-fatal: print everything, stop on nothing.
# Expect noise of one kind: an 8-bit counter compared with a 32-bit integer parameter
# (WIDTHEXPAND on lines like `baud_cnt == DIV-1`). latch_trap warns on purpose.
lint:
	@for f in src/*.v; do m=$$(basename $$f .v); echo "=== $$m"; \
	  verilator --lint-only -Wall -Wno-fatal -Wno-DECLFILENAME -Wno-PINCONNECTEMPTY -Wno-EOFNEWLINE \
	    -Isrc -y src --top-module $$m $$f $$([ $$m = sync2 ] || echo src/sync2.v) 2>&1 | grep -E "^%(Warning|Error)" || echo "    clean"; \
	done

verilate: | $(BUILD)
	bash tb/verilate.sh add8 sim_add8.cpp $(BUILD)/Vadd8 --trace
	./$(BUILD)/Vadd8

# ---- the network --------------------------------------------------------------

model:
	python3 tb/fixed_point_model.py

train:
	python3 nn/train.py
	python3 nn/quantise.py

# DIV is 8 here so the simulated serial link does not take all day.
testset: | $(BUILD)
	python3 nn/testset.py
	bash tb/verilate.sh mnist_top sim_mnist.cpp $(BUILD)/Vmnist --public-flat-rw -GDIV=8
	./$(BUILD)/Vmnist $(LIMIT)

# ---- the latch trap -------------------------------------------------------

latch: | $(BUILD)
	@echo "=== latch_trap -- a case is missing, so y must remember ==="
	@yosys -p "read_verilog src/latch_trap.v; synth_gowin -top latch_trap; stat" 2>&1 \
	  | grep -E "Latch inferred|cannot be legalized|^ +[0-9]+ +(DL|DLN|DLE|DLNE|LUT[0-9]|MUX)" \
	  | awk '!seen[$$0]++' || true
	@echo "  ^ DLN is a Gowin D-latch primitive. It got built. Warning only, exit code 0."
	@echo
	@echo "=== latch_fixed -- default assignment on entry ==="
	@yosys -p "read_verilog src/latch_trap.v; synth_gowin -top latch_fixed; stat" 2>&1 \
	  | grep -E "No latch inferred|^ +[0-9]+ +(DL|DLN|DLE|DLNE|LUT[0-9]|MUX)" \
	  | awk '!seen[$$0]++' || echo "  (clean)"
	@echo "  ^ no latch. Same logic, one extra line of Verilog."


# ---- slow loop: synthesis, place and route, bitstream ---------------------

# button_demo takes a SAFE parameter; chparam is only valid for a module that has one.
CHPARAM := $(if $(filter button_demo,$(TOP)),chparam -set SAFE $(SAFE) button_demo;,)$(if $(strip $(DIV)),chparam -set DIV $(strip $(DIV)) $(TOP);,)

synth: | $(BUILD)
	yosys -p "read_verilog -Isrc $(SRC); $(CHPARAM) synth_gowin -top $(TOP) -json $(BUILD)/$(TOP).json"

pnr: synth
	nextpnr-himbaechel --json $(BUILD)/$(TOP).json \
	  --write $(BUILD)/$(TOP)_pnr.json \
	  --device "$(DEVICE)" \
	  --vopt family=$(FAMILY) \
	  --freq $(FREQ) \
	  --vopt cst=$(CST) 2>&1 | tee $(BUILD)/$(TOP)_pnr.log

bit: pnr
	$(PACK) -d $(FAMILY) -o $(BUILD)/$(TOP).fs $(BUILD)/$(TOP)_pnr.json
	@echo "bitstream: $(BUILD)/$(TOP).fs"

flash: bit
	openFPGALoader -b $(BOARD) $(BUILD)/$(TOP).fs

flash-perm: bit
	openFPGALoader -b $(BOARD) -f $(BUILD)/$(TOP).fs

# loopback, array, digits and measurements, one after the other; stops at the first failure
board:
	@bash host/run_board.sh

# draw a digit yourself in the browser; run `make board` once first
draw:
	@$(firstword $(wildcard .venv/bin/python) python3) host/draw.py

# ---- the timing experiment ------------------------------------------------

TAG := $(W)$(if $(filter-out 0,$(PIPE)),_pipe,)

timing: | $(BUILD)
	@echo "--- timing_probe with W=$(W) PIPE=$(PIPE) ---"
	@yosys -p "read_verilog src/timing_probe.v; chparam -set W $(W) -set PIPE $(PIPE) timing_probe; \
	           synth_gowin -top timing_probe -json $(BUILD)/timing_$(TAG).json" > $(BUILD)/timing_$(TAG).yosys.log 2>&1
	@nextpnr-himbaechel --json $(BUILD)/timing_$(TAG).json \
	  --write $(BUILD)/timing_$(TAG)_pnr.json \
	  --device "$(DEVICE)" --vopt family=$(FAMILY) --freq $(FREQ) --vopt cst=$(CST) \
	  > $(BUILD)/timing_$(TAG).log 2>&1 || true
	@grep -iE "Max frequency|Critical path|Info: Max" $(BUILD)/timing_$(TAG).log || \
	  tail -20 $(BUILD)/timing_$(TAG).log
	@grep -iE "^Info: +(ALU|LUT|DFF|Total)[^:]*:" $(BUILD)/timing_$(TAG).log || true

# ---- housekeeping ---------------------------------------------------------

check:
	@bash check-toolchain.sh

clean:
	rm -rf $(BUILD)
