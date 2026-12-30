// mnist_core.v -- the accelerator: 784 -> 64 -> 10 on one 4x4 array.
// SPEC: "Phase 3 inference lab" Block D; "Tiling controller line by line".
//
//   for each layer
//     for each group of 4 output neurons          16 groups, then 3
//       accumulators <= biases
//       for each tile of 4 inputs                 196 tiles, then 16
//         send a 4x4 weight tile into the array   4 clocks, one column each
//         feed 4 inputs one clock behind it
//         accumulators += array output            7 clocks later, while newer tiles go in
//       layer 1: shift, saturate, ReLU, store     layer 2: store scores, track the largest
//
// Data RAM, 512 words of 32 bits:
//     0..195  pixels, 4 per word (byte k = pixel 4*word+k), already halved to 0..127
//   196..211  hidden activations, 4 per word
//   256..319  layer 1 biases       320..331  layer 2 biases
//   384..393  the 10 scores of the last inference
// Weight RAM: 12,736 words, 4 weights per word, in exactly the order they are read.
//
// Between inferences the host owns both RAMs' write ports and the data RAM's read port.

module mnist_core (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        host_wwe,           // write a weight word
    input  wire [13:0] host_waddr,
    input  wire        host_dwe,           // write a data word
    input  wire [8:0]  host_daddr,         // data write address, and read address while idle
    input  wire [31:0] host_wdata,
    output wire [31:0] host_rdata,

    input  wire        start,              // one-clock pulse
    output wire        busy,
    output reg         done,               // one-clock pulse
    output reg  [3:0]  digit               // the answer
);
    `include "net_params.vh"               // SHIFT

    localparam integer N = 4, W = 8, ACC = 2*W + 4, BANK = 26;

    localparam [8:0] X_ACT = 9'd196, B_L1 = 9'd256, B_L2 = 9'd320, SCORES = 9'd384;

    // Clocks inside one tile. The RAMs answer one clock after they get an address, so the
    // weights asked for on clocks 0..3 arrive on clocks 1..4 (clock 4 is the next tile's 0).
    localparam [3:0] C_LOAD = 4'd1,        // column 0 arrives: start the load pulse
                     C_FEED = 4'd2,        // inputs follow one clock behind the weights
                     C_LAST = 4'd3;

    // ---- state ---------------------------------------------------------------
    localparam [5:0] S_IDLE  = 6'b000001,
                     S_BIAS  = 6'b000010,  // load 4 biases into the accumulators
                     S_TILE  = 6'b000100,  // one weight tile, one set of inputs
                     S_DRAIN = 6'b001000,  // wait for the last tile's sums
                     S_ACT   = 6'b010000,  // layer 1: write 4 activations
                     S_SCORE = 6'b100000;  // layer 2: write 4 scores, one per clock
    reg [5:0]  state, next;
    reg        layer;                      // 0 = 784->64, 1 = 64->10
    reg [3:0]  group;                      // which 4 output neurons
    reg [7:0]  tile;                       // which 4 inputs
    reg [3:0]  cnt;                        // clocks inside the current step
    reg [13:0] waddr_rd;                   // weights are read strictly in order

    wire last_tile  = (tile  == (layer ? 8'd15 : 8'd195));
    wire last_group = (group == (layer ? 4'd2  : 4'd15));

    // y comes out 2N-1 = 7 clocks after x goes in; this marks the clock it does
    // (tiles overlap, so the last one of a group is marked separately)
    reg  [2*N-2:0] feed_sr, last_sr;
    wire feed   = (state == S_TILE) && (cnt == C_FEED);
    wire y_now  = feed_sr[2*N-2];
    wire y_last = last_sr[2*N-2];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= S_IDLE;
        else        state <= next;
    end

    always @(*) begin
        next = state;
        case (state)
            S_IDLE : if (start)                     next = S_BIAS;
            S_BIAS : if (cnt == 4'd4)               next = S_TILE;
            S_TILE : if (cnt == C_LAST && last_tile) next = S_DRAIN;
            S_DRAIN: if (y_last)                    next = layer ? S_SCORE : S_ACT;
            S_ACT  :                                next = S_BIAS;
            S_SCORE: if (cnt == 4'd3)               next = last_group ? S_IDLE : S_BIAS;
            default:                                next = S_IDLE;
        endcase
    end

    assign busy = (state != S_IDLE);

    // ---- memories --------------------------------------------------------------
    wire [31:0] w_word, d_word;
    reg  [8:0]  d_raddr, d_waddr;
    reg  [31:0] d_wdata;
    reg         d_we;

    ram_sdp #(.BANKS(25), .AW(14)) u_wram (
        .clk(clk), .we(host_wwe), .waddr(host_waddr), .wdata(host_wdata),
        .raddr(waddr_rd), .rdata(w_word)
    );
    ram_sdp #(.BANKS(1), .AW(9)) u_dram (
        .clk(clk), .we(d_we), .waddr(d_waddr), .wdata(d_wdata),
        .raddr(d_raddr), .rdata(d_word)
    );
    assign host_rdata = d_word;

    always @(*) begin                      // data RAM read address
        d_raddr = host_daddr;
        case (state)
            S_BIAS : d_raddr = (layer ? B_L2 : B_L1) + {3'd0, group, cnt[1:0]};
            S_TILE : d_raddr = (layer ? X_ACT : 9'd0) + {1'b0, tile};
            default: ;
        endcase
    end

    // ---- the array ---------------------------------------------------------------
    wire w_start = (state == S_TILE) && (cnt == C_LOAD);
    wire [N*ACC-1:0] y;
    array #(.N(N), .W(W), .ACC(ACC)) u_array (
        .clk(clk), .rst_n(rst_n), .w_start(w_start), .w_in(w_word),
        .x_in(feed ? d_word : 32'd0), .y_out(y)
    );

    // ---- accumulators and what follows them -----------------------------------------
    // The weights fill 25 of the 26 block RAMs, so these 4 x 26 bits are flip-flops, not block RAM.
    reg  signed [BANK-1:0] acc [0:N-1];
    wire [N*W-1:0] act;                    // the 4 sums as 8-bit activations
    genvar g;
    generate
        for (g = 0; g < N; g = g + 1) begin : g_lane
            wire signed [BANK-1:0] sum     = acc[g];
            wire signed [BANK-1:0] shifted = sum >>> SHIFT;      // rounds down, like >> in numpy
            assign act[g*W +: W] = sum[BANK-1]              ? 8'd0      // negative: ReLU gives 0
                                 : (|shifted[BANK-1:W-1])   ? 8'd127    // too big for 8 bits: saturate
                                 : shifted[W-1:0];

            always @(posedge clk or negedge rst_n) begin
                if (!rst_n) acc[g] <= {BANK{1'b0}};
                else if (state == S_BIAS && cnt == g + 1) acc[g] <= d_word[BANK-1:0];
                else if (y_now) acc[g] <= acc[g] + {{(BANK-ACC){y[g*ACC+ACC-1]}}, y[g*ACC +: ACC]};
            end
        end
    endgenerate

    wire signed [BANK-1:0] score = acc[cnt[1:0]];
    wire [3:0] score_idx = {group[1:0], cnt[1:0]};      // 0..11; 10 and 11 are padding
    reg signed [BANK-1:0] best;

    always @(*) begin                      // data RAM write port
        d_we    = host_dwe && !busy;
        d_waddr = host_daddr;
        d_wdata = host_wdata;
        if (state == S_ACT) begin
            d_we = 1'b1; d_waddr = X_ACT + {5'd0, group}; d_wdata = act;
        end else if (state == S_SCORE) begin
            d_we = 1'b1; d_waddr = SCORES + {5'd0, score_idx};
            d_wdata = {{(32-BANK){score[BANK-1]}}, score};
        end
    end

    // ---- counters ------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            layer <= 1'b0; group <= 4'd0; tile <= 8'd0; cnt <= 4'd0; waddr_rd <= 14'd0;
            feed_sr <= {(2*N-1){1'b0}}; last_sr <= {(2*N-1){1'b0}}; done <= 1'b0; digit <= 4'd0; best <= {BANK{1'b0}};
        end else begin
            done    <= 1'b0;
            feed_sr <= {feed_sr[2*N-3:0], feed};
            last_sr <= {last_sr[2*N-3:0], feed && last_tile};
            cnt     <= (next != state) ? 4'd0 : cnt + 4'd1;

            case (state)
                S_IDLE: begin layer <= 1'b0; group <= 4'd0; tile <= 8'd0; waddr_rd <= 14'd0; end
                S_TILE: begin
                    waddr_rd <= waddr_rd + 14'd1;
                    if (cnt == C_LAST) begin
                        cnt  <= 4'd0;
                        tile <= last_tile ? 8'd0 : tile + 8'd1;
                    end
                end
                S_ACT: begin
                    group <= last_group ? 4'd0 : group + 4'd1;
                    layer <= last_group;
                end
                S_SCORE: begin
                    if (score_idx == 4'd0 || (score_idx < 4'd10 && score > best)) begin
                        best  <= score;    // strictly greater: a tie keeps the lower digit, like numpy
                        digit <= score_idx;
                    end
                    if (cnt == 4'd3) begin
                        group <= group + 4'd1;
                        done  <= last_group;
                    end
                end
                default: ;
            endcase
        end
    end
endmodule
