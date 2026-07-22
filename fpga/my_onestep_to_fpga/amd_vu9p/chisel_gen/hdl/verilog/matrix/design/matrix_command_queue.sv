`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// 参数化同步 FIFO，用于 MatrixFrontEnd 指令缓冲。
// 该队列不理解指令内容；flush 时清空指针和计数，保证异常后旧指令不会进入 backend。
module matrix_command_queue #(
    parameter DEPTH = 4,  // FIFO 深度。
    parameter WIDTH = 32  // 单个 entry 宽度。
)(
    input  logic             clk,       // FIFO 时钟。
    input  logic             rstn,      // 低有效异步复位。
    input  logic             i_flush,   // flush 时清空指针和计数。
    
    input  logic             i_push,    // 入队请求。
    input  logic [WIDTH-1:0] i_data,    // 入队数据。
    output logic             o_full,    // FIFO 满。

    input  logic             i_pop,     // 出队请求。
    output logic [WIDTH-1:0] o_data,    // 队头组合读数据。
    output logic             o_empty    // FIFO 空。
);

    // mem 保存完整命令包，读口为组合读，出队由 i_pop 推进 rptr。
    logic [WIDTH-1:0] mem [0:DEPTH-1];
    logic [$clog2(DEPTH)-1:0] wptr, rptr;
    logic [$clog2(DEPTH):0]   count;

    assign o_full  = (count == DEPTH);
    assign o_empty = (count == 0);
    assign o_data  = mem[rptr];

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            wptr  <= '0;
            rptr  <= '0;
            count <= '0;
        end else if (i_flush) begin
            wptr  <= '0;
            rptr  <= '0;
            count <= '0;
        end else begin
            if (i_push && !o_full) begin
                mem[wptr] <= i_data;
                wptr <= (wptr == DEPTH-1) ? '0 : wptr + 1'b1;
            end
            
            if (i_pop && !o_empty) begin
                rptr <= (rptr == DEPTH-1) ? '0 : rptr + 1'b1;
            end

            // 同拍 push+pop 时队列占用不变。
            case ({i_push && !o_full, i_pop && !o_empty})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: count <= count;
            endcase
        end
    end

endmodule
