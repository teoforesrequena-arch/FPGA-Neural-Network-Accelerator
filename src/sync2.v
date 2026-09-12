// sync2.v -- the two flip-flop synchroniser. Not optional.
//
// Any signal not derived from `clk` will eventually violate the setup/hold
// aperture and can leave a flip-flop metastable for an unbounded time.
// The first stage absorbs the violation; the second samples a full clock
// period later, by which point metastability has almost certainly decayed.
//
// In Phase 1 this goes on the UART receive line -- it is timed by the sender's
// clock, which has no relationship to the board's 27 MHz. Skipping it produces
// a design that passes simulation and fails intermittently on hardware.

module sync2 #(
    parameter INIT = 1'b0
) (
    input  wire clk,
    input  wire async_in,
    output wire sync_out
);

    (* ASYNC_REG = "TRUE" *) reg stage1 = INIT;
    (* ASYNC_REG = "TRUE" *) reg stage2 = INIT;

    always @(posedge clk) begin
        stage1 <= async_in;      // may go metastable -- never read this one
        stage2 <= stage1;        // safe to use
    end

    assign sync_out = stage2;

endmodule


// A rising-edge detector built on top of it: three registers total.
// Useful for the S2 button, and the shape the UART start-bit detector takes.
module sync_edge (
    input  wire clk,
    input  wire async_in,
    output wire level,
    output wire rise,
    output wire fall
);
    wire s;
    reg  s_d = 1'b0;

    sync2 u_sync (.clk(clk), .async_in(async_in), .sync_out(s));

    always @(posedge clk) s_d <= s;

    assign level = s;
    assign rise  =  s & ~s_d;
    assign fall  = ~s &  s_d;
endmodule
