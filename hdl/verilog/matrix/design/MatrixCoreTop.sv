`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

/*
 * 矩阵核 RTL 顶层。
 * 内部自带 MSRF，Rn/Rm/Rs 等矩阵标量操作数都在矩阵核内读取，
 * 不能从 SCore 的 XRF 标量寄存器文件取数。
 */
module MatrixCoreTop (
    input  logic         clk,
    input  logic         rstn,
    input  logic         i_global_flush,  /* SCore 全局退休级 flush/kill，清空矩阵核内未全局提交的年轻指令。 */

    input  logic [6:0]   i_vstart,        /* CSR vstart，当前预留。 */
    input  logic [2:0]   i_frm,           /* CSR frm，供 PE 浮点舍入模式使用。 */

    input  logic         i_inst_valid,    /* 来自 SCore dispatch 的矩阵扩展指令有效。 */
    input  logic [31:0]  i_inst_pc,       /* 指令 PC，异常/退休回传使用。 */
    input  logic [31:0]  i_inst_inst,     /* 32-bit SME 映射指令机器码。 */
    output logic         o_inst_ready,    /* 前端 FIFO 可接收新指令。 */

    output logic         o_mem_req_valid, /* 发往 SCore DBus/LSU 的请求有效。 */
    output logic         o_mem_req_write, /* 0=load，1=store。 */
    output logic [31:0]  o_mem_req_addr,  /* MSRF[Rn]+MSRF[Rm] 形成的物理地址。 */
    output logic [255:0] o_mem_req_data,  /* store 的 256-bit 当前 beat。 */
    output logic [31:0]  o_mem_req_wstrb, /* store byte strobe。 */
    output logic         o_mem_req_last,  /* 当前请求是否为多拍事务最后一拍。 */
    input  logic         i_mem_req_ready, /* 外部 LSU 接收当前请求。 */
    input  logic         i_lsu_valid,     /* 外部 LSU 返回 load beat 有效。 */
    input  logic [255:0] i_lsu_data,      /* 外部 LSU 返回 256-bit load beat。 */
    input  logic         i_lsu_last,      /* 外部 LSU 返回多拍 load 最后一拍。 */
    input  logic         i_mem_fault_valid,
    input  logic [31:0]  i_mem_fault_cause,

    output logic         o_rd_valid,      /* 兼容旧外壳的标量写回 valid，当前无效。 */
    output logic [4:0]   o_rd_addr,
    output logic [31:0]  o_rd_data,

    output logic         o_rob2rt_valid,  /* 矩阵 ROB 头项完成，可进入 SCore retirement。 */
    output logic         o_rob2rt_w_valid,/* SME MOVA tile-to-vector 的向量结果有效。 */
    output logic [4:0]   o_rob2rt_w_index,
    output logic [127:0] o_rob2rt_w_data,
    output logic [31:0]  o_rob2rt_uop_pc,
    input  logic         i_rob2rt_ready,  /* SCore retirement 队列反压。 */

    output logic         o_trap_valid,
    output logic [31:0]  o_trap_cause,
    output logic [31:0]  o_trap_pc,
    output logic [31:0]  o_trap_inst,
    output logic         o_idle,
    output logic         o_fflags_valid,
    output logic [4:0]   o_fflags_bits
);

    logic        frontend_ready;
    logic        frontend_valid;
    logic        backend_ready;
    logic        backend_flush;
    logic        frontend_idle;
    logic        backend_idle;
    logic [31:0] frontend_pc;
    logic [31:0] frontend_inst;
    logic [2:0]  frontend_frm;

    assign o_inst_ready = frontend_ready;

    /* 前端只做指令缓冲和 flush 清空，不做矩阵语义译码。 */
    MatrixFrontEnd u_frontend (
        .clk             (clk),
        .rstn            (rstn),
        .i_inst_valid    (i_inst_valid),
        .i_inst_pc       (i_inst_pc),
        .i_inst_inst     (i_inst_inst),
        .i_frm           (i_frm),
        .o_inst_ready    (frontend_ready),
        .i_flush         (backend_flush),
        .i_backend_ready (backend_ready),
        .o_valid         (frontend_valid),
        .o_pc            (frontend_pc),
        .o_inst          (frontend_inst),
        .o_frm           (frontend_frm),
        .o_idle          (frontend_idle)
    );

    /* backend 拥有本地 MSRF/ZRF/PRF/ZA、ROB、LSU remap 和 PE/ZA 访问仲裁。 */
    matrix_backend_lsu_v2_top u_backend (
        .clk               (clk),
        .rstn              (rstn),
        .i_inst_valid      (frontend_valid),
        .i_inst_pc         (frontend_pc),
        .i_inst_inst       (frontend_inst),
        .i_inst_frm        (frontend_frm),
        .i_global_flush    (i_global_flush),
        .o_inst_ready      (backend_ready),
        .o_flush           (backend_flush),

        .o_mem_req_valid   (o_mem_req_valid),
        .o_mem_req_write   (o_mem_req_write),
        .o_mem_req_addr    (o_mem_req_addr),
        .o_mem_req_data    (o_mem_req_data),
        .o_mem_req_wstrb   (o_mem_req_wstrb),
        .o_mem_req_last    (o_mem_req_last),
        .i_mem_req_ready   (i_mem_req_ready),
        .i_lsu_valid       (i_lsu_valid),
        .i_lsu_data        (i_lsu_data),
        .i_lsu_last        (i_lsu_last),
        .i_mem_fault_valid (i_mem_fault_valid),
        .i_mem_fault_cause (i_mem_fault_cause),

        .o_rd_valid        (o_rd_valid),
        .o_rd_addr         (o_rd_addr),
        .o_rd_data         (o_rd_data),

        .o_rob2rt_valid    (o_rob2rt_valid),
        .o_rob2rt_w_valid  (o_rob2rt_w_valid),
        .o_rob2rt_w_index  (o_rob2rt_w_index),
        .o_rob2rt_w_data   (o_rob2rt_w_data),
        .o_rob2rt_uop_pc   (o_rob2rt_uop_pc),
        .i_rob2rt_ready    (i_rob2rt_ready),

        .o_trap_valid      (o_trap_valid),
        .o_trap_cause      (o_trap_cause),
        .o_trap_pc         (o_trap_pc),
        .o_trap_inst       (o_trap_inst),
        .o_idle            (backend_idle),
        .o_fflags_valid    (o_fflags_valid),
        .o_fflags_bits     (o_fflags_bits)
    );

    assign o_idle = frontend_idle && backend_idle;

endmodule
