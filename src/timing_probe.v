// timing_probe.v -- make the setup constraint produce a number you can watch move.
//
//     T_c >= t_pcq + t_pd + t_setup      ->      f_max = 1 / (t_pcq + t_pd + t_setup)
//
// The only term you control by design is t_pd, the longest combinational path
// between two registers. Here that path is a W-bit ripple-carry adder, whose
// delay grows linearly with W -- the worry first written down after L2.
//
//   make timing W=8      -> read Max frequency
//   make timing W=32     -> read it again
//   make timing W=64     -> and again
//
// Three numbers, one line each in the log. That is the L2 critical-path idea
// and the L5 setup constraint turning into measured engineering.
//
// Then: put a pipeline register in the middle of the adder and watch f_max
// recover while latency goes from one cycle to two. That trade is the whole
// argument for a systolic array.
//
// Footnote worth knowing: the LEDs tap the TOP six bits of the accumulator,
// not the bottom six. Carries only propagate upward, so if you watch the low
// bits the upper half of the adder is unobservable and Yosys deletes it --
// ALU cell count stays at 6 no matter what W you ask for, and the experiment
// silently measures nothing. Unobservable logic is not built.

module timing_probe #(
    parameter integer W    = 8,  // must be >= 6, the LEDs tap the top six bits
    parameter integer PIPE = 0   // 0 = one-cycle adder; 1 = two-stage split (needs W >= 12)
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       btn,        // unused here
    output wire [5:0] led
);

    reg [W-1:0] lfsr = {{(W-1){1'b0}}, 1'b1};

    always @(posedge clk) begin
        if (!rst_n) lfsr <= {{(W-1){1'b0}}, 1'b1};
        else        lfsr <= {lfsr[W-2:0], lfsr[W-1] ^ lfsr[W-2]};
    end

    generate
    if (PIPE == 0) begin : g_flat

        // One cycle. The whole W-bit carry chain sits between two registers.
        reg [W-1:0] acc = {W{1'b0}};

        always @(posedge clk) begin
            if (!rst_n) acc <= {W{1'b0}};
            else        acc <= lfsr + acc;   // <-- the combinational path under test
        end

        assign led = ~acc[W-1 -: 6];

    end else begin : g_pipe

        // Two cycles. acc <= lfsr + acc is a RECURRENCE -- acc feeds its own
        // adder -- so a pipeline register cannot simply be dropped into it.
        // Instead split the accumulator into two half-width accumulators and
        // register the carry that crosses between them. Each half is now a
        // W/2-bit carry chain, so t_pd roughly halves.
        //
        // Cost: the halves are skewed in time. acc_hi lags acc_lo by one cycle,
        // so the true accumulator value at N-1 is {acc_hi(N), acc_lo(N-1)}.
        // The LEDs tap the top bits, so led(N) == flat led(N-1). That is the
        // latency going 1 -> 2, visible at the pins.
        localparam integer LO = W/2;
        localparam integer HI = W - LO;

        reg [LO-1:0] acc_lo    = {LO{1'b0}};
        reg          carry_q   = 1'b0;
        reg [HI-1:0] lfsr_hi_q = {HI{1'b0}};
        reg [HI-1:0] acc_hi    = {HI{1'b0}};

        always @(posedge clk) begin
            if (!rst_n) begin
                acc_lo    <= {LO{1'b0}};
                carry_q   <= 1'b0;
                lfsr_hi_q <= {HI{1'b0}};
                acc_hi    <= {HI{1'b0}};
            end else begin
                // stage 1: low half, keeping the carry it generates
                {carry_q, acc_lo} <= acc_lo + lfsr[LO-1:0];
                lfsr_hi_q         <= lfsr[W-1:LO];   // align the operand with the carry
                // stage 2: high half, plus the carry stage 1 made last cycle
                acc_hi            <= acc_hi + lfsr_hi_q + carry_q;
            end
        end

        assign led = ~acc_hi[HI-1 -: 6];

    end
    endgenerate

endmodule
