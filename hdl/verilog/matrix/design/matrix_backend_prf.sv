`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// PRF wrapper。
// 矩阵本地谓词寄存器读写封装。当前指令子集主要读取 Pm/Pn 生成 ZA
// load/store 的 byte mask；暂未实现会写 PRF 的矩阵指令，写口保留给后续扩展。
module matrix_backend_prf (
    input  wire                  clk,
    input  wire                  rst_n,

    // Instruction / Decode Interface (Read Requests)：uop 中只编码 P0-P7。
    input  wire                  i_uop_valid,
    input  wire [71:0]           i_uop_data,
    
    // Read Data Output：两个 64-bit 谓词向量，分别对应 Pm/Pn。
    output wire [63:0]           o_p_rdata_a,
    output wire [63:0]           o_p_rdata_b,

    // Writeback Interface：保留的本地 PRF 写口，不连接 SCore。
    input  wire                  i_p_we,
    input  wire [3:0]            i_p_waddr,
    input  wire [63:0]           i_p_wdata
);

    // uop Fields。高位补 0 后访问物理 P0-P7。
    wire [2:0] uop_pm  = i_uop_data[9:7];   // Pm
    wire [2:0] uop_pn  = i_uop_data[6:4];   // Pn

    // -------------------------------------------------------------------------
    // P Register File Instantiation
    // -------------------------------------------------------------------------
    P_Register_File u_prf (
        .clk        (clk),           // PRF 时钟。
        .rst_n      (rst_n),         // PRF 低有效复位。
        
        .we         (i_p_we),        // 本地 PRF 写使能，当前指令子集固定为 0。
        .waddr      (i_p_waddr),     // 本地 PRF 写地址。
        .wdata      (i_p_wdata),     // 本地 PRF 写数据。
        
        .ren_a      (i_uop_valid),   // 谓词读口 A 使能。
        .raddr_a    ({1'b0, uop_pm}),// 谓词读口 A 地址，访问 P0-P7。
        .rdata_a    (o_p_rdata_a),   // 谓词读口 A 数据，通常为 Pm/Pg。
        
        .ren_b      (i_uop_valid),   // 谓词读口 B 使能。
        .raddr_b    ({1'b0, uop_pn}),// 谓词读口 B 地址，访问 P0-P7。
        .rdata_b    (o_p_rdata_b)    // 谓词读口 B 数据，通常为 Pn。
    );

endmodule
