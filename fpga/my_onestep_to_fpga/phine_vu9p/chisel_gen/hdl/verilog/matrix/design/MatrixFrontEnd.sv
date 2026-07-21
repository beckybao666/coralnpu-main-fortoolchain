`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// 矩阵前端。
// 只负责把 SCore dispatch 发来的指令缓存到小 FIFO，并在 backend 准备好时出队。
// 语义译码、寄存器相关性、异常处理均在 backend 内完成。
module MatrixFrontEnd (
    input  logic         clk,
    input  logic         rstn,

    // Interface with Dispatch：SCore 看到的 ready 来自本 FIFO 是否有空间。
    input  logic         i_inst_valid,
    input  logic [31:0]  i_inst_pc,
    input  logic [31:0]  i_inst_inst,
    input  logic [2:0]   i_frm,
    output logic         o_inst_ready,
    input  logic         i_flush,

    // Interface with Backend：backend_ready 拉高时弹出当前队头指令。
    input  logic         i_backend_ready,
    output logic         o_valid,
    output logic [31:0]  o_pc,
    output logic [31:0]  o_inst,
    output logic [2:0]   o_frm,
    output logic         o_idle
);

    // -------------------------------------------------------------------------
    // Command Queue Instantiation (Decoupling Buffer)
    // FIFO 宽度 67 = pc[31:0] + inst[31:0] + frm[2:0]。
    // flush 到来时立即停止 valid/ready，并由 queue 清空所有旧指令。
    // -------------------------------------------------------------------------
    logic q_full, q_empty;
    
    assign o_inst_ready = ~q_full && !i_flush;
    assign o_valid      = ~q_empty && !i_flush;
    assign o_idle       = q_empty;

    matrix_command_queue #(
        .DEPTH(4),  // 前端最多缓存 4 条矩阵指令。
        .WIDTH(67)  // pc[31:0] + inst[31:0] + frm[2:0]。
    ) u_cmd_q (
        .clk      (clk),      // FIFO 时钟。
        .rstn     (rstn),     // FIFO 低有效复位。
        .i_flush  (i_flush),  // 精确异常时清空 FIFO。
        
        // Push
        .i_push   (i_inst_valid & ~q_full & !i_flush), // SCore 指令握手成功时入队。
        .i_data   ({i_inst_pc, i_inst_inst, i_frm}),   // 入队命令包。
        .o_full   (q_full),                            // FIFO 满，反压 SCore。

        // Pop only when backend accepts the current command.
        .i_pop    (~q_empty & i_backend_ready), // backend 接收队头时出队。
        .o_data   ({o_pc, o_inst, o_frm}),      // 出队命令包。
        .o_empty  (q_empty)                     // FIFO 空闲。
    );

endmodule
