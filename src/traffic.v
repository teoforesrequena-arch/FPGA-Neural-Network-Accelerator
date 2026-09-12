// traffic.v -- the three-block FSM from the L5 note, as real code.
//
//   1. state register   -- sequential, non-blocking <=
//   2. next-state logic -- combinational, blocking =, fully specified
//   3. output logic     -- combinational; Moore, reads `state` only
//
// The Moore property is structural: block 3 never mentions ta or tb.
// Make it Mealy by adding them there, and the change is visible at a glance.

module traffic (
    input  wire       clk,
    input  wire       reset,
    input  wire       ta,          // traffic present on road A
    input  wire       tb,          // traffic present on road B
    output reg  [1:0] la,          // 00 green, 01 yellow, 10 red
    output reg  [1:0] lb
);

    // One-hot would be the FPGA-correct default (L3), but two bits keeps the
    // waveform readable. Changing the encoding means editing these four lines
    // and nothing else -- which is the point of localparam over bare numbers.
    localparam S0 = 2'b00,
               S1 = 2'b01,
               S2 = 2'b10,
               S3 = 2'b11;

    reg [1:0] state, next;

    // 1. STATE REGISTER
    always @(posedge clk) begin
        if (reset) state <= S0;
        else       state <= next;
    end

    // 2. NEXT-STATE LOGIC
    always @(*) begin
        next = state;                        // default: covers every path, no latch
        case (state)
            S0: if (!ta) next = S1;
            S1:          next = S2;
            S2: if (!tb) next = S3;
            S3:          next = S0;
        endcase
    end

    // 3. OUTPUT LOGIC
    always @(*) begin
        case (state)
            S0: begin la = 2'b00; lb = 2'b10; end   // A green   / B red
            S1: begin la = 2'b01; lb = 2'b10; end   // A yellow  / B red
            S2: begin la = 2'b10; lb = 2'b00; end   // A red     / B green
            S3: begin la = 2'b10; lb = 2'b01; end   // A red     / B yellow
        endcase
    end

endmodule
