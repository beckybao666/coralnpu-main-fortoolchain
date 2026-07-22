`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// LSU Reservation Station。
// 作用是在 dispatch 和 LSU remap 之间做一个 4-entry 缓冲，并在入队时锁存
// MSRF[Rn] + MSRF[Rm] 得到的访存基地址。这样后续 lim 修改 MSRF 不会影响
// 已发射的 SME LD1/ST1/LDR/STR 地址。
module matrix_lsu_rs (
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  i_flush,

    // Dispatch Interface：来自 matrix_backend_dispatch 的 Custom-2 SME 访存 uop。
    input  wire                  i_disp_valid,
    input  wire [71:0]           i_disp_uop,
    input  wire [3:0]            i_disp_rob_idx,
    output wire                  o_disp_ready,

    // 地址源：矩阵本地 MSRF，不是 SCore 标量寄存器。
    // store_data_z 当前保留；SME STR/ST1 的实际数据由 remap 读 ZA 得到。
    input  wire [31:0]           i_base_addr_rn,
    input  wire [31:0]           i_offset_addr_rm,
    input  wire [2047:0]         i_store_data_z,
    input  wire [63:0]           i_p_mask,

    // Output to LSU Remap / Memory Stage：remap 负责 ZA 读写和 256-bit beat 拆拼。
    output wire                  o_lsu_valid,
    output wire [71:0]           o_lsu_uop,
    output wire [3:0]            o_lsu_rob_idx,
    output wire [31:0]           o_lsu_addr,
    output wire [2047:0]         o_lsu_store_data_z,
    output wire [63:0]           o_lsu_p_mask,
    input  wire                  i_lsu_ready,

    output wire                  o_empty
);

    localparam int DEPTH = 4;
    localparam int PTR_W = $clog2(DEPTH);

    reg [71:0]   uop_q   [0:DEPTH-1];
    reg [3:0]    rob_q   [0:DEPTH-1];
    reg [31:0]   addr_q  [0:DEPTH-1];
    reg [2047:0] store_q [0:DEPTH-1];
    reg [63:0]   p_q     [0:DEPTH-1];

    reg [PTR_W-1:0] wptr;
    reg [PTR_W-1:0] rptr;
    reg [$clog2(DEPTH):0] count;

    // 简单 FIFO 控制。flush 到来时立即视为空，避免异常后旧访存继续出队。
    wire full = (count == DEPTH);
    wire push = i_disp_valid && o_disp_ready;
    wire pop  = o_lsu_valid && i_lsu_ready;

    assign o_disp_ready = !full && !i_flush;
    assign o_lsu_valid  = (count != 0) && !i_flush;
    assign o_empty      = (count == 0) || i_flush;

    assign o_lsu_uop          = uop_q[rptr];
    assign o_lsu_rob_idx      = rob_q[rptr];
    assign o_lsu_addr         = addr_q[rptr];
    assign o_lsu_store_data_z = store_q[rptr];
    assign o_lsu_p_mask       = p_q[rptr];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wptr  <= '0;
            rptr  <= '0;
            count <= '0;
        end else if (i_flush) begin
            wptr  <= '0;
            rptr  <= '0;
            count <= '0;
        end else begin
            if (push) begin
                uop_q[wptr]   <= i_disp_uop;
                rob_q[wptr]   <= i_disp_rob_idx;
                // 文档要求访存地址由矩阵本地 MSRF[Rn] + MSRF[Rm] 形成。
                addr_q[wptr]  <= i_base_addr_rn + i_offset_addr_rm;
                store_q[wptr] <= i_store_data_z;
                p_q[wptr]     <= i_p_mask;
                wptr <= (wptr == DEPTH-1) ? '0 : wptr + 1'b1;
            end

            if (pop) begin
                rptr <= (rptr == DEPTH-1) ? '0 : rptr + 1'b1;
            end

            case ({push, pop})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: count <= count;
            endcase
        end
    end

endmodule
