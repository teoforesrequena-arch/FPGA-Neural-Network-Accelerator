// ram_sdp.v -- block RAM: one write port, one read port, same clock.
// The read is registered: put the address in, the word comes out one clock later.
// There is no reset on purpose. Block RAM has none, and asking for one makes
// Yosys build the memory out of flip-flops instead.
//
// It is cut into banks of 512 words by hand. One block RAM holds 512 x 32, so
// BANKS is exactly the number used. Left to itself Yosys picks 1024 x 16 blocks
// in pairs, which rounds 25 banks up to 26 -- and the chip has 26 in total.

module ram_sdp #(
    parameter integer BANKS = 1,           // size is 512 * BANKS words of 32 bits
    parameter integer AW    = 9
)(
    input  wire          clk,
    input  wire          we,
    input  wire [AW-1:0] waddr,
    input  wire [31:0]   wdata,
    input  wire [AW-1:0] raddr,
    output wire [31:0]   rdata
);
    wire [32*BANKS-1:0] out;               // every bank reads; the right one is picked afterwards
    genvar b;
    generate
        for (b = 0; b < BANKS; b = b + 1) begin : g_bank
            (* ram_style = "block" *) reg [31:0] mem [0:511];
            reg [31:0] q;
            wire hit = (AW == 9) || ((waddr >> 9) == b);
            always @(posedge clk) if (we && hit) mem[waddr[8:0]] <= wdata;
            always @(posedge clk) q <= mem[raddr[8:0]];
            assign out[32*b +: 32] = q;
        end

        if (BANKS == 1) begin : g_one
            assign rdata = out;
        end else begin : g_many
            reg [AW-10:0] bank;            // the data is one clock late, so the choice must be too
            always @(posedge clk) bank <= raddr[AW-1:9];
            assign rdata = out[32*bank +: 32];
        end
    endgenerate
endmodule
