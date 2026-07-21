`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// Compute Reservation Station。
// 保存已经通过 dispatch 的 compute/SME MOVA/SME ZERO uop，等待所有 ZRF 源操作数就绪后
// 再发给 matrix_backend_compute_unit。PRF/MSRF 读值在入队时锁存，ZRF 未就绪源
// 通过 arb 写回总线或 ZRF retire 写口旁路唤醒。
module matrix_compute_rs (
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  i_flush,

    // Dispatch Interface：src_z_ready/rob_idx/reg_idx 来自 dispatch scoreboard。
    input  wire                  i_disp_valid,
    input  wire [71:0]           i_disp_uop,
    input  wire [2:0]            i_disp_frm,
    input  wire [3:0]            i_disp_rob_idx,
    input  wire [7:0]            i_src_z_ready,
    input  wire [31:0]           i_src_z_rob_idx,
    input  wire [39:0]           i_src_z_reg_idx,
    output wire                  o_disp_ready,

    // Operand Read Results (from local wrappers)。
    // i_msrf_rdata 是矩阵本地 MSRF[Rs/Rv]，不是 SCore XRF。
    input  wire [1023:0]         i_z_rdata0,
    input  wire [1023:0]         i_z_rdata1,
    input  wire [1023:0]         i_z_rdata2,
    input  wire [1023:0]         i_z_rdata3,
    input  wire [63:0]           i_p_rdata_a,
    input  wire [63:0]           i_p_rdata_b,
    input  wire [31:0]           i_msrf_rdata,

    // Physical writeback bus snoop。
    // 未就绪 ZRF 源可以从执行写回总线直接抓取 producer 结果，减少等待退休的气泡。
    input  wire                  i_wb_valid,
    input  wire [3:0]            i_wb_rob_idx,
    input  wire [4:0]            i_wb_waddr,
    input  wire [2047:0]         i_wb_data,
    input  wire [255:0]          i_wb_we_byte,
    input  wire                  i_zrf_retire_valid,
    input  wire [4:0]            i_zrf_retire_waddr,
    input  wire [511:0]          i_zrf_retire_wdata,
    input  wire [63:0]           i_zrf_retire_we_byte,

    // Output to PE Array / Compute Execution：队头所有源就绪且执行单元 ready 后出队。
    output wire                  o_ex_valid,
    output wire [71:0]           o_ex_uop,
    output wire [2:0]            o_ex_frm,
    output wire [3:0]            o_ex_rob_idx,
    output wire [1023:0]         o_ex_src_z0,
    output wire [1023:0]         o_ex_src_z1,
    output wire [1023:0]         o_ex_src_z2,
    output wire [1023:0]         o_ex_src_z3,
    output wire [63:0]           o_ex_src_pa,
    output wire [63:0]           o_ex_src_pb,
    output wire [31:0]           o_ex_src_scalar,
    input  wire                  i_ex_ready,

    output wire                  o_empty
);

    localparam int DEPTH = 4;
    localparam int PTR_W = $clog2(DEPTH);

    reg [71:0]   uop_q [0:DEPTH-1];
    reg [2:0]    frm_q [0:DEPTH-1];
    reg [3:0]    rob_q [0:DEPTH-1];
    reg [4095:0] src_z_q [0:DEPTH-1];
    reg [7:0]    src_ready_q [0:DEPTH-1];
    reg [31:0]   src_rob_q [0:DEPTH-1];
    reg [39:0]   src_reg_q [0:DEPTH-1];
    reg [63:0]   pa_q  [0:DEPTH-1];
    reg [63:0]   pb_q  [0:DEPTH-1];
    reg [31:0]   sc_q  [0:DEPTH-1];

    reg [PTR_W-1:0] wptr;
    reg [PTR_W-1:0] rptr;
    reg [$clog2(DEPTH):0] count;

    wire full = (count == DEPTH);
    wire push = i_disp_valid && o_disp_ready;
    wire head_ready = (count != 0) && (&src_ready_q[rptr]);
    wire pop  = o_ex_valid && i_ex_ready;

    assign o_disp_ready = !full && !i_flush;
    assign o_ex_valid   = head_ready && !i_flush;
    assign o_empty      = (count == 0) || i_flush;

    assign o_ex_uop        = uop_q[rptr];
    assign o_ex_frm        = frm_q[rptr];
    assign o_ex_rob_idx    = rob_q[rptr];
    assign o_ex_src_z0     = src_z_q[rptr][1023:0];
    assign o_ex_src_z1     = src_z_q[rptr][2047:1024];
    assign o_ex_src_z2     = src_z_q[rptr][3071:2048];
    assign o_ex_src_z3     = src_z_q[rptr][4095:3072];
    assign o_ex_src_pa     = pa_q[rptr];
    assign o_ex_src_pb     = pb_q[rptr];
    assign o_ex_src_scalar = sc_q[rptr];

    function automatic [511:0] merge_zrf_word;
        input [511:0] old_word;
        input [511:0] wb_word;
        input [63:0]  byte_mask;
        integer b;
        begin
            merge_zrf_word = old_word;
            for (b = 0; b < 64; b = b + 1) begin
                if (byte_mask[b]) begin
                    merge_zrf_word[b*8 +: 8] = wb_word[b*8 +: 8];
                end
            end
        end
    endfunction

    // 写回旁路规则：
    // - 执行写回总线一次携带最多 4 个连续 512-bit ZRF word，按 producer ROB idx 和寄存器范围命中。
    // - 退休写口一次只写 1 个 512-bit ZRF word，按物理 ZRF 地址精确命中。
    // 下方 always_ff 中逐项展开比较和 2048-bit word 选择，避免在集成层使用 helper 子程序语法。

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            wptr  <= '0;
            rptr  <= '0;
            count <= '0;
            for (int d = 0; d < DEPTH; d++) begin
                src_z_q[d]     <= 4096'd0;
                src_ready_q[d] <= 8'hFF;
                src_rob_q[d]   <= 32'd0;
                src_reg_q[d]   <= 40'd0;
            end
        end else if (i_flush) begin
            wptr  <= '0;
            rptr  <= '0;
            count <= '0;
            for (int d = 0; d < DEPTH; d++) begin
                src_z_q[d]     <= 4096'd0;
                src_ready_q[d] <= 8'hFF;
                src_rob_q[d]   <= 32'd0;
                src_reg_q[d]   <= 40'd0;
            end
        end else begin
            for (int d = 0; d < DEPTH; d++) begin
                for (int s = 0; s < 8; s++) begin
                    logic [4:0]   src_reg;
                    logic [3:0]   src_prod_rob;
                    logic [5:0]   src_ext;
                    logic [5:0]   wb_base_ext;
                    logic [5:0]   wb_delta;
                    logic         hit_exec_wb;
                    logic         hit_retire_wb;
                    logic [511:0] exec_wb_word;
                    logic [63:0]  exec_wb_byte_mask;

                    src_reg       = src_reg_q[d][s*5 +: 5];
                    src_prod_rob  = src_rob_q[d][s*4 +: 4];
                    src_ext       = {1'b0, src_reg};
                    wb_base_ext   = {1'b0, i_wb_waddr};
                    wb_delta      = src_ext - wb_base_ext;
                    hit_exec_wb   = i_wb_valid &&
                                    (src_prod_rob == i_wb_rob_idx) &&
                                    (src_ext >= wb_base_ext) &&
                                    (src_ext < (wb_base_ext + 6'd4));
                    hit_retire_wb = i_zrf_retire_valid && (src_reg == i_zrf_retire_waddr);
                    case (wb_delta[1:0])
                        2'd0: begin
                            exec_wb_word = i_wb_data[511:0];
                            exec_wb_byte_mask = i_wb_we_byte[63:0];
                        end
                        2'd1: begin
                            exec_wb_word = i_wb_data[1023:512];
                            exec_wb_byte_mask = i_wb_we_byte[127:64];
                        end
                        2'd2: begin
                            exec_wb_word = i_wb_data[1535:1024];
                            exec_wb_byte_mask = i_wb_we_byte[191:128];
                        end
                        default: begin
                            exec_wb_word = i_wb_data[2047:1536];
                            exec_wb_byte_mask = i_wb_we_byte[255:192];
                        end
                    endcase

                    if (!src_ready_q[d][s] && hit_exec_wb) begin
                        src_z_q[d][s*512 +: 512] <= merge_zrf_word(src_z_q[d][s*512 +: 512], exec_wb_word, exec_wb_byte_mask);
                        src_ready_q[d][s] <= 1'b1;
                    end else if (!src_ready_q[d][s] && hit_retire_wb) begin
                        src_z_q[d][s*512 +: 512] <= merge_zrf_word(src_z_q[d][s*512 +: 512], i_zrf_retire_wdata, i_zrf_retire_we_byte);
                        src_ready_q[d][s] <= 1'b1;
                    end
                end
            end

            if (push) begin
                uop_q[wptr] <= i_disp_uop;
                frm_q[wptr] <= i_disp_frm;
                rob_q[wptr] <= i_disp_rob_idx;
                src_z_q[wptr] <= {i_z_rdata3, i_z_rdata2, i_z_rdata1, i_z_rdata0};
                src_ready_q[wptr] <= i_src_z_ready;
                src_rob_q[wptr] <= i_src_z_rob_idx;
                src_reg_q[wptr] <= i_src_z_reg_idx;
                for (int s = 0; s < 8; s++) begin
                    logic [4:0]   src_reg;
                    logic [3:0]   src_prod_rob;
                    logic [5:0]   src_ext;
                    logic [5:0]   wb_base_ext;
                    logic [5:0]   wb_delta;
                    logic         hit_exec_wb;
                    logic         hit_retire_wb;
                    logic [511:0] exec_wb_word;
                    logic [63:0]  exec_wb_byte_mask;
                    logic [511:0] old_src_word;

                    src_reg       = i_src_z_reg_idx[s*5 +: 5];
                    src_prod_rob  = i_src_z_rob_idx[s*4 +: 4];
                    src_ext       = {1'b0, src_reg};
                    wb_base_ext   = {1'b0, i_wb_waddr};
                    wb_delta      = src_ext - wb_base_ext;
                    hit_exec_wb   = i_wb_valid &&
                                    (src_prod_rob == i_wb_rob_idx) &&
                                    (src_ext >= wb_base_ext) &&
                                    (src_ext < (wb_base_ext + 6'd4));
                    hit_retire_wb = i_zrf_retire_valid && (src_reg == i_zrf_retire_waddr);
                    case (wb_delta[1:0])
                        2'd0: begin
                            exec_wb_word = i_wb_data[511:0];
                            exec_wb_byte_mask = i_wb_we_byte[63:0];
                        end
                        2'd1: begin
                            exec_wb_word = i_wb_data[1023:512];
                            exec_wb_byte_mask = i_wb_we_byte[127:64];
                        end
                        2'd2: begin
                            exec_wb_word = i_wb_data[1535:1024];
                            exec_wb_byte_mask = i_wb_we_byte[191:128];
                        end
                        default: begin
                            exec_wb_word = i_wb_data[2047:1536];
                            exec_wb_byte_mask = i_wb_we_byte[255:192];
                        end
                    endcase
                    case (s[2:0])
                        3'd0:    old_src_word = i_z_rdata0[511:0];
                        3'd1:    old_src_word = i_z_rdata0[1023:512];
                        3'd2:    old_src_word = i_z_rdata1[511:0];
                        3'd3:    old_src_word = i_z_rdata1[1023:512];
                        3'd4:    old_src_word = i_z_rdata2[511:0];
                        3'd5:    old_src_word = i_z_rdata2[1023:512];
                        3'd6:    old_src_word = i_z_rdata3[511:0];
                        default: old_src_word = i_z_rdata3[1023:512];
                    endcase

                    if (!i_src_z_ready[s] && hit_exec_wb) begin
                        src_z_q[wptr][s*512 +: 512] <= merge_zrf_word(old_src_word, exec_wb_word, exec_wb_byte_mask);
                        src_ready_q[wptr][s] <= 1'b1;
                    end else if (!i_src_z_ready[s] && hit_retire_wb) begin
                        src_z_q[wptr][s*512 +: 512] <= merge_zrf_word(old_src_word, i_zrf_retire_wdata, i_zrf_retire_we_byte);
                        src_ready_q[wptr][s] <= 1'b1;
                    end
                end
                pa_q[wptr]  <= i_p_rdata_a;
                pb_q[wptr]  <= i_p_rdata_b;
                sc_q[wptr]  <= i_msrf_rdata;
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
