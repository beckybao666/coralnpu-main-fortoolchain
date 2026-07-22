`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// backend 写回与 ZA mode 仲裁。
// 一方面在 compute/LSU 两个完成源之间选择一个写回本地 ROB；
// 另一方面控制共享 PE_ZA_Array 的 compute_or_ldr_mode、ZA 读写使能。
// 关键保护：mode 翻转周期以及翻转后的保护周期内禁止 ZA 读写，防止高扇出 mode
// 信号未稳定时误写 ZA。
// 端口/信号说明：
// - i_alu_*：compute/PE/MOVA 路径完成信息，优先级高于 LSU 异常完成。
// - i_lsu_*：LSU 异常完成信息；正常 ZA 访存完成不经这里的数据写回口。
// - i_compute_za_*：compute_unit 对共享 ZA 的 mode/read/write 请求。
// - i_lsu_za_*：lsu_remap 对共享 ZA 的 read/write 请求。
// - o_compute_or_ldr_mode：送 PE_ZA_Array 的全局 mode，寄存后输出。
// - o_za_mode_hold：mode 翻转保护窗口，compute_unit/lsu_remap 据此停止新 ZA 访问。
// - o_wb_*：选中的完成源回填本地矩阵 ROB。
module matrix_backend_arb (
    input  wire         clk,       // 全局时钟。
    input  wire         rst_n,     // 低有效异步复位。
    input  wire         i_flush,   // 精确异常 flush，清空 mode 状态。

    // Input 1: compute/PE 完成或异常写回。
    input  wire         i_alu_we,
    input  wire [255:0] i_alu_we_byte,
    input  wire [4:0]   i_alu_waddr,
    input  wire [2047:0] i_alu_wdata,
    input  wire [3:0]   i_alu_rob_idx,
    input  wire         i_alu_exception,
    input  wire [31:0]  i_alu_cause,
    input  wire [4:0]   i_alu_fflags,
    output wire         o_alu_ack,

    // Input 2: LSU 异常写回。正常 ZA load/store 完成通过 done 通道进入 ROB。
    input  wire         i_lsu_we,
    input  wire [255:0] i_lsu_we_byte,
    input  wire [4:0]   i_lsu_waddr,
    input  wire [2047:0] i_lsu_wdata,
    input  wire [3:0]   i_lsu_rob_idx,
    input  wire         i_lsu_exception,
    input  wire [31:0]  i_lsu_cause,
    input  wire [4:0]   i_lsu_fflags,
    output wire         o_lsu_ack,
    output wire         o_lsu_hold,

    // 共享 ZA/PE_ZA_Array mode 仲裁。
    // compute router 和 LSU 都会访问同一个 ZA Array，因此需要互斥并统一产生 rd/wr enable。
    input  wire         i_compute_za_active,
    input  wire         i_compute_za_mode_req,
    input  wire         i_compute_za_rd_req,
    input  wire         i_compute_za_wr_req,
    input  wire         i_lsu_za_valid,
    input  wire         i_lsu_za_fire,
    input  wire         i_lsu_za_write,
    output wire         o_compute_or_ldr_mode,
    output wire         o_za_mode_hold,
    output wire         o_za_wr_en,
    output wire         o_za_rd_en,

    // Completion to ROB：只用于本地矩阵 ROB，不直接写任何物理寄存器文件。
    output wire         o_wb_valid,
    output wire [3:0]   o_wb_rob_idx,
    output wire [4:0]   o_wb_waddr,
    output wire [2047:0] o_wb_vector_data,
    output wire [255:0] o_wb_we_byte,
    output wire         o_wb_exception,
    output wire [31:0]  o_wb_cause,
    output wire [4:0]   o_wb_fflags
);

    // 固定优先级：compute > LSU。LSU 在冲突时通过 o_lsu_hold 停在当前状态。
    wire active = !i_flush;
    wire select_alu = active && i_alu_we;
    wire select_lsu = active && !i_alu_we && i_lsu_we;
    wire selected_exception = select_alu ? i_alu_exception :
                              (select_lsu ? i_lsu_exception : 1'b0);
    wire [31:0] selected_cause = select_alu ? i_alu_cause :
                                 (select_lsu ? i_lsu_cause : 32'd0);
    wire [4:0] selected_fflags = select_alu ? i_alu_fflags :
                                 (select_lsu ? i_lsu_fflags : 5'd0);

    assign o_alu_ack = select_alu;
    assign o_lsu_ack = select_lsu;

    // mode=1 时 PE_ZA_Array 由 loader/router 路径访问；mode=0 为 PE compute 路径。
    wire select_compute_za = i_compute_za_rd_req || i_compute_za_wr_req;
    wire compute_uses_za_route = active && (i_compute_za_active || i_compute_za_mode_req || select_compute_za);
    wire za_mode_conflict = compute_uses_za_route && i_lsu_za_valid;
    wire lsu_za_request = active && !za_mode_conflict && i_lsu_za_fire;
    wire desired_za_mode = active && (i_compute_za_mode_req || lsu_za_request);

    reg za_mode_q;
    reg za_mode_guard_q;
    wire za_mode_switch = desired_za_mode != za_mode_q;
    wire za_mode_hold = za_mode_switch || za_mode_guard_q;
    wire lsu_mode_guard = lsu_za_request && za_mode_hold;
    wire select_compute_za_safe = select_compute_za && !za_mode_hold && za_mode_q;
    wire select_lsu_za = lsu_za_request && !za_mode_hold && za_mode_q;

    // za_mode_q 是真正输出给 PE_ZA_Array 的 mode 寄存器。
    // za_mode_guard_q 在 mode 翻转后的下一周期保持 1，用来插入一个写保护泡泡。
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            za_mode_q       <= 1'b0;
            za_mode_guard_q <= 1'b0;
        end else if (i_flush) begin
            za_mode_q       <= 1'b0;
            za_mode_guard_q <= 1'b0;
        end else begin
            if (za_mode_switch) begin
                za_mode_q       <= desired_za_mode;
                za_mode_guard_q <= 1'b1;
            end else begin
                za_mode_guard_q <= 1'b0;
            end
        end
    end

    // o_lsu_hold 会让 lsu_remap 保持当前状态，直到写回仲裁/mode 保护窗口结束。
    assign o_lsu_hold = active && ((i_alu_we && i_lsu_we) || za_mode_conflict || lsu_mode_guard);
    assign o_compute_or_ldr_mode = active ? za_mode_q : 1'b0;
    assign o_za_mode_hold = active && za_mode_hold;
    assign o_za_wr_en = active && ((select_compute_za_safe && i_compute_za_wr_req) ||
                                   (select_lsu_za && i_lsu_za_write));
    assign o_za_rd_en = active && ((select_compute_za_safe && i_compute_za_rd_req) ||
                                   (select_lsu_za && !i_lsu_za_write));

    assign o_wb_valid       = select_alu || select_lsu;
    assign o_wb_rob_idx     = select_alu ? i_alu_rob_idx : (select_lsu ? i_lsu_rob_idx : 4'd0);
    assign o_wb_waddr       = select_alu ? i_alu_waddr : (select_lsu ? i_lsu_waddr : 5'd0);
    assign o_wb_vector_data = select_alu ? i_alu_wdata : (select_lsu ? i_lsu_wdata : 2048'd0);
    assign o_wb_we_byte     = select_alu ? i_alu_we_byte : (select_lsu ? i_lsu_we_byte : 256'd0);
    assign o_wb_exception   = selected_exception;
    assign o_wb_cause       = selected_cause;
    assign o_wb_fflags      = selected_fflags;

endmodule
