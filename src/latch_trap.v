// latch_trap.v -- the L4/L5 latch-inference trap, made visible.
//
// Two modules that look almost identical. One of them asks for memory you
// never intended. Synthesise both:
//
//   make latch
//
// What actually happens, verified on Yosys 0.68 / Gowin GW1NR-9C, 2026-08-20:
//
//   Warning: Latch inferred for signal `\latch_trap.\y' ...
//   Found and reported 0 problems.
//   11 cells:  1 DLN  5 IBUF  1 LUT2  2 LUT3  1 MUX2_LUT5  1 OBUF
//
// DLN is a Gowin D-latch primitive. **The latch gets built.** One warning in a
// wall of log output, exit code 0, and a design that now contains level-sensitive
// memory you never asked for. Nothing stops you shipping it.
//
// (Yosys 0.33 refused outright -- "D latches are not supported". Newer versions
// build it instead. Don't rely on the tool to catch this; the version decides.)
//
// The defence is the same either way, and it is one line: assign on entry,
// cover every path. See block 2 of traffic.v.

// ---- BROKEN: not every path assigns y ---------------------------------
module latch_trap (
    input  wire [1:0] sel,
    input  wire       a, b, c,
    output reg        y
);
    always @(*) begin
        case (sel)
            2'b00: y = a;
            2'b01: y = b;
            2'b10: y = c;
            // 2'b11 missing -> y must "remember" its old value -> a latch
        endcase
    end
endmodule

// ---- FIXED: default assignment first, every path covered ---------------
module latch_fixed (
    input  wire [1:0] sel,
    input  wire       a, b, c,
    output reg        y
);
    always @(*) begin
        y = 1'b0;                    // the defence: assign on entry
        case (sel)
            2'b00: y = a;
            2'b01: y = b;
            2'b10: y = c;
            default: y = 1'b0;
        endcase
    end
endmodule
