// delay_line.v -- what goes in comes out DEPTH clocks later. DEPTH = 0 is a wire.
// SPEC: "Systolic array line by line". Builds both staircases of the array.

module delay_line #(
    parameter integer WIDTH = 8,
    parameter integer DEPTH = 0
)(
    input  wire             clk,
    input  wire             rst_n,
    input  wire [WIDTH-1:0] d,
    output wire [WIDTH-1:0] q
);
    generate
        if (DEPTH == 0) begin : g_pass             // decided at build time: no hardware at all
            assign q = d;
            wire _unused = &{1'b0, clk, rst_n};
        end else begin : g_regs
            reg [WIDTH*DEPTH-1:0] r;               // DEPTH registers in one long vector
            wire [WIDTH*(DEPTH+1)-1:0] chain = {r, d};
            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) r <= {(WIDTH*DEPTH){1'b0}};
                else        r <= chain[WIDTH*DEPTH-1:0];   // everyone takes its neighbour's old value
            end
            assign q = chain[WIDTH*DEPTH +: WIDTH];        // the oldest value
        end
    endgenerate
endmodule
