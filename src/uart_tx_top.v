module uart_tx_top (
    input  wire       clk,       // 27 MHz, pin 52
    input  wire       rst_n,     // S1
    input  wire       btn,       // S2 — unused, but the .cst names it
    output wire [5:0] led,       // active low
    output wire       tx         // pin 17 → USB → laptop
);
    localparam integer TICK = 13500000;       // clock cycles in half a second

    // 1. a counter that goes 0 … TICK-1 and wraps — blink.v lines 15–29 is the pattern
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

    // 2. send: high for exactly one cycle, each time the counter wraps
    wire send = (count == TICK - 1);

    // 3. your module, wired in
    wire busy;
    uart_tx u_tx (
        .clk(clk), .rst_n(rst_n),
        .data(8'h41),            // 'A', every time
        .send(send), .busy(busy), .tx(tx)
    );

    // 4. an LED so you can see it's alive
    assign led = ~pattern;

endmodule