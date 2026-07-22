`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

/*
 * 矩阵 ROB 退休单元。
 * SCore retirement 队列不 ready 时，本模块不能弹出本地 ROB，
 * 也不能提前释放 ZA busy、写 MSRF 或产生对外完成/异常事件。
 */
module matrix_backend_retire (
    input  logic          clk,
    input  logic          rstn,
    input  logic          i_flush,
    input  logic          i_kill_flush,        /* SCore 全局 kill。为 1 时屏蔽本地退休副作用和完成事件。 */

    input  logic          i_retire_valid,       /* ROB 头项有效。 */
    input  logic [4:0]    i_retire_rd_addr,     /* 目的 MSRF/ZRF 地址或 ZA 目标编码。 */
    input  logic [1:0]    i_retire_vector_num,  /* 00/01/10/11 = 0/1/2/4 个 512-bit ZRF word。 */
    input  logic [31:0]   i_retire_scalar_data, /* SME LIMM 写 MSRF 的标量数据。 */
    input  logic [2047:0] i_retire_vector_data,
    input  logic [255:0]  i_retire_vector_we_byte, /* SME MOVA tile-to-vector 的 2048-bit 结果窗口。 */
    input  logic [31:0]   i_retire_pc,
    input  logic [31:0]   i_retire_inst,
    input  logic          i_retire_exception,
    input  logic [31:0]   i_retire_cause,
    input  logic [4:0]    i_retire_fflags,
    input  logic          i_retire_is_custom2,
    input  logic          i_retire_writes_msrf,
    input  logic          i_retire_writes_zrf,
    input  logic          i_retire_writes_prf,
    input  logic          i_retire_touches_za,

    input  logic          i_rob2rt_ready,       /* SCore retirement 队列反压。 */
    output logic          o_retire_ready,       /* retire 允许 ROB 弹出头项。 */
    output logic          o_za_commit_valid,    /* 释放 dispatch 中的 ZA busy。 */

    output logic          o_rd_valid,           /* 当前固定为 0，不写 SCore XRF。 */
    output logic [4:0]    o_rd_addr,
    output logic [31:0]   o_rd_data,

    output logic          o_msrf_we,            /* 本地 MSRF 写使能。 */
    output logic [4:0]    o_msrf_waddr,
    output logic [31:0]   o_msrf_wdata,

    output logic          o_zrf_we,             /* 本地 ZRF 当前 word 写使能。 */
    output logic [63:0]   o_zrf_we_byte,
    output logic [4:0]    o_zrf_waddr,
    output logic [511:0]  o_zrf_wdata,

    output logic          o_prf_we,             /* PSET 或 PLDR 写本地 PRF。 */
    output logic [3:0]    o_prf_waddr,
    output logic [63:0]   o_prf_wdata,

    output logic          o_rob2rt_valid,       /* SCore retirement 可见的完成事件。 */
    output logic          o_rob2rt_w_valid,
    output logic [4:0]    o_rob2rt_w_index,
    output logic [127:0]  o_rob2rt_w_data,
    output logic [31:0]   o_rob2rt_uop_pc,

    output logic          o_trap_valid,
    output logic [31:0]   o_trap_cause,
    output logic [31:0]   o_trap_pc,
    output logic [31:0]   o_trap_inst,

    output logic          o_fflags_valid,
    output logic [4:0]    o_fflags_bits
);

    logic         zrf_busy;       /* 多 word ZRF 退休进行中。 */
    logic [1:0]   zrf_idx;        /* 多 word ZRF 退休当前 word 序号。 */
    logic [2:0]   zrf_words;      /* 当前退休指令需要写入的 512-bit ZRF word 数。 */
    logic [511:0] zrf_word_data;
    logic [63:0]  zrf_word_we_byte;  /* 当前拍从 2048-bit 结果中选出的 512-bit 数据。 */

    wire [1:0] zrf_emit_idx = zrf_busy ? zrf_idx : 2'd0;
    wire retire_is_pset =
        i_retire_valid &&
        (i_retire_inst[6:0] == 7'h5B) &&
        (i_retire_inst[31:25] == 7'h3D) &&
        (i_retire_inst[12] == 1'b0) &&
        (i_retire_inst[11:10] == 2'b00);

    function automatic [63:0] pset_pattern(input [3:0] pattern);
        begin
            case (pattern)
                4'h0:    pset_pattern = 64'h0000_0000_0000_0000;
                4'h1:    pset_pattern = 64'hFFFF_FFFF_FFFF_FFFF;
                4'h2:    pset_pattern = 64'h0000_0000_FFFF_FFFF;
                4'h3:    pset_pattern = 64'h5555_5555_5555_5555;
                4'h4:    pset_pattern = 64'h00FF_00FF_00FF_00FF;
                4'h5:    pset_pattern = 64'hA5A5_A5A5_A5A5_A5A5;
                default: pset_pattern = 64'h0000_0000_0000_0000;
            endcase
        end
    endfunction

    /* 与全工程 i_vector_num 规则一致：00=无效，01=1V，10=2V，11=4V。 */
    always_comb begin
        case (i_retire_vector_num)
            2'b00:   zrf_words = 3'd0;
            2'b01:   zrf_words = 3'd1;
            2'b10:   zrf_words = 3'd2;
            2'b11:   zrf_words = 3'd4;
            default: zrf_words = 3'd0;
        endcase
    end

    /* SME MOVA tile-to-vector 的 2048-bit 结果按 512-bit ZRF word 逐拍写入。 */
    always_comb begin
        case (zrf_emit_idx)
            2'd0:    zrf_word_data = i_retire_vector_data[511:0];
            2'd1:    zrf_word_data = i_retire_vector_data[1023:512];
            2'd2:    zrf_word_data = i_retire_vector_data[1535:1024];
            default: zrf_word_data = i_retire_vector_data[2047:1536];
        endcase
    end

    always_comb begin
        case (zrf_emit_idx)
            2'd0:    zrf_word_we_byte = i_retire_vector_we_byte[63:0];
            2'd1:    zrf_word_we_byte = i_retire_vector_we_byte[127:64];
            2'd2:    zrf_word_we_byte = i_retire_vector_we_byte[191:128];
            default: zrf_word_we_byte = i_retire_vector_we_byte[255:192];
        endcase
    end

    wire retire_commit_fire = i_retire_valid && i_rob2rt_ready && !i_kill_flush;
    wire retire_needs_zrf = i_retire_valid &&
                            !i_retire_exception &&
                            i_retire_writes_zrf &&
                            (zrf_words != 3'd0);
    wire retire_zrf_active = retire_commit_fire &&
                             !i_retire_exception &&
                             i_retire_writes_zrf &&
                             (zrf_words != 3'd0);
    wire zrf_last_emit = ({1'b0, zrf_emit_idx} == (zrf_words - 3'd1));
    wire zrf_emit = retire_zrf_active;

    /* ROB 只能在 SCore ready 且所有本地提交副作用完成后弹出。 */
    assign o_retire_ready = retire_commit_fire &&
                            (!retire_needs_zrf || (zrf_emit && zrf_last_emit));

    assign o_trap_valid = i_retire_valid && i_retire_exception && o_retire_ready;
    assign o_trap_cause = i_retire_cause;
    assign o_trap_pc    = i_retire_pc;
    assign o_trap_inst  = i_retire_inst;

    assign o_fflags_bits  = i_retire_fflags;
    assign o_fflags_valid = i_retire_valid &&
                            o_retire_ready &&
                            !i_retire_exception &&
                            (o_fflags_bits != 5'd0);

    assign o_rd_valid = 1'b0;
    assign o_rd_addr  = i_retire_rd_addr;
    assign o_rd_data  = i_retire_scalar_data;

    assign o_msrf_we    = o_retire_ready &&
                          !i_retire_exception &&
                          i_retire_writes_msrf &&
                          (i_retire_rd_addr != 5'd0);
    assign o_msrf_waddr = i_retire_rd_addr;
    assign o_msrf_wdata = i_retire_scalar_data;

    assign o_zrf_we      = zrf_emit;
    assign o_zrf_we_byte = {64{o_zrf_we}} & zrf_word_we_byte;
    assign o_zrf_waddr   = i_retire_rd_addr + {3'd0, zrf_emit_idx};
    assign o_zrf_wdata   = zrf_word_data;

    assign o_prf_we    = o_retire_ready &&
                          !i_retire_exception &&
                          (retire_is_pset || i_retire_writes_prf);
    assign o_prf_waddr = {1'b0, i_retire_rd_addr[2:0]};
    assign o_prf_wdata = retire_is_pset ?
                         pset_pattern(i_retire_scalar_data[3:0]) :
                         i_retire_vector_data[63:0];

    assign o_rob2rt_valid   = i_retire_valid && o_retire_ready;
    assign o_rob2rt_w_valid = i_retire_valid &&
                              o_retire_ready &&
                              !i_retire_exception &&
                              !i_retire_is_custom2 &&
                              i_retire_writes_zrf;
    assign o_rob2rt_w_index = i_retire_rd_addr;
    assign o_rob2rt_w_data  = i_retire_vector_data[127:0];
    assign o_rob2rt_uop_pc  = i_retire_pc;
    assign o_za_commit_valid = i_retire_valid &&
                               o_retire_ready &&
                               i_retire_touches_za;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            zrf_busy <= 1'b0;
            zrf_idx  <= 2'd0;
        end else if (i_flush) begin
            zrf_busy <= 1'b0;
            zrf_idx  <= 2'd0;
        end else if (zrf_emit) begin
            if (zrf_last_emit) begin
                zrf_busy <= 1'b0;
                zrf_idx  <= 2'd0;
            end else begin
                zrf_busy <= 1'b1;
                zrf_idx  <= zrf_emit_idx + 2'd1;
            end
        end
    end

endmodule
