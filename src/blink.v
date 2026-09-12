// blink.v -- first light on the Tang Nano 9K.
// A one-hot pattern walks across the six LEDs.
//
// TICK is a parameter, not a localparam, so the testbench can shrink it
// and simulate the whole thing in microseconds instead of seconds.

module blink #(
    parameter integer TICK = 13_500_000   // 27 MHz / 2 -> 2 steps per second
) (
    input  wire       clk,                   // 27 MHz, pin 52
    input  wire       rst_n,                 // S1, active low, pin 4
    output wire [5:0] led                    // pins 10,11,13,14,15,16 -- ACTIVE LOW
);

    reg [23:0] count;
    reg [5:0]  pattern;

    // Sequential block: non-blocking <=, one flip-flop per bit assigned here.
    always @(posedge clk) begin
        if (!rst_n) begin
            count   <= 24'd0;
            pattern <= 6'b000001;
        end else if (count == TICK - 1) begin
            count   <= 24'd0;
            pattern <= {pattern[4:0], pattern[5]};   // rotate left
        end else begin
            count   <= count + 24'd1;
        end
    end

    // The one place the active-low inversion lives.
    assign led = ~pattern;

endmodule
