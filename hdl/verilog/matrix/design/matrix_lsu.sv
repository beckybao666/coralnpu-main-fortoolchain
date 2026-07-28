`timescale 1ns/1ps

// Matrix LSU phase-1 implementation.
//
// Phase-1 supported paths:
// - Load PRF: Memory -> LSU -> Arb writeback -> ROB -> Retire -> PRF.
// - Load ZRF: Memory -> LSU -> Arb writeback -> ROB -> Retire -> ZRF.
// - Load ZA : Memory -> LSU -> compute_unit ZA side port -> PE_ZA_Array.
// - Store ZA: PE_ZA_Array -> compute_unit ZA side port -> LSU -> Memory.
// - Store ZRF/PRF: dispatch-time register snapshot -> LSU_RS -> LSU -> Memory.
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
    parameter logic [6:0] FUNCT_ZST1B = 7'h13,
    parameter logic [6:0] FUNCT_ZST1H = 7'h14,
    parameter logic [6:0] FUNCT_ZST1W = 7'h15,
    parameter logic [6:0] FUNCT_ZST1D = 7'h16,
    parameter logic [6:0] FUNCT_ZSTR  = 7'h17,
    parameter logic [6:0] FUNCT_PSTR  = 7'h18,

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
    input  logic [31:0]              i_lsu_rs_za_base_scalar,
    input  logic [2047:0]            i_lsu_rs_store_data_z,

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
    logic [4:0]                  load_byte_offset_q;
    logic [31:0]                 za_base_scalar_q;
    logic [2047:0]               data_buf_q;
    logic [2303:0]               load_raw_buf_q;
    logic [63:0]                 p_mask_q;
    logic [3:0]                  beat_idx_q;
    logic [3:0]                  beat_limit_q;
    logic [8:0]                  beat_enable_q;
    logic                        is_load_q;
    logic                        fault_q;
    logic [31:0]                 fault_cause_q;

    wire [6:0] incoming_funct      = i_lsu_rs_uop[UOP_FUNCT_LSB +: 7];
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
    logic [63:0]  incoming_store_byte_active;
    logic [63:0]  current_store_byte_active;
    logic [255:0] wb_we_byte_next;
    logic [8:0]   wb_active_bytes;
    logic [2047:0] za_write_wdata;
    logic [2047:0] zrf_write_wdata;
    logic [63:0]   za_write_p_mask;
    logic [63:0]   incoming_ld1_byte_active;
    logic [8:0]    incoming_beat_enable;
    logic [3:0]    incoming_first_beat;
    logic [3:0]    next_beat_idx;
    logic          later_beat_valid;
    logic [2047:0] load_payload_data;

    wire [7:0] load_shift_bits = {load_byte_offset_q, 3'b000};
    wire [2303:0] shifted_load_data = load_raw_buf_q >> load_shift_bits;
    wire [2047:0] load_result_data = shifted_load_data[2047:0];
    wire [2047:0] operation_data = is_load_q ? load_payload_data : data_buf_q;
    wire [767:0] aligned_store_data =
        {256'd0, data_buf_q[511:0]} << load_shift_bits;
    wire [95:0] aligned_store_byte_active =
        {32'd0, current_store_byte_active} << load_byte_offset_q;

    wire mem_req_fire  = o_mem_req_valid && i_mem_req_ready;
    wire mem_resp_fire = i_lsu_valid;
    wire za_fire       = o_lsu_za_valid && i_lsu_za_ready && !i_lsu_arb_hold;
    wire wb_fire       = o_lsu_arb_wb_valid && i_lsu_arb_wb_ack && !i_lsu_arb_hold;
    wire done_fire     = o_lsu_rob_done_valid && i_lsu_rob_done_ready;
    wire last_beat     = !later_beat_valid;
    wire signed [31:0] incoming_zldr_imm_bytes =
        $signed({{23{incoming_imm[8]}}, incoming_imm[8:0]}) <<< VL_BYTES_LG2;
    wire signed [31:0] incoming_pldr_imm_bytes =
        $signed({{23{incoming_imm[8]}}, incoming_imm[8:0]}) <<< 3;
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
            FUNCT_LD1B, FUNCT_ST1B, FUNCT_ZLD1B, FUNCT_ZST1B:
                incoming_element_shift = 3'd0;
            FUNCT_LD1H, FUNCT_ST1H, FUNCT_ZLD1H, FUNCT_ZST1H:
                incoming_element_shift = 3'd1;
            FUNCT_LD1W, FUNCT_ST1W, FUNCT_ZLD1W, FUNCT_ZST1W:
                incoming_element_shift = 3'd2;
            FUNCT_LD1D, FUNCT_ST1D, FUNCT_ZLD1D, FUNCT_ZST1D:
                incoming_element_shift = 3'd3;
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
        if ((incoming_funct == FUNCT_ZLDR) ||
            (incoming_funct == FUNCT_ZSTR)) begin
            incoming_eff_addr =
                i_lsu_rs_base_addr_rn + incoming_zldr_imm_bytes;
        end else if ((incoming_funct == FUNCT_PLDR) ||
                     (incoming_funct == FUNCT_PSTR)) begin
            // One predicate contains VL/8 bits = 8 bytes when VL is 512 bits.
            incoming_eff_addr =
                i_lsu_rs_base_addr_rn + incoming_pldr_imm_bytes;
        end else if (incoming_is_array_vector_mem) begin
            // Architectural LDR/STR: Xn + off4 * (SVL / 8).
            incoming_eff_addr =
                i_lsu_rs_base_addr_rn + incoming_array_vector_imm_bytes;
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
        end else if (!incoming_is_load &&
                    ((incoming_funct == FUNCT_ZST1B) ||
                     (incoming_funct == FUNCT_ZST1H) ||
                     (incoming_funct == FUNCT_ZST1W) ||
                     (incoming_funct == FUNCT_ZST1D) ||
                     (incoming_funct == FUNCT_ZSTR))) begin
            incoming_target = TARGET_ZRF;
        end else if (!incoming_is_load &&
                     (incoming_funct == FUNCT_PSTR)) begin
            incoming_target = TARGET_PRF;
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

    wire incoming_is_predicated_za_load =
        incoming_is_load && (incoming_target == TARGET_ZA) &&
        ((incoming_funct == FUNCT_LD1B) ||
         (incoming_funct == FUNCT_LD1H) ||
         (incoming_funct == FUNCT_LD1W) ||
         (incoming_funct == FUNCT_LD1D) ||
         (incoming_funct == FUNCT_LD1Q));

    wire incoming_is_predicated_zrf_load =
        incoming_is_load && (incoming_target == TARGET_ZRF) &&
        ((incoming_funct == FUNCT_ZLD1B) ||
         (incoming_funct == FUNCT_ZLD1H) ||
         (incoming_funct == FUNCT_ZLD1W) ||
         (incoming_funct == FUNCT_ZLD1D));

    wire incoming_is_predicated_vector_load =
        incoming_is_predicated_za_load || incoming_is_predicated_zrf_load;
    wire incoming_is_unpredicated_zrf_load =
        incoming_is_load && (incoming_target == TARGET_ZRF) &&
        (incoming_funct == FUNCT_ZLDR);
    wire incoming_is_full_vector_load =
        incoming_is_predicated_vector_load ||
        incoming_is_unpredicated_zrf_load;
    wire incoming_is_prf_load =
        incoming_is_load && (incoming_target == TARGET_PRF) &&
        (incoming_funct == FUNCT_PLDR);
    wire incoming_is_predicated_za_store =
        !incoming_is_load && (incoming_target == TARGET_ZA) &&
        ((incoming_funct == FUNCT_ST1B) ||
         (incoming_funct == FUNCT_ST1H) ||
         (incoming_funct == FUNCT_ST1W) ||
         (incoming_funct == FUNCT_ST1D) ||
         (incoming_funct == FUNCT_ST1Q));
    wire incoming_is_za_store =
        !incoming_is_load && (incoming_target == TARGET_ZA) &&
        (incoming_is_predicated_za_store || (incoming_funct == FUNCT_STR));
    wire incoming_is_predicated_zrf_store =
        !incoming_is_load && (incoming_target == TARGET_ZRF) &&
        ((incoming_funct == FUNCT_ZST1B) ||
         (incoming_funct == FUNCT_ZST1H) ||
         (incoming_funct == FUNCT_ZST1W) ||
         (incoming_funct == FUNCT_ZST1D));
    wire incoming_is_zrf_store =
        !incoming_is_load && (incoming_target == TARGET_ZRF) &&
        (incoming_is_predicated_zrf_store || (incoming_funct == FUNCT_ZSTR));
    wire incoming_is_prf_store =
        !incoming_is_load && (incoming_target == TARGET_PRF) &&
        (incoming_funct == FUNCT_PSTR);
    wire incoming_is_register_store =
        incoming_is_zrf_store || incoming_is_prf_store;
    wire incoming_needs_aligned_window =
        incoming_is_full_vector_load || incoming_is_prf_load ||
        incoming_is_za_store || incoming_is_register_store;

    // Build byte activity for one 512-bit LD1 vector. A 256-bit memory beat
    // may be omitted only when every architectural element in that beat is
    // inactive. Partially active beats are still fetched in full.
    always_comb begin
        incoming_ld1_byte_active = 64'hFFFF_FFFF_FFFF_FFFF;
        case (incoming_funct)
            FUNCT_LD1B, FUNCT_ZLD1B:
                incoming_ld1_byte_active = i_lsu_p_mask;
            FUNCT_LD1H, FUNCT_ZLD1H: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    incoming_ld1_byte_active[byte_idx] =
                        i_lsu_p_mask[(byte_idx / 2) * 2];
                end
            end
            FUNCT_LD1W, FUNCT_ZLD1W: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    incoming_ld1_byte_active[byte_idx] =
                        i_lsu_p_mask[(byte_idx / 4) * 4];
                end
            end
            FUNCT_LD1D, FUNCT_ZLD1D: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    incoming_ld1_byte_active[byte_idx] =
                        i_lsu_p_mask[(byte_idx / 8) * 8];
                end
            end
            FUNCT_LD1Q: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    incoming_ld1_byte_active[byte_idx] =
                        i_lsu_p_mask[(byte_idx / 16) * 16];
                end
            end
            default: begin
            end
        endcase
    end

    // ST1 predicate bits describe architectural elements, not bytes. Expand
    // them to one activity bit per byte before mapping the 64-byte ZA slice
    // into aligned 256-bit DBus beats. STR is unpredicated.
    always_comb begin
        incoming_store_byte_active = 64'hFFFF_FFFF_FFFF_FFFF;
        case (incoming_funct)
            FUNCT_ST1B, FUNCT_ZST1B:
                incoming_store_byte_active = i_lsu_p_mask;
            FUNCT_ST1H, FUNCT_ZST1H: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    incoming_store_byte_active[byte_idx] =
                        i_lsu_p_mask[(byte_idx / 2) * 2];
                end
            end
            FUNCT_ST1W, FUNCT_ZST1W: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    incoming_store_byte_active[byte_idx] =
                        i_lsu_p_mask[(byte_idx / 4) * 4];
                end
            end
            FUNCT_ST1D, FUNCT_ZST1D: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    incoming_store_byte_active[byte_idx] =
                        i_lsu_p_mask[(byte_idx / 8) * 8];
                end
            end
            FUNCT_ST1Q: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    incoming_store_byte_active[byte_idx] =
                        i_lsu_p_mask[(byte_idx / 16) * 16];
                end
            end
            FUNCT_PSTR:
                incoming_store_byte_active = 64'h0000_0000_0000_00FF;
            default: begin
            end
        endcase
    end

    always_comb begin
        incoming_beat_enable = 9'd0;
        for (int beat = 0; beat < 9; beat++) begin
            if (beat < (incoming_beat_limit +
                        ((incoming_is_full_vector_load &&
                          (incoming_eff_addr[4:0] != 5'd0)) ? 4'd1 : 4'd0))) begin
                incoming_beat_enable[beat] = 1'b1;
            end
        end

        if (incoming_is_predicated_vector_load) begin
            // Map each active architectural byte into the aligned physical
            // 32-byte DBus beat that contains it. A nonaligned 1V LD1 can
            // therefore require three physical beats instead of two.
            incoming_beat_enable = 9'd0;
            for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                if (incoming_ld1_byte_active[byte_idx]) begin
                    incoming_beat_enable[
                        (byte_idx + incoming_eff_addr[4:0]) >> 5
                    ] = 1'b1;
                end
            end
        end else if (incoming_is_prf_load) begin
            // PLDR returns an 8-byte architectural window. The Matrix DBus
            // accepts aligned 32-byte requests, so an offset above 24 needs
            // the following beat as well.
            incoming_beat_enable = 9'd0;
            incoming_beat_enable[0] = 1'b1;
            if (incoming_eff_addr[4:0] > 5'd24) begin
                incoming_beat_enable[1] = 1'b1;
            end
        end else if (incoming_is_za_store || incoming_is_register_store) begin
            // A nonaligned ZRF/ZA store can span three physical beats; PSTR
            // can span two. Do not request a beat with no active bytes.
            incoming_beat_enable = 9'd0;
            for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                if (incoming_store_byte_active[byte_idx]) begin
                    incoming_beat_enable[
                        (byte_idx + incoming_eff_addr[4:0]) >> 5
                    ] = 1'b1;
                end
            end
        end

        incoming_first_beat = 4'd0;
        for (int beat = 8; beat >= 0; beat--) begin
            if (incoming_beat_enable[beat]) begin
                incoming_first_beat = beat[3:0];
            end
        end
    end

    // Select the next enabled physical beat. Keeping the physical index means
    // a skipped lower beat does not shift upper-beat data into the low buffer.
    always_comb begin
        next_beat_idx   = beat_idx_q;
        later_beat_valid = 1'b0;
        for (int beat = 8; beat >= 0; beat--) begin
            if ((beat > beat_idx_q) && beat_enable_q[beat]) begin
                next_beat_idx    = beat[3:0];
                later_beat_valid = 1'b1;
            end
        end
    end

    // The extra aligned beat exists only to supply bytes that cross the final
    // 32-byte boundary. Remove bytes beyond the architectural load width
    // before forwarding data to ZA or the writeback path.
    always_comb begin
        load_payload_data = 2048'd0;
        case (beat_limit_q)
            4'd1: load_payload_data[255:0]    = load_result_data[255:0];
            4'd2: load_payload_data[511:0]    = load_result_data[511:0];
            4'd4: load_payload_data[1023:0]   = load_result_data[1023:0];
            4'd8: load_payload_data[2047:0]   = load_result_data[2047:0];
            default: load_payload_data[511:0] = load_result_data[511:0];
        endcase
    end

    // Expand the registered ST1 predicate to byte activity. STR is
    // unpredicated because p_mask_q is forced to all ones on dispatch.
    always_comb begin
        current_store_byte_active = 64'hFFFF_FFFF_FFFF_FFFF;
        case (uop_q[UOP_FUNCT_LSB +: 7])
            FUNCT_ST1B, FUNCT_ZST1B:
                current_store_byte_active = p_mask_q;
            FUNCT_ST1H, FUNCT_ZST1H: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    current_store_byte_active[byte_idx] =
                        p_mask_q[(byte_idx / 2) * 2];
                end
            end
            FUNCT_ST1W, FUNCT_ZST1W: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    current_store_byte_active[byte_idx] =
                        p_mask_q[(byte_idx / 4) * 4];
                end
            end
            FUNCT_ST1D, FUNCT_ZST1D: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    current_store_byte_active[byte_idx] =
                        p_mask_q[(byte_idx / 8) * 8];
                end
            end
            FUNCT_ST1Q: begin
                for (int byte_idx = 0; byte_idx < 64; byte_idx++) begin
                    current_store_byte_active[byte_idx] =
                        p_mask_q[(byte_idx / 16) * 16];
                end
            end
            FUNCT_PSTR:
                current_store_byte_active = 64'h0000_0000_0000_00FF;
            default: begin
            end
        endcase
    end

    // Select one physical beat from the aligned 96-byte store window. The
    // leading/trailing lanes introduced by alignment have byte-enable zero.
    always_comb begin
        case (beat_idx_q)
            4'd0: begin
                current_store_beat  = aligned_store_data[255:0];
                current_store_wstrb = aligned_store_byte_active[31:0];
            end
            4'd1: begin
                current_store_beat  = aligned_store_data[511:256];
                current_store_wstrb = aligned_store_byte_active[63:32];
            end
            4'd2: begin
                current_store_beat  = aligned_store_data[767:512];
                current_store_wstrb = aligned_store_byte_active[95:64];
            end
            default: begin
                current_store_beat  = 256'd0;
                current_store_wstrb = 32'd0;
            end
        endcase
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

    // ZA_Array implements Pg/M: mask=0 preserves the old byte. LD1 is Pg/Z,
    // so zero inactive elements here and write the complete 512-bit vector.
    // LDR, stores, and non-ZA paths retain their original data and mask.
    always_comb begin
        za_write_wdata  = operation_data;
        za_write_p_mask = p_mask_q;

        if (is_load_q && (target_q == TARGET_ZA)) begin
            case (uop_q[UOP_FUNCT_LSB +: 7])
                FUNCT_LD1B: begin
                    za_write_p_mask = 64'hFFFF_FFFF_FFFF_FFFF;
                    for (int element_idx = 0; element_idx < 64; element_idx++) begin
                        if (!p_mask_q[element_idx]) begin
                            za_write_wdata[element_idx*8 +: 8] = 8'd0;
                        end
                    end
                end
                FUNCT_LD1H: begin
                    za_write_p_mask = 64'hFFFF_FFFF_FFFF_FFFF;
                    for (int element_idx = 0; element_idx < 32; element_idx++) begin
                        if (!p_mask_q[element_idx*2]) begin
                            za_write_wdata[element_idx*16 +: 16] = 16'd0;
                        end
                    end
                end
                FUNCT_LD1W: begin
                    za_write_p_mask = 64'hFFFF_FFFF_FFFF_FFFF;
                    for (int element_idx = 0; element_idx < 16; element_idx++) begin
                        if (!p_mask_q[element_idx*4]) begin
                            za_write_wdata[element_idx*32 +: 32] = 32'd0;
                        end
                    end
                end
                FUNCT_LD1D: begin
                    za_write_p_mask = 64'hFFFF_FFFF_FFFF_FFFF;
                    for (int element_idx = 0; element_idx < 8; element_idx++) begin
                        if (!p_mask_q[element_idx*8]) begin
                            za_write_wdata[element_idx*64 +: 64] = 64'd0;
                        end
                    end
                end
                FUNCT_LD1Q: begin
                    za_write_p_mask = 64'hFFFF_FFFF_FFFF_FFFF;
                    for (int element_idx = 0; element_idx < 4; element_idx++) begin
                        if (!p_mask_q[element_idx*16]) begin
                            za_write_wdata[element_idx*128 +: 128] = 128'd0;
                        end
                    end
                end
                default: begin
                end
            endcase
        end
    end

    // ZLD1 is Pg/Z: each inactive element is committed as zero to ZRF.
    // ZLDR remains unpredicated and therefore passes operation_data unchanged.
    always_comb begin
        zrf_write_wdata = operation_data;
        if (is_load_q && (target_q == TARGET_ZRF)) begin
            case (uop_q[UOP_FUNCT_LSB +: 7])
                FUNCT_ZLD1B: begin
                    for (int element_idx = 0; element_idx < 64; element_idx++) begin
                        if (!p_mask_q[element_idx]) begin
                            zrf_write_wdata[element_idx*8 +: 8] = 8'd0;
                        end
                    end
                end
                FUNCT_ZLD1H: begin
                    for (int element_idx = 0; element_idx < 32; element_idx++) begin
                        if (!p_mask_q[element_idx*2]) begin
                            zrf_write_wdata[element_idx*16 +: 16] = 16'd0;
                        end
                    end
                end
                FUNCT_ZLD1W: begin
                    for (int element_idx = 0; element_idx < 16; element_idx++) begin
                        if (!p_mask_q[element_idx*4]) begin
                            zrf_write_wdata[element_idx*32 +: 32] = 32'd0;
                        end
                    end
                end
                FUNCT_ZLD1D: begin
                    for (int element_idx = 0; element_idx < 8; element_idx++) begin
                        if (!p_mask_q[element_idx*8]) begin
                            zrf_write_wdata[element_idx*64 +: 64] = 64'd0;
                        end
                    end
                end
                default: begin
                end
            endcase
        end
    end

    always_comb begin
        state_d = state_q;

        o_mem_req_valid = 1'b0;
        o_mem_req_write = !is_load_q;
        o_mem_req_addr  = base_addr_q + {23'd0, beat_idx_q, 5'd0};
        o_mem_req_data  = current_store_beat;
        o_mem_req_wstrb = is_load_q ? 32'hFFFF_FFFF : current_store_wstrb;
        o_mem_req_last  = last_beat;

        o_lsu_arb_wb_valid     = 1'b0;
        o_lsu_arb_wb_rob_idx   = rob_idx_q;
        o_lsu_arb_wb_waddr     = uop_q[UOP_RD_LSB +: 5];
        o_lsu_arb_wb_wdata     = fault_q ? 2048'd0 : zrf_write_wdata;
        o_lsu_arb_wb_we_byte   = fault_q ? 256'd0 : wb_we_byte_next;
        o_lsu_arb_wb_exception = fault_q;
        o_lsu_arb_wb_cause     = fault_q ? fault_cause_q : 32'd0;
        o_lsu_arb_wb_fflags    = 5'd0;

        o_lsu_rob_done_valid   = 1'b0;
        o_lsu_rob_done_rob_idx = rob_idx_q;

        o_lsu_za_valid  = 1'b0;
        o_lsu_za_write  = 1'b0;
        o_lsu_za_uop    = uop_q;
        o_lsu_za_uop[UOP_BASE_SLICE_LSB +: 6] =
            za_base_scalar_q[5:0] + uop_q[UOP_BASE_SLICE_LSB +: 6];
        o_lsu_za_wdata  = za_write_wdata;
        o_lsu_za_p_mask = za_write_p_mask;

        if (i_flush) begin
            state_d = S_IDLE;
        end else begin
            case (state_q)
                S_IDLE: begin
                    if (i_lsu_rs_valid) begin
                        if (incoming_is_load) begin
                            if (|incoming_beat_enable) begin
                                state_d = S_MEM_REQ;
                            end else if (incoming_target == TARGET_ZA) begin
                                // Pg/Z with no active ZA elements still has
                                // to overwrite the destination slice with zero.
                                state_d = S_ZA_WRITE;
                            end else begin
                                // A zero-beat ZRF load commits an all-zero
                                // register through Arb/ROB/Retire.
                                state_d = S_WB_ARB;
                            end
                        end else begin
                            if (|incoming_beat_enable) begin
                                state_d = incoming_is_za_store ?
                                    S_ZA_READ : S_MEM_REQ;
                            end else begin
                                // An all-inactive predicated store performs no
                                // ZA read and no memory access, but still completes.
                                state_d = S_DONE;
                            end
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
            load_byte_offset_q <= 5'd0;
            za_base_scalar_q <= 32'd0;
            data_buf_q    <= 2048'd0;
            load_raw_buf_q <= 2304'd0;
            p_mask_q      <= 64'd0;
            beat_idx_q    <= 4'd0;
            beat_limit_q  <= 4'd1;
            beat_enable_q <= 9'd0;
            is_load_q     <= 1'b0;
            fault_q       <= 1'b0;
            fault_cause_q <= 32'd0;
        end else if (i_flush) begin
            state_q       <= S_IDLE;
            target_q      <= TARGET_ZA;
            uop_q         <= '0;
            rob_idx_q     <= '0;
            base_addr_q   <= 32'd0;
            load_byte_offset_q <= 5'd0;
            za_base_scalar_q <= 32'd0;
            data_buf_q    <= 2048'd0;
            load_raw_buf_q <= 2304'd0;
            p_mask_q      <= 64'd0;
            beat_idx_q    <= 4'd0;
            beat_limit_q  <= 4'd1;
            beat_enable_q <= 9'd0;
            is_load_q     <= 1'b0;
            fault_q       <= 1'b0;
            fault_cause_q <= 32'd0;
        end else begin
            state_q <= state_d;

            if ((state_q == S_IDLE) && i_lsu_rs_valid && o_lsu_rs_ready) begin
                target_q      <= incoming_target;
                uop_q         <= i_lsu_rs_uop;
                rob_idx_q     <= i_lsu_rs_rob_idx;
                // Vector loads and STORE ZA accept architectural byte addresses,
                // while the SCore Matrix DBus bridge accepts aligned beats.
                // Preserve the byte offset for load reassembly/store placement.
                base_addr_q   <= incoming_needs_aligned_window ?
                    {incoming_eff_addr[31:5], 5'b0} : incoming_eff_addr;
                load_byte_offset_q <= incoming_needs_aligned_window ?
                    incoming_eff_addr[4:0] : 5'd0;
                za_base_scalar_q <= i_lsu_rs_za_base_scalar;
                data_buf_q    <= i_lsu_rs_store_data_z;
                load_raw_buf_q <= 2304'd0;
                // LDR/STR array-vector accesses are architecturally
                // unpredicated. LD1/ST1 continue to use the PRF mask.
                p_mask_q      <= incoming_is_array_vector_mem ?
                    64'hFFFF_FFFF_FFFF_FFFF : i_lsu_p_mask;
                beat_idx_q    <= incoming_first_beat;
                beat_limit_q  <= incoming_beat_limit;
                beat_enable_q <= incoming_beat_enable;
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
                beat_idx_q <= next_beat_idx;
            end

            if ((state_q == S_WAIT_RDATA) && mem_resp_fire && !i_mem_fault_valid) begin
                case (beat_idx_q)
                    4'd0: load_raw_buf_q[255:0]       <= i_lsu_data;
                    4'd1: load_raw_buf_q[511:256]     <= i_lsu_data;
                    4'd2: load_raw_buf_q[767:512]     <= i_lsu_data;
                    4'd3: load_raw_buf_q[1023:768]    <= i_lsu_data;
                    4'd4: load_raw_buf_q[1279:1024]   <= i_lsu_data;
                    4'd5: load_raw_buf_q[1535:1280]   <= i_lsu_data;
                    4'd6: load_raw_buf_q[1791:1536]   <= i_lsu_data;
                    4'd7: load_raw_buf_q[2047:1792]   <= i_lsu_data;
                    4'd8: load_raw_buf_q[2303:2048]   <= i_lsu_data;
                    default: load_raw_buf_q[255:0]    <= i_lsu_data;
                endcase

                if (!i_lsu_last) begin
                    beat_idx_q <= next_beat_idx;
                end
            end

            if (wb_fire || done_fire) begin
                beat_idx_q    <= 4'd0;
                beat_enable_q <= 9'd0;
                fault_q       <= 1'b0;
                fault_cause_q <= 32'd0;
            end
        end
    end

endmodule
