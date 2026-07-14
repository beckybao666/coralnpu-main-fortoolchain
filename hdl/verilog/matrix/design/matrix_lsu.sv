`timescale 1ns/1ps

// Matrix LSU phase-1 implementation.
//
// Phase-1 supported paths:
// - Load PRF: Memory -> LSU -> Arb writeback -> ROB -> Retire -> PRF.
// - Load ZRF: Memory -> LSU -> Arb writeback -> ROB -> Retire -> ZRF.
// - Load ZA : Memory -> LSU -> compute_unit ZA side port -> PE_ZA_Array.
// - Store ZA: PE_ZA_Array -> compute_unit ZA side port -> LSU -> Memory.
//
// Store PRF/ZRF source read ports are reserved as commented placeholders.
// Enable them only after PRF/ZRF wrappers provide independent LSU read ports.
module matrix_lsu #(
    parameter int UOP_WIDTH = 72,
    parameter int ROB_IDX_WIDTH = 4,

    parameter int UOP_FUNCT_LSB      = 64,
    parameter int UOP_RS2_LSB        = 53,
    parameter int UOP_RD_LSB         = 48,
    parameter int UOP_LOAD_FLAG_BIT  = 37,
    parameter int UOP_VECTOR_NUM_LSB = 35,
    parameter int UOP_BASE_SLICE_LSB = 29,
    parameter int UOP_IMM_LSB        = 11,
    parameter int VL_BYTES_LG2       = 6,

    // Custom-2 vector/predicate load funct values.
    // matrix_backend_decode maps funct5 to uop[70:64] as {2'b00, funct5}.
    parameter logic [6:0] FUNCT_LD1B  = 7'h01,
    parameter logic [6:0] FUNCT_LD1D  = 7'h02,
    parameter logic [6:0] FUNCT_LD1H  = 7'h03,
    parameter logic [6:0] FUNCT_LD1Q  = 7'h04,
    parameter logic [6:0] FUNCT_LD1W  = 7'h05,
    parameter logic [6:0] FUNCT_LDR   = 7'h06,
    parameter logic [6:0] FUNCT_ST1B  = 7'h07,
    parameter logic [6:0] FUNCT_ST1D  = 7'h08,
    parameter logic [6:0] FUNCT_ST1H  = 7'h09,
    parameter logic [6:0] FUNCT_ST1Q  = 7'h0A,
    parameter logic [6:0] FUNCT_ST1W  = 7'h0B,
    parameter logic [6:0] FUNCT_STR   = 7'h0C,
    parameter logic [6:0] FUNCT_ZLD1B = 7'h0D,
    parameter logic [6:0] FUNCT_ZLD1H = 7'h0E,
    parameter logic [6:0] FUNCT_ZLD1W = 7'h0F,
    parameter logic [6:0] FUNCT_ZLD1D = 7'h10,
    parameter logic [6:0] FUNCT_ZLDR  = 7'h11,
    parameter logic [6:0] FUNCT_PLDR  = 7'h12,

    // Optional future target field. Encoding: 0=ZA, 1=PRF, 2=ZRF.
    parameter bit USE_UOP_TARGET_FIELD = 1'b0,
    parameter int UOP_TARGET_LSB = 0
) (
    input  logic                     clk,
    input  logic                     rst_n,
    input  logic                     i_flush,

    // LSU_RS -> LSU
    input  logic                     i_lsu_rs_valid,
    output logic                     o_lsu_rs_ready,
    input  logic [UOP_WIDTH-1:0]     i_lsu_rs_uop,
    input  logic [ROB_IDX_WIDTH-1:0] i_lsu_rs_rob_idx,
    input  logic [31:0]              i_lsu_rs_base_addr_rn,
    input  logic [31:0]              i_lsu_rs_offset_addr_rm,

    // Existing LSU_RS mask path. This is not an LSU PRF read port.
    input  logic [63:0]              i_lsu_p_mask,

    // LSU <-> memory / DBus bridge
    output logic                     o_mem_req_valid,
    input  logic                     i_mem_req_ready,
    output logic                     o_mem_req_write,
    output logic [31:0]              o_mem_req_addr,
    output logic [255:0]             o_mem_req_data,
    output logic [31:0]              o_mem_req_wstrb,
    output logic                     o_mem_req_last,
    input  logic                     i_lsu_valid,
    input  logic [255:0]             i_lsu_data,
    input  logic                     i_lsu_last,
    input  logic                     i_mem_fault_valid,
    input  logic [31:0]              i_mem_fault_cause,

    // LSU -> Arb writeback path. Used by Load PRF/ZRF result or any LSU fault.
    output logic                     o_lsu_arb_wb_valid,
    output logic [ROB_IDX_WIDTH-1:0] o_lsu_arb_wb_rob_idx,
    output logic [4:0]               o_lsu_arb_wb_waddr,
    output logic [2047:0]            o_lsu_arb_wb_wdata,
    output logic [255:0]             o_lsu_arb_wb_we_byte,
    output logic                     o_lsu_arb_wb_exception,
    output logic [31:0]              o_lsu_arb_wb_cause,
    output logic [4:0]               o_lsu_arb_wb_fflags,
    input  logic                     i_lsu_arb_wb_ack,
    input  logic                     i_lsu_arb_hold,

    // LSU normal done path. Used by normal ZA load/store.
    output logic                     o_lsu_rob_done_valid,
    output logic [ROB_IDX_WIDTH-1:0] o_lsu_rob_done_rob_idx,
    input  logic                     i_lsu_rob_done_ready,

    // LSU <-> compute_unit ZA side port
    output logic                     o_lsu_za_valid,
    output logic                     o_lsu_za_write,
    output logic [UOP_WIDTH-1:0]     o_lsu_za_uop,
    output logic [2047:0]            o_lsu_za_wdata,
    output logic [63:0]              o_lsu_za_p_mask,
    input  logic                     i_lsu_za_ready,
    input  logic [2047:0]            i_lsu_za_rdata,

    output logic                     o_lsu_busy

    // Phase-2 Store PRF source read port placeholder:
    // , output logic        o_lsu_prf_ren
    // , output logic [3:0]  o_lsu_prf_raddr
    // , input  logic [63:0] i_lsu_prf_rdata

    // Phase-2 Store ZRF source read port placeholder:
    // , output logic          o_lsu_zrf_ren
    // , output logic [4:0]    o_lsu_zrf_rbase
    // , output logic [1:0]    o_lsu_zrf_vector_num
    // , input  logic [2047:0] i_lsu_zrf_rdata
);

    localparam logic [1:0] TARGET_ZA  = 2'd0;
    localparam logic [1:0] TARGET_PRF = 2'd1;
    localparam logic [1:0] TARGET_ZRF = 2'd2;

    typedef enum logic [2:0] {
        S_IDLE,
        S_ZA_READ,
        S_MEM_REQ,
        S_WAIT_RDATA,
        S_ZA_WRITE,
        S_WB_ARB,
        S_DONE
    } state_t;

    state_t state_q;
    state_t state_d;

    logic [1:0]                  target_q;
    logic [UOP_WIDTH-1:0]        uop_q;
    logic [ROB_IDX_WIDTH-1:0]    rob_idx_q;
    logic [31:0]                 base_addr_q;
    logic [2047:0]               data_buf_q;
    logic [63:0]                 p_mask_q;
    logic [2:0]                  beat_idx_q;
    logic [3:0]                  beat_limit_q;
    logic                        is_load_q;
    logic                        fault_q;
    logic [31:0]                 fault_cause_q;

    wire [6:0] incoming_funct      = i_lsu_rs_uop[UOP_FUNCT_LSB +: 7];
    wire [4:0] incoming_rs2        = i_lsu_rs_uop[UOP_RS2_LSB +: 5];
    wire [1:0] incoming_vector_num = i_lsu_rs_uop[UOP_VECTOR_NUM_LSB +: 2];
    wire       incoming_is_load    = i_lsu_rs_uop[UOP_LOAD_FLAG_BIT];
    wire [5:0] incoming_base_slice = i_lsu_rs_uop[UOP_BASE_SLICE_LSB +: 6];
    wire [11:0] incoming_imm       = i_lsu_rs_uop[UOP_IMM_LSB +: 12];
    wire [1:0] incoming_target_raw = i_lsu_rs_uop[UOP_TARGET_LSB +: 2];

    logic [1:0]   incoming_target;
    logic [3:0]   incoming_beat_limit;
    logic [2:0]   incoming_element_shift;
    logic         incoming_is_scaled_element_mem;
    logic         incoming_is_array_vector_mem;
    logic [255:0] current_store_beat;
    logic [31:0]  current_store_wstrb;
    logic [255:0] wb_we_byte_next;
    logic [8:0]   wb_active_bytes;
    logic [5:0]   store_pred_base;

    wire mem_req_fire  = o_mem_req_valid && i_mem_req_ready;
    wire mem_resp_fire = i_lsu_valid;
    wire za_fire       = o_lsu_za_valid && i_lsu_za_ready && !i_lsu_arb_hold;
    wire wb_fire       = o_lsu_arb_wb_valid && i_lsu_arb_wb_ack && !i_lsu_arb_hold;
    wire done_fire     = o_lsu_rob_done_valid && i_lsu_rob_done_ready;
    wire last_beat     = (beat_idx_q == (beat_limit_q[2:0] - 3'd1));
    wire signed [31:0] incoming_zldr_imm_bytes =
        $signed({{23{incoming_imm[8]}}, incoming_imm[8:0]}) <<< VL_BYTES_LG2;
    wire [31:0] incoming_scaled_rm =
        i_lsu_rs_offset_addr_rm << incoming_element_shift;
    wire [31:0] incoming_array_vector_imm_bytes =
        {{26{1'b0}}, incoming_base_slice} << VL_BYTES_LG2;

    // Decode only the address-generation mode here. The architectural uop
    // funct already uniquely identifies element size, so the packed uop does
    // not need another element-size field.
    always_comb begin
        incoming_element_shift       = 3'd0;
        incoming_is_scaled_element_mem = 1'b1;
        incoming_is_array_vector_mem = 1'b0;

        case (incoming_funct)
            FUNCT_LD1B, FUNCT_ST1B: incoming_element_shift = 3'd0;
            FUNCT_LD1H, FUNCT_ST1H: incoming_element_shift = 3'd1;
            FUNCT_LD1W, FUNCT_ST1W: incoming_element_shift = 3'd2;
            FUNCT_LD1D, FUNCT_ST1D: incoming_element_shift = 3'd3;
            FUNCT_LD1Q, FUNCT_ST1Q: incoming_element_shift = 3'd4;
            FUNCT_LDR, FUNCT_STR: begin
                incoming_is_scaled_element_mem = 1'b0;
                incoming_is_array_vector_mem   = 1'b1;
            end
            default: begin
                incoming_element_shift         = 3'd0;
                incoming_is_scaled_element_mem = 1'b0;
            end
        endcase
    end

    logic [31:0] incoming_eff_addr;
    always_comb begin
        if (incoming_funct == FUNCT_ZLDR) begin
            incoming_eff_addr =
                i_lsu_rs_base_addr_rn + incoming_zldr_imm_bytes;
        end else if (incoming_is_array_vector_mem) begin
            // v3 used nonzero rs2 as a Matrix-local scalar offset for LDR/STR.
            // Keep that encoding operational while the new architectural
            // LDR_OFF/STR_OFF form uses rs2=0 and off4 * SVL-bytes.
            incoming_eff_addr = (incoming_rs2 != 5'd0) ?
                (i_lsu_rs_base_addr_rn + i_lsu_rs_offset_addr_rm) :
                (i_lsu_rs_base_addr_rn + incoming_array_vector_imm_bytes);
        end else if (incoming_is_scaled_element_mem) begin
            incoming_eff_addr = i_lsu_rs_base_addr_rn + incoming_scaled_rm;
        end else begin
            incoming_eff_addr =
                i_lsu_rs_base_addr_rn + i_lsu_rs_offset_addr_rm;
        end
    end

    assign o_lsu_rs_ready = (state_q == S_IDLE) && !i_flush;
    assign o_lsu_busy     = (state_q != S_IDLE) && !i_flush;

    // Decode phase-1 destination class.
    always_comb begin
        incoming_target = TARGET_ZA;

        if (USE_UOP_TARGET_FIELD) begin
            case (incoming_target_raw)
                TARGET_PRF: incoming_target = TARGET_PRF;
                TARGET_ZRF: incoming_target = TARGET_ZRF;
                default:    incoming_target = TARGET_ZA;
            endcase
        end else if (incoming_is_load && (incoming_funct == FUNCT_PLDR)) begin
            incoming_target = TARGET_PRF;
        end else if (incoming_is_load &&
                    ((incoming_funct == FUNCT_ZLD1B) ||
                     (incoming_funct == FUNCT_ZLD1H) ||
                     (incoming_funct == FUNCT_ZLD1W) ||
                     (incoming_funct == FUNCT_ZLD1D) ||
                     (incoming_funct == FUNCT_ZLDR))) begin
            incoming_target = TARGET_ZRF;
        end
    end

    // Convert vector_num to 256-bit memory beats.
    always_comb begin
        if (incoming_target == TARGET_PRF) begin
            incoming_beat_limit = 4'd1;
        end else begin
            case (incoming_vector_num)
                2'b01:   incoming_beat_limit = 4'd2; // 1V = 512 bit
                2'b10:   incoming_beat_limit = 4'd4; // 2V = 1024 bit
                2'b11:   incoming_beat_limit = 4'd8; // 4V = 2048 bit
                default: incoming_beat_limit = 4'd2; // Conservative 1V default
            endcase
        end
    end

    // Select one 256-bit store beat from the 2048-bit buffer.
    always_comb begin
        case (beat_idx_q)
            3'd0:    current_store_beat = data_buf_q[255:0];
            3'd1:    current_store_beat = data_buf_q[511:256];
            3'd2:    current_store_beat = data_buf_q[767:512];
            3'd3:    current_store_beat = data_buf_q[1023:768];
            3'd4:    current_store_beat = data_buf_q[1279:1024];
            3'd5:    current_store_beat = data_buf_q[1535:1280];
            3'd6:    current_store_beat = data_buf_q[1791:1536];
            3'd7:    current_store_beat = data_buf_q[2047:1792];
            default: current_store_beat = 256'd0;
        endcase
    end

    // Generate the current 256-bit store beat byte strobe from Pg mask.
    always_comb begin
        current_store_wstrb = 32'd0;
        store_pred_base = {beat_idx_q[0], 5'd0};
        for (int byte_lane = 0; byte_lane < 32; byte_lane++) begin
            current_store_wstrb[byte_lane] = p_mask_q[store_pred_base + byte_lane];
        end
    end

    // Generate ROB vector byte-enable for Load PRF/ZRF writeback.
    always_comb begin
        wb_we_byte_next = 256'd0;
        wb_active_bytes = (target_q == TARGET_PRF) ? 9'd8 : {beat_limit_q, 5'd0};
        for (int byte_idx = 0; byte_idx < 256; byte_idx++) begin
            if (byte_idx < wb_active_bytes) begin
                wb_we_byte_next[byte_idx] = 1'b1;
            end
        end
    end

    always_comb begin
        state_d = state_q;

        o_mem_req_valid = 1'b0;
        o_mem_req_write = !is_load_q;
        o_mem_req_addr  = base_addr_q + {24'd0, beat_idx_q, 5'd0};
        o_mem_req_data  = current_store_beat;
        o_mem_req_wstrb = is_load_q ? 32'hFFFF_FFFF : current_store_wstrb;
        o_mem_req_last  = last_beat;

        o_lsu_arb_wb_valid     = 1'b0;
        o_lsu_arb_wb_rob_idx   = rob_idx_q;
        o_lsu_arb_wb_waddr     = uop_q[UOP_RD_LSB +: 5];
        o_lsu_arb_wb_wdata     = fault_q ? 2048'd0 : data_buf_q;
        o_lsu_arb_wb_we_byte   = fault_q ? 256'd0 : wb_we_byte_next;
        o_lsu_arb_wb_exception = fault_q;
        o_lsu_arb_wb_cause     = fault_q ? fault_cause_q : 32'd0;
        o_lsu_arb_wb_fflags    = 5'd0;

        o_lsu_rob_done_valid   = 1'b0;
        o_lsu_rob_done_rob_idx = rob_idx_q;

        o_lsu_za_valid  = 1'b0;
        o_lsu_za_write  = 1'b0;
        o_lsu_za_uop    = uop_q;
        o_lsu_za_wdata  = data_buf_q;
        o_lsu_za_p_mask = p_mask_q;

        if (i_flush) begin
            state_d = S_IDLE;
        end else begin
            case (state_q)
                S_IDLE: begin
                    if (i_lsu_rs_valid) begin
                        if (incoming_is_load) begin
                            state_d = S_MEM_REQ;
                        end else begin
                            state_d = S_ZA_READ;
                        end
                    end
                end

                S_ZA_READ: begin
                    o_lsu_za_valid = 1'b1;
                    o_lsu_za_write = 1'b0;
                    if (za_fire) begin
                        state_d = S_MEM_REQ;
                    end
                end

                S_MEM_REQ: begin
                    o_mem_req_valid = 1'b1;
                    o_mem_req_write = !is_load_q;
                    if (i_mem_fault_valid) begin
                        state_d = S_WB_ARB;
                    end else if (mem_req_fire) begin
                        if (is_load_q) begin
                            state_d = S_WAIT_RDATA;
                        end else if (last_beat) begin
                            state_d = S_DONE;
                        end
                    end
                end

                S_WAIT_RDATA: begin
                    if (i_mem_fault_valid) begin
                        state_d = S_WB_ARB;
                    end else if (mem_resp_fire) begin
                        if (i_lsu_last) begin
                            if (target_q == TARGET_ZA) begin
                                state_d = S_ZA_WRITE;
                            end else begin
                                state_d = S_WB_ARB;
                            end
                        end else begin
                            state_d = S_MEM_REQ;
                        end
                    end
                end

                S_ZA_WRITE: begin
                    o_lsu_za_valid = 1'b1;
                    o_lsu_za_write = 1'b1;
                    if (za_fire) begin
                        state_d = S_DONE;
                    end
                end

                S_WB_ARB: begin
                    o_lsu_arb_wb_valid = 1'b1;
                    if (wb_fire) begin
                        state_d = S_IDLE;
                    end
                end

                S_DONE: begin
                    o_lsu_rob_done_valid = 1'b1;
                    if (done_fire) begin
                        state_d = S_IDLE;
                    end
                end

                default: begin
                    state_d = S_IDLE;
                end
            endcase
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_q       <= S_IDLE;
            target_q      <= TARGET_ZA;
            uop_q         <= '0;
            rob_idx_q     <= '0;
            base_addr_q   <= 32'd0;
            data_buf_q    <= 2048'd0;
            p_mask_q      <= 64'd0;
            beat_idx_q    <= 3'd0;
            beat_limit_q  <= 4'd1;
            is_load_q     <= 1'b0;
            fault_q       <= 1'b0;
            fault_cause_q <= 32'd0;
        end else if (i_flush) begin
            state_q       <= S_IDLE;
            target_q      <= TARGET_ZA;
            uop_q         <= '0;
            rob_idx_q     <= '0;
            base_addr_q   <= 32'd0;
            data_buf_q    <= 2048'd0;
            p_mask_q      <= 64'd0;
            beat_idx_q    <= 3'd0;
            beat_limit_q  <= 4'd1;
            is_load_q     <= 1'b0;
            fault_q       <= 1'b0;
            fault_cause_q <= 32'd0;
        end else begin
            state_q <= state_d;

            if ((state_q == S_IDLE) && i_lsu_rs_valid && o_lsu_rs_ready) begin
                target_q      <= incoming_target;
                uop_q         <= i_lsu_rs_uop;
                rob_idx_q     <= i_lsu_rs_rob_idx;
                base_addr_q   <= incoming_eff_addr;
                data_buf_q    <= 2048'd0;
                // LDR/STR array-vector accesses are architecturally
                // unpredicated. LD1/ST1 continue to use the PRF mask.
                p_mask_q      <= incoming_is_array_vector_mem ?
                    64'hFFFF_FFFF_FFFF_FFFF : i_lsu_p_mask;
                beat_idx_q    <= 3'd0;
                beat_limit_q  <= incoming_beat_limit;
                is_load_q     <= incoming_is_load;
                fault_q       <= 1'b0;
                fault_cause_q <= 32'd0;
            end

            if (za_fire && (state_q == S_ZA_READ)) begin
                data_buf_q <= i_lsu_za_rdata;
            end

            if (((state_q == S_MEM_REQ) || (state_q == S_WAIT_RDATA)) &&
                i_mem_fault_valid) begin
                fault_q       <= 1'b1;
                fault_cause_q <= i_mem_fault_cause;
            end

            if ((state_q == S_MEM_REQ) && mem_req_fire && !i_mem_fault_valid &&
                !is_load_q && !last_beat) begin
                beat_idx_q <= beat_idx_q + 3'd1;
            end

            if ((state_q == S_WAIT_RDATA) && mem_resp_fire && !i_mem_fault_valid) begin
                case (beat_idx_q)
                    3'd0: data_buf_q[255:0]      <= i_lsu_data;
                    3'd1: data_buf_q[511:256]    <= i_lsu_data;
                    3'd2: data_buf_q[767:512]    <= i_lsu_data;
                    3'd3: data_buf_q[1023:768]   <= i_lsu_data;
                    3'd4: data_buf_q[1279:1024]  <= i_lsu_data;
                    3'd5: data_buf_q[1535:1280]  <= i_lsu_data;
                    3'd6: data_buf_q[1791:1536]  <= i_lsu_data;
                    3'd7: data_buf_q[2047:1792]  <= i_lsu_data;
                    default: data_buf_q[255:0]   <= i_lsu_data;
                endcase

                if (!i_lsu_last) begin
                    beat_idx_q <= beat_idx_q + 3'd1;
                end
            end

            if (wb_fire || done_fire) begin
                beat_idx_q    <= 3'd0;
                fault_q       <= 1'b0;
                fault_cause_q <= 32'd0;
            end
        end
    end

endmodule
