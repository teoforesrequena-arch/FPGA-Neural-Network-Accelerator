// uart_array.v -- Phase 2's board test: one 4x4 matrix multiply over USB serial.
// SPEC: "Phase 2 array lab" Block E.
//
// Laptop sends 20 bytes:  16 weights, row by row (w00 w01 w02 w03 w10 ...), then x0 x1 x2 x3.
// Board answers 12 bytes: y0 y1 y2 y3, three bytes each, low byte first, signed.
//
// make flash TOP=uart_array      then   python3 host/array_test.py

module uart_array #(
    parameter integer DIV = 234
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       btn,                 // unused, but the .cst names it
    input  wire       rx,
    output wire       tx,
    output wire [5:0] led                  // active low
);
    localparam integer N = 4, W = 8, ACC = 20;
    localparam integer LAT = 2*N - 1;      // clocks from x going in to y coming out

    wire [7:0] rx_data;
    wire       rx_valid;
    uart_rx #(.DIV(DIV)) u_rx (.clk(clk), .rst_n(rst_n), .rx(rx),
                               .data(rx_data), .valid(rx_valid), .frame_err());

    // the 20 received bytes, as one long shift register: byte 0 ends up at the bottom
    reg [159:0] buff;
    wire [N*W-1:0] x_vec = buff[159:128];

    localparam [2:0] S_RECV = 3'b001, S_RUN = 3'b010, S_SEND = 3'b100;   // one-hot
    reg [2:0] state;
    reg [4:0] cnt;                         // bytes in, then clocks, then bytes out
    reg [95:0] result;

    // weights: column 0 on clock 0 ... column 3 on clock 3. x: clock 1, one clock behind
    // column 0, so it chases the weights through the array. answer: clock 1 + LAT.
    wire       w_start = state[1] && (cnt == 5'd0);
    wire       feed    = state[1] && (cnt == 5'd1);
    wire [1:0] col     = cnt[1:0];
    reg  [N*W-1:0] w_col;
    integer r;
    always @(*) begin
        w_col = {(N*W){1'b0}};
        for (r = 0; r < N; r = r + 1) w_col[r*W +: W] = buff[(r*N + {30'd0, col})*W +: W];
    end

    wire [N*ACC-1:0] y;
    array #(.N(N), .W(W), .ACC(ACC)) u_array (
        .clk(clk), .rst_n(rst_n), .w_start(w_start), .w_in(w_col),
        .x_in(feed ? x_vec : {(N*W){1'b0}}), .y_out(y)
    );

    wire tx_busy;
    wire send = state[2] && !tx_busy;
    uart_tx #(.DIV(DIV)) u_tx (.clk(clk), .rst_n(rst_n), .data(result[7:0]), .send(send),
                               .busy(tx_busy), .tx(tx));

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_RECV; cnt <= 5'd0; buff <= 160'd0; result <= 96'd0;
        end else case (1'b1)
            state[0]: if (rx_valid) begin
                buff <= {rx_data, buff[159:8]};
                cnt  <= cnt + 5'd1;
                if (cnt == 5'd19) begin cnt <= 5'd0; state <= S_RUN; end
            end
            state[1]: begin
                cnt <= cnt + 5'd1;
                if (cnt == 1 + LAT) begin
                    result <= {{4{y[79]}}, y[79:60], {4{y[59]}}, y[59:40],
                               {4{y[39]}}, y[39:20], {4{y[19]}}, y[19:0]};
                    cnt <= 5'd0; state <= S_SEND;
                end
            end
            state[2]: if (send) begin
                result <= {8'd0, result[95:8]};
                cnt    <= cnt + 5'd1;
                if (cnt == 5'd11) begin cnt <= 5'd0; state <= S_RECV; end
            end
            default: state <= S_RECV;
        endcase
    end

    assign led = ~{1'b0, btn & 1'b0, 1'b0, state};   // which state we are in
endmodule
