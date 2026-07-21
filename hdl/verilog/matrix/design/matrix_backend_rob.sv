`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// 矩阵本地 ROB。
// dispatch 分配条目，compute/LSU/imm 写回完成位，retire 只允许 head 条目按序提交。
// 这里保存的是矩阵指令状态，不是 SCore retirement buffer 本体。
// 端口/信号说明：
// - i_alloc_*：dispatch 接收一条 uop 后写入 ROB 的元信息和目标资源属性。
// - i_wb_*：compute/LSU/imm 完成后按 ROB idx 回填 completed、异常、fflags 和结果数据。
// - o_retire_*：只暴露 head_ptr 条目，retire_ready 后释放，保证矩阵本地精确退休。
// - rob_array：保存 valid/completed/exception/pc/inst/目的资源/结果数据。
// - head_ptr/tail_ptr/count：环形 ROB 指针和占用计数。
module matrix_backend_rob #(
    parameter ROB_DEPTH = 16,              // ROB 条目数。
    parameter ROB_IDX_W = $clog2(ROB_DEPTH)// ROB 索引位宽。
)(
    input  logic                   clk,     // 全局时钟。
    input  logic                   rstn,    // 低有效异步复位。
    input  logic                   i_flush, // 精确异常 flush，清空所有 ROB 条目。

    // Dispatch Interface (Allocate)：每条被 dispatch 接受的矩阵 uop 分配一个 ROB idx。
    input  logic                   i_alloc_valid,      // dispatch 请求分配 ROB 项。
    input  logic [31:0]            i_alloc_pc,         // 分配项记录的指令 PC。
    input  logic [31:0]            i_alloc_inst,       // 分配项记录的原始指令。
    input  logic [4:0]             i_alloc_rd_addr,    // 分配项记录的目的资源编号。
    input  logic [1:0]             i_alloc_vector_num, // 目的向量数，00/01/10/11=0/1/2/4V。
    input  logic                   i_alloc_is_custom2, // 源 opcode 空间记录，便于退休侧区分。
    input  logic                   i_alloc_writes_msrf,// 该项退休时写本地 MSRF。
    input  logic                   i_alloc_writes_zrf, // 该项退休时写本地 ZRF。
    input  logic                   i_alloc_writes_prf, // 该项退休时写本地 PRF。
    input  logic                   i_alloc_touches_za, // 该项退休时释放 ZA busy。
    output logic                   o_alloc_ready,      // ROB 未满，可分配。
    output logic [ROB_IDX_W-1:0]   o_alloc_idx,        // 新分配的 ROB idx。
    output logic                   o_empty,            // ROB 空。

    // Writeback Interface (Complete)：执行完成后按 ROB idx 标记 completed。
    input  logic                   i_wb_valid,       // 完成回填有效。
    input  logic [ROB_IDX_W-1:0]   i_wb_idx,         // 完成回填对应 ROB idx。
    input  logic [31:0]            i_wb_scalar_data, // lim 标量结果。
    input  logic [2047:0]          i_wb_vector_data,
    input  logic [255:0]           i_wb_vector_we_byte, // MOVA/PE 向量结果窗口。
    input  logic                   i_wb_exception,   // 完成回填异常标志。
    input  logic [31:0]            i_wb_cause,       // 完成回填异常 cause。
    input  logic [4:0]             i_wb_fflags,      // 完成回填 fflags。

    // Retire Interface：只暴露 head_ptr 条目，保证矩阵内部按序退休。
    output logic                   o_retire_valid,       // head 条目完成并可退休。
    output logic [4:0]             o_retire_rd_addr,     // head 目的资源编号。
    output logic [1:0]             o_retire_vector_num,  // head 目的向量数。
    output logic [31:0]            o_retire_scalar_data, // head 标量结果。
    output logic [2047:0]          o_retire_vector_data,
    output logic [255:0]           o_retire_vector_we_byte, // head 向量结果。
    output logic [31:0]            o_retire_pc,          // head PC。
    output logic [31:0]            o_retire_inst,        // head 原始指令。
    output logic                   o_retire_exception,   // head 异常标志。
    output logic [31:0]            o_retire_cause,       // head 异常 cause。
    output logic [4:0]             o_retire_fflags,      // head fflags。
    output logic                   o_retire_is_custom2,  // head 源 opcode 空间。
    output logic                   o_retire_writes_msrf, // head 是否写 MSRF。
    output logic                   o_retire_writes_zrf,  // head 是否写 ZRF。
    output logic                   o_retire_writes_prf,  // head 是否写 PRF。
    output logic                   o_retire_touches_za,  // head 是否释放 ZA busy。
    input  logic                   i_retire_ready        // retire 已提交，可弹出 head。
);

    // ROB 条目同时记录提交目的地：
    // writes_msrf 用于 lim；writes_zrf 用于 MOVA tile->vector；touches_za 用于释放 ZA busy。
    typedef struct packed {
        logic         valid;
        logic         completed;
        logic         exception;
        logic [31:0]  cause;
        logic [4:0]   fflags;
        logic [31:0]  pc;
        logic [31:0]  inst;
        logic [4:0]   rd_addr;
        logic [1:0]   vector_num;
        logic         is_custom2;
        logic         writes_msrf;
        logic         writes_zrf;
        logic         writes_prf;
        logic         touches_za;
        logic [31:0]  scalar_data;
        logic [2047:0] vector_data;
        logic [255:0]  vector_we_byte;
    } rob_entry_t;

    rob_entry_t [ROB_DEPTH-1:0] rob_array;

    logic [ROB_IDX_W-1:0] head_ptr;
    logic [ROB_IDX_W-1:0] tail_ptr;
    logic [$clog2(ROB_DEPTH):0] count;

    wire full  = (count == ROB_DEPTH);
    wire empty = (count == 0);

    assign o_alloc_ready = ~full;
    assign o_alloc_idx   = tail_ptr;
    assign o_empty       = empty;

    // Head entry for retirement。只有 head completed 后 retire 才可见。
    wire head_completed = rob_array[head_ptr].completed;
    
    assign o_retire_valid       = !empty && head_completed;
    assign o_retire_rd_addr     = rob_array[head_ptr].rd_addr;
    assign o_retire_vector_num  = rob_array[head_ptr].vector_num;
    assign o_retire_scalar_data = rob_array[head_ptr].scalar_data;
    assign o_retire_vector_data = rob_array[head_ptr].vector_data;
    assign o_retire_vector_we_byte = rob_array[head_ptr].vector_we_byte;
    assign o_retire_pc          = rob_array[head_ptr].pc;
    assign o_retire_inst        = rob_array[head_ptr].inst;
    assign o_retire_exception   = rob_array[head_ptr].exception;
    assign o_retire_cause       = rob_array[head_ptr].cause;
    assign o_retire_fflags      = rob_array[head_ptr].fflags;
    assign o_retire_is_custom2  = rob_array[head_ptr].is_custom2;
    assign o_retire_writes_msrf = rob_array[head_ptr].writes_msrf;
    assign o_retire_writes_zrf  = rob_array[head_ptr].writes_zrf;
    assign o_retire_writes_prf  = rob_array[head_ptr].writes_prf;
    assign o_retire_touches_za  = rob_array[head_ptr].touches_za;

    wire alloc_fire = i_alloc_valid && o_alloc_ready;
    wire retire_fire = o_retire_valid && i_retire_ready;
    // lim/非法指令可能分配 ROB 的同周期就完成，wb_hits_alloc 处理这个旁路。
    wire wb_hits_alloc = alloc_fire && i_wb_valid && (i_wb_idx == tail_ptr);

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            head_ptr <= '0;
            tail_ptr <= '0;
            count    <= '0;
            for (int i = 0; i < ROB_DEPTH; i++) begin
                rob_array[i] <= '0;
            end
        end else if (i_flush) begin
            head_ptr <= '0;
            tail_ptr <= '0;
            count    <= '0;
            for (int i = 0; i < ROB_DEPTH; i++) begin
                rob_array[i] <= '0;
            end
        end else begin
            // 1. Allocate Entry：写入指令元信息和提交属性。
            if (alloc_fire) begin
                rob_array[tail_ptr].valid       <= 1'b1;
                rob_array[tail_ptr].completed   <= wb_hits_alloc;
                rob_array[tail_ptr].exception   <= wb_hits_alloc ? i_wb_exception : 1'b0;
                rob_array[tail_ptr].cause       <= wb_hits_alloc ? i_wb_cause : 32'd0;
                rob_array[tail_ptr].fflags      <= wb_hits_alloc ? i_wb_fflags : 5'd0;
                rob_array[tail_ptr].pc          <= i_alloc_pc;
                rob_array[tail_ptr].inst        <= i_alloc_inst;
                rob_array[tail_ptr].rd_addr     <= i_alloc_rd_addr;
                rob_array[tail_ptr].vector_num  <= i_alloc_vector_num;
                rob_array[tail_ptr].is_custom2  <= i_alloc_is_custom2;
                rob_array[tail_ptr].writes_msrf <= i_alloc_writes_msrf;
                rob_array[tail_ptr].writes_zrf  <= i_alloc_writes_zrf;
                rob_array[tail_ptr].writes_prf  <= i_alloc_writes_prf;
                rob_array[tail_ptr].touches_za  <= i_alloc_touches_za;
                rob_array[tail_ptr].scalar_data <= wb_hits_alloc ? i_wb_scalar_data : 32'd0;
                rob_array[tail_ptr].vector_data <= wb_hits_alloc ? i_wb_vector_data : 2048'd0;
                rob_array[tail_ptr].vector_we_byte <= wb_hits_alloc ? i_wb_vector_we_byte : 256'd0;
                
                tail_ptr <= tail_ptr + 1'b1;
            end

            // 2. Writeback (Complete) Entry：执行结果或异常原因回填到已有条目。
            if (i_wb_valid && !(alloc_fire && (i_wb_idx == tail_ptr)) && rob_array[i_wb_idx].valid) begin
                rob_array[i_wb_idx].completed   <= 1'b1;
                rob_array[i_wb_idx].exception   <= i_wb_exception;
                rob_array[i_wb_idx].cause       <= i_wb_cause;
                rob_array[i_wb_idx].fflags      <= i_wb_fflags;
                rob_array[i_wb_idx].scalar_data <= i_wb_scalar_data;
                rob_array[i_wb_idx].vector_data <= i_wb_vector_data;
                rob_array[i_wb_idx].vector_we_byte <= i_wb_vector_we_byte;
            end

            // 3. Retire Entry：retire 单元确认后释放 head 条目。
            if (retire_fire) begin
                rob_array[head_ptr].valid     <= 1'b0;
                rob_array[head_ptr].completed <= 1'b0;
                head_ptr <= head_ptr + 1'b1;
            end

            // Update Count
            case ({alloc_fire, retire_fire})
                2'b10: count <= count + 1'b1;
                2'b01: count <= count - 1'b1;
                default: count <= count;
            endcase
        end
    end

endmodule
