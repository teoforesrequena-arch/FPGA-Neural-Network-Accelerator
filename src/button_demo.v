// button_demo.v -- the synchroniser, on real hardware.
//
// The S2 button is a genuine asynchronous input: a human finger has no
// relationship to the 27 MHz crystal. Press it and a press count walks up
// the LEDs in binary.
//
// The experiment: build it once as written, then set SAFE = 0 to bypass the
// synchroniser and detect edges directly on the raw pin. Both versions behave
// identically in simulation. On the board the unsafe one miscounts -- sometimes
// by one, sometimes not at all, never reproducibly. That difference between
// "passes simulation" and "works" is the entire argument of the L5 metastability
// section, and it costs one press to see.
//
// (Mechanical bounce also contributes here -- which is the honest caveat: this
// demo shows "asynchronous input handled badly is unreliable", with bounce and
// metastability both in the mix. Debouncing is the next thing to add.)

module button_demo #(
    parameter SAFE = 1
) (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       btn,        // S2, active low, pin 3
    output wire [5:0] led
);

    wire pressed;
    reg [5:0] count = 6'd0;

    generate
        if (SAFE) begin : g_safe
            wire rise, fall, level;
            sync_edge u_edge (.clk(clk), .async_in(~btn), .level(level),
                              .rise(rise), .fall(fall));
            assign pressed = rise;
        end else begin : g_unsafe
            reg raw_d = 1'b0;
            always @(posedge clk) raw_d <= ~btn;      // one register, no synchroniser
            assign pressed = (~btn) & ~raw_d;         // edge detect straight off the pin
        end
    endgenerate

    always @(posedge clk) begin
        if (!rst_n)      count <= 6'd0;
        else if (pressed) count <= count + 6'd1;
    end

    assign led = ~count;

endmodule
