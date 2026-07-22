`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// Matrix Scalar Register File (MSRF)。
// 矩阵核专用 32 x 32-bit 标量寄存器文件：
// - SME LDR/STR 以及 LD1/ST1 使用 MSRF[Rn] + MSRF[Rm] 计算地址。
// - PE/ZA 计算类指令通过 MSRF[Rs/Rv] 取得矩阵内部标量控制值。
// - lim 指令在退休时写 MSRF。
// 该模块不连接、不读取、不旁路 SCore XRF。
module matrix_backend_msrf (
    input  wire         clk,
    input  wire         rst_n,

    // uop 读地址来自 decode/dispatch。i_uop_valid 目前只作为接口语义保留。
    input  wire         i_uop_valid,
    input  wire [71:0]  i_uop_data,
    
    // 三个组合读口：
    // a/b 用于访存地址 Rn/Rm；scalar 用于计算类 Rs/Rv。
    output wire [31:0]  o_msrf_rdata_a,
    output wire [31:0]  o_msrf_rdata_b,
    output wire [31:0]  o_msrf_rdata_scalar,

    // 写口来自 retire 单元，保证 lim 按 ROB 顺序提交。
    input  wire         i_we,
    input  wire [4:0]   i_waddr,
    input  wire [31:0]  i_wdata,

    // 低频 debug 只读口。当前顶层按用户要求暂时绑死不用。
    input  wire         i_debug_ren,
    input  wire [4:0]   i_debug_raddr,
    output wire [31:0]  o_debug_rdata
);

    // MSRF Local Storage (32x32-bit)。x0 风格约束：地址 0 不写。
    reg [31:0] mem [0:31];

    wire [4:0] uop_rs1 = i_uop_data[62:58]; // Rn
    wire [4:0] uop_rs2 = i_uop_data[57:53]; // Rm
    wire [4:0] uop_rs3 = i_uop_data[47:43]; // Rs/Rv

    // Asynchronous read with retire-to-read bypass. No SCore XRF data may
    // override these values.
    assign o_msrf_rdata_a      = (i_we && (i_waddr == uop_rs1) && i_waddr != 0) ? i_wdata : mem[uop_rs1];
    assign o_msrf_rdata_b      = (i_we && (i_waddr == uop_rs2) && i_waddr != 0) ? i_wdata : mem[uop_rs2];
    assign o_msrf_rdata_scalar = (i_we && (i_waddr == uop_rs3) && i_waddr != 0) ? i_wdata : mem[uop_rs3];
    assign o_debug_rdata       = i_debug_ren ? mem[i_debug_raddr] : 32'd0;

    // 写逻辑：只有退休阶段确认无异常后才会拉高 i_we。
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 32; i = i + 1) begin
                mem[i] <= 32'd0;
            end
        end else if (i_we && i_waddr != 5'd0) begin
            mem[i_waddr] <= i_wdata;
        end
    end

endmodule
