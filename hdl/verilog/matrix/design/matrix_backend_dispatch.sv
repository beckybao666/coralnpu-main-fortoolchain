`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// Matrix instruction dispatch and local scoreboard.
module matrix_backend_dispatch (
    input  logic         clk,
    input  logic         rstn,
    input  logic         i_flush,

    input  logic         i_uop_valid,
    input  logic [71:0]  i_uop_data,
    input  logic [31:0]  i_inst_pc,
    input  logic [31:0]  i_inst_inst,
    input  logic [2:0]   i_uop_frm,
    output logic         o_decode_ready,

    output logic         o_alloc_valid,
    output logic [31:0]  o_alloc_pc,
    output logic [31:0]  o_alloc_inst,
    output logic [4:0]   o_alloc_rd_addr,
    output logic [1:0]   o_alloc_vector_num,
    output logic         o_alloc_is_custom2,
    output logic         o_alloc_writes_msrf,
    output logic         o_alloc_writes_zrf,
    output logic         o_alloc_writes_prf,
    output logic         o_alloc_touches_za,
    input  logic         i_alloc_ready,
    input  logic [3:0]   i_alloc_idx,

    output logic         o_comp_valid,
    output logic [71:0]  o_comp_uop_data,
    output logic [2:0]   o_comp_frm,
    output logic [3:0]   o_comp_rob_idx,
    output logic [7:0]   o_comp_src_z_ready,
    output logic [31:0]  o_comp_src_z_rob_idx,
    output logic [39:0]  o_comp_src_z_reg_idx,
    input  logic         i_comp_ready,

    output logic         o_lsu_valid,
    output logic [71:0]  o_lsu_uop_data,
    output logic [3:0]   o_lsu_rob_idx,
    input  logic         i_lsu_ready,

    input  logic         i_imm_ready,
    input  logic         i_msrf_commit_valid,
    input  logic [4:0]   i_msrf_commit_addr,
    input  logic         i_zrf_commit_valid,
    input  logic [4:0]   i_zrf_commit_addr,
    input  logic         i_prf_commit_valid,
    input  logic [2:0]   i_prf_commit_addr,
    input  logic         i_retire_commit_valid,
    input  logic         i_za_commit_valid,
    output logic         o_imm_wb_valid,
    output logic [3:0]   o_imm_wb_rob_idx,
    output logic [31:0]  o_imm_wb_data,
    output logic         o_imm_wb_exception,
    output logic [31:0]  o_imm_wb_cause
);

    logic [31:0] msrf_busy;
    logic [31:0] zrf_busy;
    logic [7:0]  prf_busy;
    logic [7:0]  za_busy;
    logic [3:0]  zrf_producer_rob [0:31];

    localparam [6:0]  FUNCT_ILLEGAL = 7'h7F;
    localparam [31:0] CAUSE_ILLEGAL_INSTRUCTION = 32'd2;

    wire        uop_inst_type  = i_uop_data[63];
    wire [4:0]  uop_rs1        = i_uop_data[62:58];
    wire [4:0]  uop_rs2        = i_uop_data[57:53];
    wire [4:0]  uop_rd         = i_uop_data[52:48];
    wire [4:0]  uop_rs3        = i_uop_data[47:43];
    wire [6:0]  uop_funct      = i_uop_data[70:64];
    wire [11:0] uop_imm        = i_uop_data[22:11];
    wire        uop_aux        = i_uop_data[10];
    wire [1:0]  uop_vector_num = i_uop_data[36:35];
    wire [2:0]  uop_pm         = i_uop_data[9:7];
    wire [2:0]  uop_pn         = i_uop_data[6:4];

    wire is_illegal = uop_funct == FUNCT_ILLEGAL;
    wire is_lim     = uop_inst_type && (uop_funct == 7'h3C);
    wire is_pset    = uop_inst_type && (uop_funct == 7'h3D);
    wire is_xzerot  = uop_inst_type && (uop_funct == 7'h3B);
    wire is_lsu     = uop_inst_type && !is_lim && !is_pset && !is_xzerot && !is_illegal;
    wire is_compute = (!uop_inst_type || is_xzerot) && !is_illegal;

    wire is_valid_custom1 = !uop_inst_type && !is_illegal;
    // Single-register MOVA uses only Pm/Pg. Four-register MOVA is
    // unpredicated. Neither form has an architectural Pn dependency.
    wire is_mova_4v =
        is_valid_custom1 &&
        (uop_funct >= 7'h31) && (uop_funct <= 7'h3A);
    wire is_mova =
        is_valid_custom1 &&
        (((uop_funct >= 7'h13) && (uop_funct <= 7'h1C)) ||
         is_mova_4v);
    wire is_load          = is_lsu && i_uop_data[37];
    wire is_store         = is_lsu && !i_uop_data[37];
    wire is_zld1          = is_load &&
                            (uop_funct >= 7'h0D) && (uop_funct <= 7'h10);
    wire is_zrf_load      = is_load &&
                             (is_zld1 || (uop_funct == 7'h11));
    wire is_prf_load      = is_load && (uop_funct == 7'h12);
    wire is_predicated_zrf_store = is_store &&
                                    (uop_funct >= 7'h13) &&
                                    (uop_funct <= 7'h16);
    wire is_zrf_store     = is_store &&
                             (is_predicated_zrf_store ||
                              (uop_funct == 7'h17));
    wire is_prf_store     = is_store && (uop_funct == 7'h18);
    wire is_za_mem        = is_lsu && !is_zrf_load && !is_prf_load &&
                            !is_zrf_store && !is_prf_store;

    wire compute_writes_zrf =
        !uop_inst_type && ((uop_funct == 7'h13) || (uop_funct == 7'h14) ||
                           (uop_funct == 7'h15) || (uop_funct == 7'h16) ||
                           (uop_funct == 7'h17) ||
                           (uop_funct == 7'h31) || (uop_funct == 7'h32) ||
                           (uop_funct == 7'h33) || (uop_funct == 7'h34) ||
                           (uop_funct == 7'h39));
    wire compute_writes_za =
        is_xzerot || (is_valid_custom1 && !compute_writes_zrf);
    wire compute_reads_za = compute_writes_zrf;
    wire writes_za        = compute_writes_za || (is_za_mem && is_load);
    wire reads_za         = compute_reads_za || (is_za_mem && is_store);
    wire writes_zrf       = compute_writes_zrf || is_zrf_load;
    wire writes_prf       = is_prf_load;

    wire compute_reads_zrf_rs1 = is_valid_custom1 && !compute_writes_zrf;
    wire compute_reads_zrf_rs2 =
        is_valid_custom1 &&
        (((uop_funct >= 7'h03) && (uop_funct <= 7'h12)) ||
         ((uop_funct >= 7'h1D) && (uop_funct <= 7'h30)));

    logic [2:0]  vector_reg_count_dec;
    logic [31:0] zrf_write_mask;
    logic [31:0] zrf_rs1_read_mask;
    logic [31:0] zrf_rs2_read_mask;

    always_comb begin
        case (uop_vector_num)
            2'b00:   vector_reg_count_dec = 3'd0;
            2'b01:   vector_reg_count_dec = 3'd1;
            2'b10:   vector_reg_count_dec = 3'd2;
            2'b11:   vector_reg_count_dec = 3'd4;
            default: vector_reg_count_dec = 3'd0;
        endcase
    end

    always_comb begin
        zrf_write_mask    = 32'd0;
        zrf_rs1_read_mask = 32'd0;
        zrf_rs2_read_mask = 32'd0;
        for (int i = 0; i < 4; i++) begin
            logic [5:0] wr_idx;
            logic [5:0] rs1_idx;
            logic [5:0] rs2_idx;
            wr_idx  = {1'b0, uop_rd}  + i[5:0];
            rs1_idx = {1'b0, uop_rs1} + i[5:0];
            rs2_idx = {1'b0, uop_rs2} + i[5:0];

            if (writes_zrf && (i < vector_reg_count_dec) && (wr_idx < 6'd32)) begin
                zrf_write_mask[wr_idx[4:0]] = 1'b1;
            end
            if (compute_reads_zrf_rs1 && (i < vector_reg_count_dec) && (rs1_idx < 6'd32)) begin
                zrf_rs1_read_mask[rs1_idx[4:0]] = 1'b1;
            end
            if (compute_reads_zrf_rs2 && (i < vector_reg_count_dec) && (rs2_idx < 6'd32)) begin
                zrf_rs2_read_mask[rs2_idx[4:0]] = 1'b1;
            end
        end
    end

    wire [31:0] zrf_commit_mask =
        i_zrf_commit_valid ? (32'h0000_0001 << i_zrf_commit_addr) : 32'd0;
    wire [7:0] prf_commit_mask =
        i_prf_commit_valid ? (8'h01 << i_prf_commit_addr) : 8'd0;
    wire reads_msrf_addr_operands = is_lsu;
    // LD1/ST1/LDR/STR use uop_rs3 as the Matrix-local Ws/Wv ZA index.
    // Wait for an older MLIM producer to retire before sampling that MSRF value.
    wire za_mem_reads_msrf_scalar =
        is_lsu && (uop_funct >= 7'h01) && (uop_funct <= 7'h0C);
    wire reads_msrf_scalar_operand =
        (is_compute && !is_xzerot) || za_mem_reads_msrf_scalar;
    wire msrf_raw_hazard =
        (reads_msrf_addr_operands &&
         ((uop_rs1 != 5'd0 && msrf_busy[uop_rs1]) ||
          (uop_rs2 != 5'd0 && msrf_busy[uop_rs2]))) ||
        (reads_msrf_scalar_operand &&
         (uop_rs3 != 5'd0 && msrf_busy[uop_rs3]));
    wire zrf_waw_hazard = (zrf_write_mask & zrf_busy) != 32'd0;
    // Register stores snapshot their source at dispatch and do not snoop the
    // writeback bus in LSU_RS, so the producer must retire before dispatch.
    wire zrf_store_raw_hazard = is_zrf_store && zrf_busy[uop_rd];
    wire prf_raw_hazard =
        (is_valid_custom1 && !is_mova_4v && prf_busy[uop_pm]) ||
        (is_valid_custom1 && !is_mova && prf_busy[uop_pn]) ||
        ((is_za_mem || is_zld1 || is_predicated_zrf_store || is_prf_store) &&
         prf_busy[uop_pm]);
    wire prf_waw_hazard = (is_pset || writes_prf) && prf_busy[uop_rd[2:0]];
    wire za_hazard = (writes_za || reads_za) && za_busy != 8'd0;

    wire route_ready = is_lsu ? i_lsu_ready :
                       is_compute ? i_comp_ready :
                       (is_lim || is_pset || is_illegal) ? i_imm_ready : 1'b0;
    wire can_dispatch = !i_flush && i_alloc_ready && route_ready &&
                        !msrf_raw_hazard && !zrf_waw_hazard &&
                        !zrf_store_raw_hazard &&
                        !prf_raw_hazard && !prf_waw_hazard && !za_hazard;
    wire dispatch_fire = i_uop_valid && can_dispatch;
    wire [31:0] zrf_dispatch_set_mask = (dispatch_fire && writes_zrf) ? zrf_write_mask : 32'd0;
    wire [7:0] prf_dispatch_set_mask =
        (dispatch_fire && (is_pset || writes_prf)) ?
        (8'h01 << uop_rd[2:0]) : 8'd0;

    assign o_decode_ready = can_dispatch;

    assign o_alloc_valid       = dispatch_fire;
    assign o_alloc_pc          = i_inst_pc;
    assign o_alloc_inst        = i_inst_inst;
    assign o_alloc_rd_addr     = uop_rd;
    assign o_alloc_vector_num  = uop_vector_num;
    assign o_alloc_is_custom2  = uop_inst_type;
    assign o_alloc_writes_msrf = is_lim;
    assign o_alloc_writes_zrf  = writes_zrf;
    assign o_alloc_writes_prf  = writes_prf;
    assign o_alloc_touches_za  = writes_za || reads_za;

    assign o_comp_valid    = dispatch_fire && is_compute;
    assign o_comp_uop_data = i_uop_data;
    assign o_comp_frm      = i_uop_frm;
    assign o_comp_rob_idx  = i_alloc_idx;

    always_comb begin
        o_comp_src_z_ready   = 8'hFF;
        o_comp_src_z_rob_idx = 32'd0;
        o_comp_src_z_reg_idx = 40'd0;

        for (int i = 0; i < 4; i++) begin
            logic [5:0] rs1_idx;
            logic [5:0] rs2_idx;

            rs1_idx = {1'b0, uop_rs1} + i[5:0];
            rs2_idx = {1'b0, uop_rs2} + i[5:0];

            if (compute_reads_zrf_rs1 && (i < vector_reg_count_dec) && (rs1_idx < 6'd32)) begin
                o_comp_src_z_ready[i] = !zrf_busy[rs1_idx[4:0]];
                o_comp_src_z_rob_idx[i*4 +: 4] = zrf_producer_rob[rs1_idx[4:0]];
                o_comp_src_z_reg_idx[i*5 +: 5] = rs1_idx[4:0];
            end

            if (compute_reads_zrf_rs2 && (i < vector_reg_count_dec) && (rs2_idx < 6'd32)) begin
                o_comp_src_z_ready[i + 4] = !zrf_busy[rs2_idx[4:0]];
                o_comp_src_z_rob_idx[(i + 4)*4 +: 4] = zrf_producer_rob[rs2_idx[4:0]];
                o_comp_src_z_reg_idx[(i + 4)*5 +: 5] = rs2_idx[4:0];
            end
        end
    end

    assign o_lsu_valid    = dispatch_fire && is_lsu;
    assign o_lsu_uop_data = i_uop_data;
    assign o_lsu_rob_idx  = i_alloc_idx;

    assign o_imm_wb_valid     = dispatch_fire && (is_lim || is_pset || is_illegal);
    assign o_imm_wb_rob_idx   = i_alloc_idx;
    assign o_imm_wb_data      = is_lim  ? (uop_aux ? {uop_imm, 12'd0} : {20'd0, uop_imm}) :
                                is_pset ? {28'd0, uop_imm[3:0]} :
                                          32'd0;
    assign o_imm_wb_exception = is_illegal;
    assign o_imm_wb_cause     = is_illegal ? CAUSE_ILLEGAL_INSTRUCTION : 32'd0;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            msrf_busy <= 32'd0;
            zrf_busy  <= 32'd0;
            prf_busy  <= 8'd0;
            za_busy   <= 8'd0;
            for (int i = 0; i < 32; i++) begin
                zrf_producer_rob[i] <= 4'd0;
            end
        end else if (i_flush) begin
            msrf_busy <= 32'd0;
            zrf_busy  <= 32'd0;
            prf_busy  <= 8'd0;
            za_busy   <= 8'd0;
            for (int i = 0; i < 32; i++) begin
                zrf_producer_rob[i] <= 4'd0;
            end
        end else begin
            if (i_msrf_commit_valid && (i_msrf_commit_addr != 5'd0)) begin
                msrf_busy[i_msrf_commit_addr] <= 1'b0;
            end
            zrf_busy <= (zrf_busy & ~zrf_commit_mask) | zrf_dispatch_set_mask;
            prf_busy <= (prf_busy & ~prf_commit_mask) | prf_dispatch_set_mask;
            if (i_za_commit_valid) begin
                za_busy <= 8'd0;
            end
            if (dispatch_fire && is_lim && (uop_rd != 5'd0)) begin
                msrf_busy[uop_rd] <= 1'b1;
            end
            if (dispatch_fire && (writes_za || reads_za)) begin
                za_busy <= 8'hFF;
            end
            if (dispatch_fire && writes_zrf) begin
                for (int i = 0; i < 4; i++) begin
                    logic [5:0] dst_idx;
                    dst_idx = {1'b0, uop_rd} + i[5:0];
                    if ((i < vector_reg_count_dec) && (dst_idx < 6'd32)) begin
                        zrf_producer_rob[dst_idx[4:0]] <= i_alloc_idx;
                    end
                end
            end
        end
    end

endmodule
