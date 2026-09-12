// add8.v -- a deliberately boring module, so the interesting part is the test.
// 8-bit unsigned add with carry out. Purely combinational.

module add8 (
    input  wire [7:0] a,
    input  wire [7:0] b,
    output wire [8:0] sum
);
    assign sum = a + b;
endmodule
