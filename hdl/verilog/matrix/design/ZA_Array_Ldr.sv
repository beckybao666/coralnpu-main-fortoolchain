`timescale 1ns/1ps

module ZA_Array_Ldr (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire                 i_za_load_store_flush,
    input  wire                 i_za_load_store_valid,
    input  wire                 i_za_load_store_wr_en,
    input  wire                 i_za_load_store_rd_en,

    input  wire                 i_v_h,
    input  wire [2:0]           i_tile_type,
    input  wire [3:0]           i_da,
    input  wire [5:0]           i_base_addr,
    input  wire [5:0]           i_bias_addr,
    input  wire [63:0]          i_p,
    input  wire [1:0]           i_vector_num,
    input  wire [2047:0]        i_LDR_VECTOR,

    output wire                 o_za_load_store_busy,
    output reg                  o_za_load_store_done,
    output reg                  o_za_store_data_valid,
    output reg  [2047:0]        o_LDR_VECTOR,

    output reg  [3:0]           o_sub_za_en [0:15][0:15],
    output reg  [31:0]          o_sub_za_slice_data [0:15][0:15][0:3],
    output reg  [3:0]           o_sub_za_slice_p [0:15][0:15][0:3],
    input  wire [31:0]          i_sub_za_slice_read_data [0:15][0:15][0:3]
);

    typedef enum logic [1:0] {
        LOAD_STORE_IDLE,
        LOAD_STORE_FRONT,
        LOAD_STORE_ROUTE
    } load_store_state_t;

    load_store_state_t load_store_state_q;

    reg                 cmd_v_h_q;
    reg [2:0]           cmd_tile_type_q;
    reg                 cmd_wr_en_q;
    reg                 cmd_rd_en_q;
    reg [3:0]           cmd_da_q;
    reg [5:0]           cmd_base_addr_q;
    reg [5:0]           cmd_bias_addr_q;
    reg [63:0]          cmd_p_q;
    reg [1:0]           cmd_vector_num_q;

    reg [3:0]           compact_valid_q;
    reg [5:0]           compact_addr_q [0:3];
    reg [3:0]           decoded_slice_p_q [0:15];

    reg [1:0]           slot_idx_q;
    reg [1:0]           last_slot_idx_q;

    reg [2047:0]        work_vector_q;
    reg [511:0]         store_slot_data_comb;
    reg [2047:0]        store_result_next_comb;

    wire command_accept = i_za_load_store_valid && !o_za_load_store_busy;
    wire command_direction_valid = i_za_load_store_wr_en ^ i_za_load_store_rd_en;
    wire command_empty_or_illegal = (i_vector_num == 2'b00) ||
                                    (i_tile_type > 3'b100);

    assign o_za_load_store_busy = (load_store_state_q != LOAD_STORE_IDLE);

    // -------------------------------------------------------------------------
    // Shared FRONT: fixed-width address generation, sort, dedup and compaction.
    // -------------------------------------------------------------------------
    wire [3:0] front_vector_valid = {
        (&cmd_vector_num_q),
        (&cmd_vector_num_q),
        cmd_vector_num_q[1],
        (|cmd_vector_num_q)
    };

    wire [5:0] front_bias_x2 = {cmd_bias_addr_q[4:0], 1'b0};
    wire [5:0] front_raw_addr [0:3];
    assign front_raw_addr[0] = cmd_base_addr_q;
    assign front_raw_addr[1] = cmd_base_addr_q + cmd_bias_addr_q;
    assign front_raw_addr[2] = cmd_base_addr_q + front_bias_x2;
    assign front_raw_addr[3] = front_raw_addr[1] + front_bias_x2;

    reg [5:0] front_addr_mask;
    always @(*) begin
        case (cmd_tile_type_q)
            3'b000: front_addr_mask = 6'b11_1111;
            3'b001: front_addr_mask = 6'b01_1111;
            3'b010: front_addr_mask = 6'b00_1111;
            3'b011: front_addr_mask = 6'b00_0111;
            3'b100: front_addr_mask = 6'b00_0011;
            default: front_addr_mask = 6'b00_0000;
        endcase
    end

    wire [5:0] front_vector_addr [0:3];
    assign front_vector_addr[0] = front_raw_addr[0] & front_addr_mask;
    assign front_vector_addr[1] = front_raw_addr[1] & front_addr_mask;
    assign front_vector_addr[2] = front_raw_addr[2] & front_addr_mask;
    assign front_vector_addr[3] = front_raw_addr[3] & front_addr_mask;

    wire [6:0] sort_in [0:3];
    wire [6:0] sort_s1 [0:3];
    wire [6:0] sort_s2 [0:3];
    wire [6:0] sorted_key [0:3];
    wire [3:0] unique_slot;

    assign sort_in[0] = front_vector_valid[0] ? {1'b0, front_vector_addr[0]} : 7'h7f;
    assign sort_in[1] = front_vector_valid[1] ? {1'b0, front_vector_addr[1]} : 7'h7f;
    assign sort_in[2] = front_vector_valid[2] ? {1'b0, front_vector_addr[2]} : 7'h7f;
    assign sort_in[3] = front_vector_valid[3] ? {1'b0, front_vector_addr[3]} : 7'h7f;

    assign sort_s1[0] = (sort_in[0] <= sort_in[1]) ? sort_in[0] : sort_in[1];
    assign sort_s1[1] = (sort_in[0] <= sort_in[1]) ? sort_in[1] : sort_in[0];
    assign sort_s1[2] = (sort_in[2] <= sort_in[3]) ? sort_in[2] : sort_in[3];
    assign sort_s1[3] = (sort_in[2] <= sort_in[3]) ? sort_in[3] : sort_in[2];

    assign sort_s2[0] = (sort_s1[0] <= sort_s1[2]) ? sort_s1[0] : sort_s1[2];
    assign sort_s2[2] = (sort_s1[0] <= sort_s1[2]) ? sort_s1[2] : sort_s1[0];
    assign sort_s2[1] = (sort_s1[1] <= sort_s1[3]) ? sort_s1[1] : sort_s1[3];
    assign sort_s2[3] = (sort_s1[1] <= sort_s1[3]) ? sort_s1[3] : sort_s1[1];

    assign sorted_key[0] = sort_s2[0];
    assign sorted_key[1] = (sort_s2[1] <= sort_s2[2]) ? sort_s2[1] : sort_s2[2];
    assign sorted_key[2] = (sort_s2[1] <= sort_s2[2]) ? sort_s2[2] : sort_s2[1];
    assign sorted_key[3] = sort_s2[3];

    assign unique_slot[0] = !sorted_key[0][6];
    assign unique_slot[1] = !sorted_key[1][6] &&
                            (sorted_key[1][5:0] != sorted_key[0][5:0]);
    assign unique_slot[2] = !sorted_key[2][6] &&
                            (sorted_key[2][5:0] != sorted_key[1][5:0]);
    assign unique_slot[3] = !sorted_key[3][6] &&
                            (sorted_key[3][5:0] != sorted_key[2][5:0]);

    wire [3:0] front_compact_valid;
    wire [5:0] front_compact_addr [0:3];

    assign front_compact_valid[0] = unique_slot[0];
    assign front_compact_addr[0] = sorted_key[0][5:0];

    assign front_compact_valid[1] = unique_slot[1] | unique_slot[2] | unique_slot[3];
    assign front_compact_addr[1] = unique_slot[1] ? sorted_key[1][5:0] :
                                   unique_slot[2] ? sorted_key[2][5:0] :
                                                    sorted_key[3][5:0];

    assign front_compact_valid[2] = (unique_slot[1] & unique_slot[2]) |
                                    (unique_slot[1] & unique_slot[3]) |
                                    (unique_slot[2] & unique_slot[3]);
    assign front_compact_addr[2] = (unique_slot[1] & unique_slot[2]) ?
                                   sorted_key[2][5:0] : sorted_key[3][5:0];

    assign front_compact_valid[3] = unique_slot[1] & unique_slot[2] & unique_slot[3];
    assign front_compact_addr[3] = sorted_key[3][5:0];

    // Compaction guarantees contiguous valid slots from index zero.
    wire [1:0] front_last_slot_idx =
        front_compact_valid[3] ? 2'd3 :
        front_compact_valid[2] ? 2'd2 :
        front_compact_valid[1] ? 2'd1 : 2'd0;

    reg       current_slot_valid;
    reg [5:0] current_slot_addr;
    always @(*) begin
        current_slot_valid = 1'b0;
        current_slot_addr = 6'd0;
        case (slot_idx_q)
            2'd0: begin
                current_slot_valid = compact_valid_q[0];
                current_slot_addr = compact_addr_q[0];
            end
            2'd1: begin
                current_slot_valid = compact_valid_q[1];
                current_slot_addr = compact_addr_q[1];
            end
            2'd2: begin
                current_slot_valid = compact_valid_q[2];
                current_slot_addr = compact_addr_q[2];
            end
            default: begin
                current_slot_valid = compact_valid_q[3];
                current_slot_addr = compact_addr_q[3];
            end
        endcase
    end

    // -------------------------------------------------------------------------
    // One physical 512-bit ROUTE lane. Outputs are zero outside LOAD ROUTE.
    //
    // Keep the B/H/S/D/Q coordinate relation visible here instead of routing
    // through arbitrary {row,column,slice} indices.  The selected compact address
    // and coordinate mapping now feed ROUTE directly, so one 512-bit slot takes
    // one cycle while each mode still exposes only its genuinely variable bits.
    // -------------------------------------------------------------------------
    always @(*) begin : route_lane
        integer clear_r;
        integer clear_c;
        integer clear_k;
        integer chunk;

        store_slot_data_comb = 512'd0;
        for (clear_r = 0; clear_r < 16; clear_r = clear_r + 1) begin
            for (clear_c = 0; clear_c < 16; clear_c = clear_c + 1) begin
                o_sub_za_en[clear_r][clear_c] = 4'b0000;
                for (clear_k = 0; clear_k < 4; clear_k = clear_k + 1) begin
                    o_sub_za_slice_data[clear_r][clear_c][clear_k] = 32'd0;
                    o_sub_za_slice_p[clear_r][clear_c][clear_k] = 4'b0000;
                end
            end
        end

        if ((load_store_state_q == LOAD_STORE_ROUTE) &&
            !i_za_load_store_flush && current_slot_valid) begin
            case (cmd_tile_type_q)
                3'b000: begin : route_b
                    if (cmd_v_h_q) begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[chunk][current_slot_addr[5:2]][current_slot_addr[1:0]] = 1'b1;
                                o_sub_za_slice_data[chunk][current_slot_addr[5:2]][current_slot_addr[1:0]] =
                                    work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[chunk][current_slot_addr[5:2]][current_slot_addr[1:0]] =
                                    decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[chunk][current_slot_addr[5:2]][current_slot_addr[1:0]];
                            end
                        end
                    end else begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[current_slot_addr[5:2]][chunk][current_slot_addr[1:0]] = 1'b1;
                                o_sub_za_slice_data[current_slot_addr[5:2]][chunk][current_slot_addr[1:0]] =
                                    work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[current_slot_addr[5:2]][chunk][current_slot_addr[1:0]] =
                                    decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[current_slot_addr[5:2]][chunk][current_slot_addr[1:0]];
                            end
                        end
                    end
                end

                3'b001: begin : route_h
                    if (cmd_v_h_q) begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[chunk][current_slot_addr[4:1]][{current_slot_addr[0], cmd_da_q[0]}] = 1'b1;
                                o_sub_za_slice_data[chunk][current_slot_addr[4:1]][{current_slot_addr[0], cmd_da_q[0]}] =
                                    work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[chunk][current_slot_addr[4:1]][{current_slot_addr[0], cmd_da_q[0]}] =
                                    decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[chunk][current_slot_addr[4:1]][{current_slot_addr[0], cmd_da_q[0]}];
                            end
                        end
                    end else begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[current_slot_addr[4:1]][chunk][{current_slot_addr[0], cmd_da_q[0]}] = 1'b1;
                                o_sub_za_slice_data[current_slot_addr[4:1]][chunk][{current_slot_addr[0], cmd_da_q[0]}] =
                                    work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[current_slot_addr[4:1]][chunk][{current_slot_addr[0], cmd_da_q[0]}] =
                                    decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[current_slot_addr[4:1]][chunk][{current_slot_addr[0], cmd_da_q[0]}];
                            end
                        end
                    end
                end

                3'b010: begin : route_s
                    if (cmd_v_h_q) begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[chunk][current_slot_addr[3:0]][cmd_da_q[1:0]] = 1'b1;
                                o_sub_za_slice_data[chunk][current_slot_addr[3:0]][cmd_da_q[1:0]] =
                                    work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[chunk][current_slot_addr[3:0]][cmd_da_q[1:0]] =
                                    decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[chunk][current_slot_addr[3:0]][cmd_da_q[1:0]];
                            end
                        end
                    end else begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[current_slot_addr[3:0]][chunk][cmd_da_q[1:0]] = 1'b1;
                                o_sub_za_slice_data[current_slot_addr[3:0]][chunk][cmd_da_q[1:0]] =
                                    work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[current_slot_addr[3:0]][chunk][cmd_da_q[1:0]] =
                                    decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[current_slot_addr[3:0]][chunk][cmd_da_q[1:0]];
                            end
                        end
                    end
                end

                3'b011: begin : route_d
                    if (cmd_v_h_q) begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[{cmd_da_q[1], chunk[3:1]}]
                                           [{cmd_da_q[2], current_slot_addr[2:0]}]
                                           [{cmd_da_q[0], chunk[0]}] = 1'b1;
                                o_sub_za_slice_data[{cmd_da_q[1], chunk[3:1]}]
                                                   [{cmd_da_q[2], current_slot_addr[2:0]}]
                                                   [{cmd_da_q[0], chunk[0]}] = work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[{cmd_da_q[1], chunk[3:1]}]
                                                [{cmd_da_q[2], current_slot_addr[2:0]}]
                                                [{cmd_da_q[0], chunk[0]}] = decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[{cmd_da_q[1], chunk[3:1]}]
                                                            [{cmd_da_q[2], current_slot_addr[2:0]}]
                                                            [{cmd_da_q[0], chunk[0]}];
                            end
                        end
                    end else begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[{cmd_da_q[1], current_slot_addr[2:0]}]
                                           [{cmd_da_q[2], chunk[3:1]}]
                                           [{cmd_da_q[0], chunk[0]}] = 1'b1;
                                o_sub_za_slice_data[{cmd_da_q[1], current_slot_addr[2:0]}]
                                                   [{cmd_da_q[2], chunk[3:1]}]
                                                   [{cmd_da_q[0], chunk[0]}] = work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[{cmd_da_q[1], current_slot_addr[2:0]}]
                                                [{cmd_da_q[2], chunk[3:1]}]
                                                [{cmd_da_q[0], chunk[0]}] = decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[{cmd_da_q[1], current_slot_addr[2:0]}]
                                                            [{cmd_da_q[2], chunk[3:1]}]
                                                            [{cmd_da_q[0], chunk[0]}];
                            end
                        end
                    end
                end

                3'b100: begin : route_q
                    if (cmd_v_h_q) begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[{cmd_da_q[1:0], chunk[3:2]}]
                                           [{cmd_da_q[3:2], current_slot_addr[1:0]}]
                                           [chunk[1:0]] = 1'b1;
                                o_sub_za_slice_data[{cmd_da_q[1:0], chunk[3:2]}]
                                                   [{cmd_da_q[3:2], current_slot_addr[1:0]}]
                                                   [chunk[1:0]] = work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[{cmd_da_q[1:0], chunk[3:2]}]
                                                [{cmd_da_q[3:2], current_slot_addr[1:0]}]
                                                [chunk[1:0]] = decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[{cmd_da_q[1:0], chunk[3:2]}]
                                                            [{cmd_da_q[3:2], current_slot_addr[1:0]}]
                                                            [chunk[1:0]];
                            end
                        end
                    end else begin
                        for (chunk = 0; chunk < 16; chunk = chunk + 1) begin
                            if (cmd_wr_en_q) begin
                                o_sub_za_en[{cmd_da_q[1:0], current_slot_addr[1:0]}]
                                           [{cmd_da_q[3:2], chunk[3:2]}]
                                           [chunk[1:0]] = 1'b1;
                                o_sub_za_slice_data[{cmd_da_q[1:0], current_slot_addr[1:0]}]
                                                   [{cmd_da_q[3:2], chunk[3:2]}]
                                                   [chunk[1:0]] = work_vector_q[chunk*32 +: 32];
                                o_sub_za_slice_p[{cmd_da_q[1:0], current_slot_addr[1:0]}]
                                                [{cmd_da_q[3:2], chunk[3:2]}]
                                                [chunk[1:0]] = decoded_slice_p_q[chunk];
                            end
                            if (cmd_rd_en_q) begin
                                store_slot_data_comb[chunk*32 +: 32] =
                                    i_sub_za_slice_read_data[{cmd_da_q[1:0], current_slot_addr[1:0]}]
                                                            [{cmd_da_q[3:2], chunk[3:2]}]
                                                            [chunk[1:0]];
                            end
                        end
                    end
                end

                default: begin
                    // Illegal tile types are completed in one cycle and never
                    // reach ROUTE.  Keep an explicit no-op for completeness.
                end
            endcase
        end
    end

    // Assemble STORE data directly into its final low-to-high slot position.
    // This avoids a variable-width alignment shift when a deduplicated command
    // completes after fewer than four physical slots.
    always @(*) begin
        store_result_next_comb = work_vector_q;
        case (slot_idx_q)
            2'd0: store_result_next_comb[511:0] = store_slot_data_comb;
            2'd1: store_result_next_comb[1023:512] = store_slot_data_comb;
            2'd2: store_result_next_comb[1535:1024] = store_slot_data_comb;
            default: store_result_next_comb[2047:1536] = store_slot_data_comb;
        endcase
    end

    // -------------------------------------------------------------------------
    // Command capture, FRONT register and one-cycle compact-slot scheduler.
    // -------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin : load_store_sequential
        integer idx;
        if (!rst_n) begin
            load_store_state_q <= LOAD_STORE_IDLE;
            cmd_v_h_q <= 1'b0;
            cmd_tile_type_q <= 3'd0;
            cmd_wr_en_q <= 1'b0;
            cmd_rd_en_q <= 1'b0;
            cmd_da_q <= 4'd0;
            cmd_base_addr_q <= 6'd0;
            cmd_bias_addr_q <= 6'd0;
            cmd_p_q <= 64'd0;
            cmd_vector_num_q <= 2'd0;
            compact_valid_q <= 4'd0;
            slot_idx_q <= 2'd0;
            last_slot_idx_q <= 2'd0;
            work_vector_q <= 2048'd0;
            o_LDR_VECTOR <= 2048'd0;
            o_za_load_store_done <= 1'b0;
            o_za_store_data_valid <= 1'b0;
            for (idx = 0; idx < 4; idx = idx + 1) begin
                compact_addr_q[idx] <= 6'd0;
            end
            for (idx = 0; idx < 16; idx = idx + 1) begin
                decoded_slice_p_q[idx] <= 4'd0;
            end
        end else if (i_za_load_store_flush) begin
            load_store_state_q <= LOAD_STORE_IDLE;
            cmd_v_h_q <= 1'b0;
            cmd_tile_type_q <= 3'd0;
            cmd_wr_en_q <= 1'b0;
            cmd_rd_en_q <= 1'b0;
            cmd_da_q <= 4'd0;
            cmd_base_addr_q <= 6'd0;
            cmd_bias_addr_q <= 6'd0;
            cmd_p_q <= 64'd0;
            cmd_vector_num_q <= 2'd0;
            compact_valid_q <= 4'd0;
            slot_idx_q <= 2'd0;
            last_slot_idx_q <= 2'd0;
            work_vector_q <= 2048'd0;
            o_za_load_store_done <= 1'b0;
            o_za_store_data_valid <= 1'b0;
            for (idx = 0; idx < 4; idx = idx + 1) begin
                compact_addr_q[idx] <= 6'd0;
            end
            for (idx = 0; idx < 16; idx = idx + 1) begin
                decoded_slice_p_q[idx] <= 4'd0;
            end
        end else begin
            o_za_load_store_done <= 1'b0;
            o_za_store_data_valid <= 1'b0;

            case (load_store_state_q)
                LOAD_STORE_IDLE: begin
                    if (command_accept) begin
                        if (!command_direction_valid) begin
                            o_za_load_store_done <= 1'b1;
                        end else if (command_empty_or_illegal) begin
                            o_za_load_store_done <= 1'b1;
                            if (i_za_load_store_rd_en) begin
                                o_za_store_data_valid <= 1'b1;
                                o_LDR_VECTOR <= 2048'd0;
                            end
                        end else begin
                            cmd_v_h_q <= i_v_h;
                            cmd_tile_type_q <= i_tile_type;
                            cmd_wr_en_q <= i_za_load_store_wr_en;
                            cmd_rd_en_q <= i_za_load_store_rd_en;
                            cmd_da_q <= i_da;
                            cmd_base_addr_q <= i_base_addr;
                            cmd_bias_addr_q <= i_bias_addr;
                            cmd_p_q <= i_p;
                            cmd_vector_num_q <= i_vector_num;
                            work_vector_q <= i_za_load_store_wr_en ? i_LDR_VECTOR : 2048'd0;
                            slot_idx_q <= 2'd0;
                            last_slot_idx_q <= 2'd0;
                            load_store_state_q <= LOAD_STORE_FRONT;
                        end
                    end
                end

                LOAD_STORE_FRONT: begin
                    compact_valid_q <= front_compact_valid;
                    for (idx = 0; idx < 4; idx = idx + 1) begin
                        compact_addr_q[idx] <= front_compact_addr[idx];
                    end
                    for (idx = 0; idx < 16; idx = idx + 1) begin
                        if (cmd_vector_num_q != 2'b01) begin
                            decoded_slice_p_q[idx] <= 4'b1111;
                        end else begin
                            case (cmd_tile_type_q)
                                3'b000: decoded_slice_p_q[idx] <= cmd_p_q[idx*4 +: 4];
                                3'b001: decoded_slice_p_q[idx] <= {
                                    cmd_p_q[idx*4+2], cmd_p_q[idx*4+2],
                                    cmd_p_q[idx*4], cmd_p_q[idx*4]
                                };
                                3'b010: decoded_slice_p_q[idx] <= {4{cmd_p_q[idx*4]}};
                                3'b011: decoded_slice_p_q[idx] <= {4{cmd_p_q[(idx/2)*8]}};
                                3'b100: decoded_slice_p_q[idx] <= {4{cmd_p_q[(idx/4)*16]}};
                                default: decoded_slice_p_q[idx] <= 4'b1111;
                            endcase
                        end
                    end
                    slot_idx_q <= 2'd0;
                    last_slot_idx_q <= front_last_slot_idx;
                    load_store_state_q <= LOAD_STORE_ROUTE;
                end

                LOAD_STORE_ROUTE: begin
                    if (cmd_wr_en_q) begin
                        work_vector_q <= {512'd0, work_vector_q[2047:512]};
                    end else if (cmd_rd_en_q) begin
                        work_vector_q <= store_result_next_comb;
                    end

                    if (slot_idx_q == last_slot_idx_q) begin
                        load_store_state_q <= LOAD_STORE_IDLE;
                        o_za_load_store_done <= 1'b1;
                        if (cmd_rd_en_q) begin
                            o_LDR_VECTOR <= store_result_next_comb;
                            o_za_store_data_valid <= 1'b1;
                        end
                    end else begin
                        slot_idx_q <= slot_idx_q + 2'd1;
                        load_store_state_q <= LOAD_STORE_ROUTE;
                    end
                end

                default: begin
                    load_store_state_q <= LOAD_STORE_IDLE;
                end
            endcase
        end
    end

endmodule
