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
#   make timing W=32            report max frequency for a W-bit adder path
#   make check                  is the toolchain actually installed
#   make clean
#
# Live in the fast loop. `sim` is seconds; `bit` is minutes.

TOP    ?= blink
W      ?= 8
PIPE   ?= 0          # timing_probe only: 0 = one-cycle adder, 1 = two-stage split
SAFE   ?= 1          # button_demo only: 1 = two-flop synchroniser, 0 = raw pin (the broken one)

DEVICE := GW1NR-LV9QN88PC6/I5
FAMILY := GW1N-9C
# Any TOP starting uart_ gets the constraint file with the serial pin enabled.
# The others keep the four-port file -- nextpnr objects to a .cst naming a port the design lacks.
CST    := $(if $(filter uart_%,$(TOP)),tangnano9k_uart.cst,tangnano9k.cst)
BOARD  := tangnano9k
FREQ   := 27          # the onboard crystal. Without this nextpnr checks against its 12 MHz default and every report lies.
BUILD  := build

# Every design that touches the board pulls in sync2.v -- harmless when unused.
# uart_*.v is pulled in too, so a top module can instantiate uart_tx. sort removes duplicates.
SRC := $(sort src/$(TOP).v src/sync2.v $(wildcard src/uart_*.v))
TB  := tb/tb_$(TOP).v

.PHONY: sim wave synth pnr bit flash flash-perm timing latch check clean vectors

$(BUILD):
	@mkdir -p $(BUILD)

# ---- fast loop: simulation ------------------------------------------------

sim: | $(BUILD)
	iverilog -g2012 -y src -o $(BUILD)/$(TOP).vvp $(TB) src/$(TOP).v $(wildcard src/sync2.v)
	vvp $(BUILD)/$(TOP).vvp

wave: sim
	@surfer $(BUILD)/$(TOP).vcd 2>/dev/null || gtkwave $(BUILD)/$(TOP).vcd 2>/dev/null || \
	  echo "No waveform viewer found. brew install surfer"

vectors:
	python3 tb/gen_vectors.py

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
CHPARAM := $(if $(filter button_demo,$(TOP)),chparam -set SAFE $(SAFE) button_demo;,)

synth: | $(BUILD)
	yosys -p "read_verilog $(SRC); $(CHPARAM) synth_gowin -top $(TOP) -json $(BUILD)/$(TOP).json"

pnr: synth
	nextpnr-himbaechel --json $(BUILD)/$(TOP).json \
	  --write $(BUILD)/$(TOP)_pnr.json \
	  --device "$(DEVICE)" \
	  --vopt family=$(FAMILY) \
	  --freq $(FREQ) \
	  --vopt cst=$(CST) 2>&1 | tee $(BUILD)/$(TOP)_pnr.log

bit: pnr
	gowin_pack -d $(FAMILY) -o $(BUILD)/$(TOP).fs $(BUILD)/$(TOP)_pnr.json
	@echo "bitstream: $(BUILD)/$(TOP).fs"

flash: bit
	openFPGALoader -b $(BOARD) $(BUILD)/$(TOP).fs

flash-perm: bit
	openFPGALoader -b $(BOARD) -f $(BUILD)/$(TOP).fs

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
