`timescale 1ns/1ps
//=====================================================================
// Z_Register_File.v
// 32 x 512-bit Z registers
// 4 read ports:
//   - Port0: dual independent addresses (raddr0_lo, raddr0_hi)
//   - Port1/2/3: consecutive pair {Z[raddr+1], Z[raddr]}, raddr must be even
// 1 write port (512-bit, with 64-bit byte-write enable)
// Read enable, byte-granular write-forwarding (bypass), odd address on Port1/2/3 → 0, overflow → 0
//=====================================================================
module Z_Register_File (
    input  wire                  clk,
    input  wire                  rst_n,

    // Write port (64-bit byte-wise write enable)
    input  wire [63:0]           we_byte,   // Each bit controls 1 byte (8 bits) of the 512-bit word
    input  wire [4:0]            waddr,
    input  wire [511:0]          wdata,

    // Read port 0 (dual independent addresses)
    input  wire                  ren0,
    input  wire [4:0]            raddr0_lo,
    input  wire [4:0]            raddr0_hi,
    output wire [1023:0]         rdata0,

    // Read port 1
    input  wire                  ren1,
    input  wire [4:0]            raddr1,
    output wire [1023:0]         rdata1,

    // Read port 2
    input  wire                  ren2,
    input  wire [4:0]            raddr2,
    output wire [1023:0]         rdata2,

    // Read port 3
    input  wire                  ren3,
    input  wire [4:0]            raddr3,
    output wire [1023:0]         rdata3
);

    // Internal storage
    reg [511:0] mem [0:31];

    //-----------------------------------------------------------------
    // Address and Validity Pre-decoding
    //-----------------------------------------------------------------
    wire [4:0] next1 = raddr1 + 5'd1;
    wire [4:0] next2 = raddr2 + 5'd1;
    wire [4:0] next3 = raddr3 + 5'd1;

    wire low_valid1  = ren1 && (raddr1[0] == 1'b0);
    wire high_valid1 = low_valid1;

    wire low_valid2  = ren2 && (raddr2[0] == 1'b0);
    wire high_valid2 = low_valid2;

    wire low_valid3  = ren3 && (raddr3[0] == 1'b0);
    wire high_valid3 = low_valid3;

    //-----------------------------------------------------------------
    // Byte-granular Bypass Blocks (Avoids multi-driver issues)
    //-----------------------------------------------------------------
    // 定义二维的 8-bit 数组用于 generate 块内独立映射
    wire [7:0] b_r0_lo [0:63];
    wire [7:0] b_r0_hi [0:63];
    wire [7:0] b_r1_lo [0:63];
    wire [7:0] b_r1_hi [0:63];
    wire [7:0] b_r2_lo [0:63];
    wire [7:0] b_r2_hi [0:63];
    wire [7:0] b_r3_lo [0:63];
    wire [7:0] b_r3_hi [0:63];

    genvar b;
    generate
        for (b = 0; b < 64; b = b + 1) begin : gen_byte_bypass
            // Port 0 Bypass Logic
            assign b_r0_lo[b] = (we_byte[b] && (raddr0_lo == waddr)) ? wdata[(b*8)+:8] : mem[raddr0_lo][(b*8)+:8];
            assign b_r0_hi[b] = (we_byte[b] && (raddr0_hi == waddr)) ? wdata[(b*8)+:8] : mem[raddr0_hi][(b*8)+:8];

            // Port 1 Bypass Logic (Integrated with address validation)
            assign b_r1_lo[b] = low_valid1 ? ((we_byte[b] && (raddr1 == waddr)) ? wdata[(b*8)+:8] : mem[raddr1][(b*8)+:8]) : 8'd0;
            assign b_r1_hi[b] = high_valid1 ? ((we_byte[b] && (next1 == waddr)) ? wdata[(b*8)+:8] : mem[next1][(b*8)+:8]) : 8'd0;

            // Port 2 Bypass Logic
            assign b_r2_lo[b] = low_valid2 ? ((we_byte[b] && (raddr2 == waddr)) ? wdata[(b*8)+:8] : mem[raddr2][(b*8)+:8]) : 8'd0;
            assign b_r2_hi[b] = high_valid2 ? ((we_byte[b] && (next2 == waddr)) ? wdata[(b*8)+:8] : mem[next2][(b*8)+:8]) : 8'd0;

            // Port 3 Bypass Logic
            assign b_r3_lo[b] = low_valid3 ? ((we_byte[b] && (raddr3 == waddr)) ? wdata[(b*8)+:8] : mem[raddr3][(b*8)+:8]) : 8'd0;
            assign b_r3_hi[b] = high_valid3 ? ((we_byte[b] && (next3 == waddr)) ? wdata[(b*8)+:8] : mem[next3][(b*8)+:8]) : 8'd0;
        end
    endgenerate

    //-----------------------------------------------------------------
    // Flattening and Concatenation to Port Outputs
    //-----------------------------------------------------------------
    // 将离散的 64 个字节线网无缝拼接回 512 位大总线
    wire [511:0] bypass_r0_lo_data, bypass_r0_hi_data;
    wire [511:0] bypass_r1_lo_data, bypass_r1_hi_data;
    wire [511:0] bypass_r2_lo_data, bypass_r2_hi_data;
    wire [511:0] bypass_r3_lo_data, bypass_r3_hi_data;

    generate
        for (b = 0; b < 64; b = b + 1) begin : gen_flatten
            assign bypass_r0_lo_data[(b*8)+:8] = b_r0_lo[b];
            assign bypass_r0_hi_data[(b*8)+:8] = b_r0_hi[b];
            assign bypass_r1_lo_data[(b*8)+:8] = b_r1_lo[b];
            assign bypass_r1_hi_data[(b*8)+:8] = b_r1_hi[b];
            assign bypass_r2_lo_data[(b*8)+:8] = b_r2_lo[b];
            assign bypass_r2_hi_data[(b*8)+:8] = b_r2_hi[b];
            assign bypass_r3_lo_data[(b*8)+:8] = b_r3_lo[b];
            assign bypass_r3_hi_data[(b*8)+:8] = b_r3_hi[b];
        end
    endgenerate

    // 最终端口输出赋值（带有全局读使能控制）
    assign rdata0 = ren0 ? {bypass_r0_hi_data, bypass_r0_lo_data} : 1024'd0;
    assign rdata1 = ren1 ? {bypass_r1_hi_data, bypass_r1_lo_data} : 1024'd0;
    assign rdata2 = ren2 ? {bypass_r2_hi_data, bypass_r2_lo_data} : 1024'd0;
    assign rdata3 = ren3 ? {bypass_r3_hi_data, bypass_r3_lo_data} : 1024'd0;

    //-----------------------------------------------------------------
    // Write port (Byte-masked synchronous write)
    //-----------------------------------------------------------------
    integer i, m;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 32; i = i + 1) begin
                mem[i] <= 512'd0;
            end
        end else begin
            // 按字节粒度判断写入，未使能的字节不作改动
            for (m = 0; m < 64; m = m + 1) begin
                if (we_byte[m]) begin
                    mem[waddr][(m*8)+:8] <= wdata[(m*8)+:8];
                end
            end
        end
    end

endmodule
