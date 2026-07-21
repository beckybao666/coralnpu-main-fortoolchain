`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// ZRF wrapper。
// 对本地 32 x 512-bit Z_Register_File 做读口重排，给 compute RS 提供最多
// 4 个连续 Z 寄存器组成的源组。注意：Custom-2 SME LD1/ST1/LDR/STR 不通过这里写 ZRF，
// 只有 Custom-1 SME MOVA tile->vector 在退休时写本地 ZRF。
module matrix_backend_zrf (
    input  wire                  clk,
    input  wire                  rst_n,

    // Instruction / Decode Interface (Read Requests)：只用于选择读地址。
    input  wire                  i_uop_valid,
    input  wire [71:0]           i_uop_data,
    
    // Read Data Output：
    // o_z_rdata0/1 通常为 Zn 连续组，o_z_rdata2/3 通常为 Zm 连续组。
    output wire [1023:0]         o_z_rdata0,
    output wire [1023:0]         o_z_rdata1,
    output wire [1023:0]         o_z_rdata2,
    output wire [1023:0]         o_z_rdata3,

    // Writeback Interface：来自 retire 单元的单个 512-bit ZRF 写口。
    input  wire                  i_z_we,
    input  wire [63:0]           i_z_we_byte,
    input  wire [4:0]            i_z_waddr,
    input  wire [511:0]          i_z_wdata
);

    // uop Fields
    wire [4:0] uop_rs1 = i_uop_data[62:58]; // Zn
    wire [4:0] uop_rs2 = i_uop_data[57:53]; // Zm
    wire [1:0] uop_vector_num = i_uop_data[36:35];
    wire       single_pair_read = (uop_vector_num == 2'b01);

    // 读口重排：
    // - 1V 时，把 Zn 和 Zm 分别放到 o_z_rdata0/2 的低 512-bit，适配二元计算。
    // - 2V/4V 时，按连续寄存器组读取 Zn/Zm。
    wire [4:0] raddr0_lo = uop_rs1;
    wire [4:0] raddr0_hi = single_pair_read ? uop_rs2 :
                            (uop_rs1 + 5'd1);
    wire [4:0] raddr1    = uop_rs1 + 5'd2;
    wire [4:0] raddr2    = uop_rs2;
    wire [4:0] raddr3    = uop_rs2 + 5'd2;
    wire [1023:0] raw_z_rdata0;
    wire [1023:0] raw_z_rdata1;
    wire [1023:0] raw_z_rdata2;
    wire [1023:0] raw_z_rdata3;

    assign o_z_rdata0 = single_pair_read ? {512'd0, raw_z_rdata0[511:0]} : raw_z_rdata0;
    assign o_z_rdata1 = raw_z_rdata1;
    assign o_z_rdata2 = single_pair_read ? {512'd0, raw_z_rdata0[1023:512]} : raw_z_rdata2;
    assign o_z_rdata3 = raw_z_rdata3;

    // -------------------------------------------------------------------------
    // Z Register File Instantiation
    // -------------------------------------------------------------------------
    Z_Register_File u_zrf (
        .clk        (clk),        // ZRF 时钟。
        .rst_n      (rst_n),      // ZRF 低有效复位。
        
        .we_byte    (i_z_we ? i_z_we_byte : 64'd0), // 退休写入的 byte 使能。
        .waddr      (i_z_waddr),                    // 退休写入的 ZRF 地址。
        .wdata      (i_z_wdata),                    // 退休写入的 512-bit ZRF 数据。
        
        // Port 0: typically used for scalar/vector load or special single vector
        .ren0       (i_uop_valid), // 读口 0 使能。
        .raddr0_lo  (raddr0_lo),   // 读口 0 低半 512-bit 地址。
        .raddr0_hi  (raddr0_hi),   // 读口 0 高半 512-bit 地址。
        .rdata0     (raw_z_rdata0),// 读口 0 拼出的 1024-bit 数据。
        
        // Port 1/2/3: typically for consecutive pair vector groups
        .ren1       (i_uop_valid), // 读口 1 使能。
        .raddr1     (raddr1),      // 读口 1 地址。
        .rdata1     (raw_z_rdata1),// 读口 1 1024-bit 数据。
        
        .ren2       (i_uop_valid), // 读口 2 使能。
        .raddr2     (raddr2),      // 读口 2 地址。
        .rdata2     (raw_z_rdata2),// 读口 2 1024-bit 数据。
        
        .ren3       (i_uop_valid), // 读口 3 使能。
        .raddr3     (raddr3),      // 读口 3 地址。
        .rdata3     (raw_z_rdata3) // 读口 3 1024-bit 数据。
    );

endmodule
