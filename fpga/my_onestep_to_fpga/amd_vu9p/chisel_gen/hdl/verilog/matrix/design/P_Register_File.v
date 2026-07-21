`timescale 1ns/1ps
//=====================================================================
// P_Register_File.v
// 16 x 64-bit predicate registers
// 2 read ports, 1 write port
// Read enable, write-forwarding (bypass)
//=====================================================================
module P_Register_File (
    input  wire        clk,
    input  wire        rst_n,

    // Write port
    input  wire        we,
    input  wire [3:0]  waddr,
    input  wire [63:0] wdata,

    // Read port A
    input  wire        ren_a,
    input  wire [3:0]  raddr_a,
    output wire [63:0] rdata_a,

    // Read port B
    input  wire        ren_b,
    input  wire [3:0]  raddr_b,
    output wire [63:0] rdata_b
);

    reg [63:0] mem [0:15];

    // Read port A: bypass logic
    wire [63:0] mem_a = mem[raddr_a];
    wire [63:0] val_a = (we && (raddr_a == waddr)) ? wdata : mem_a;
    assign rdata_a = ren_a ? val_a : 64'd0;

    // Read port B
    wire [63:0] mem_b = mem[raddr_b];
    wire [63:0] val_b = (we && (raddr_b == waddr)) ? wdata : mem_b;
    assign rdata_b = ren_b ? val_b : 64'd0;

    // Write port
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 16; i = i + 1)
                mem[i] <= (i < 8) ? 64'hFFFF_FFFF_FFFF_FFFF : 64'd0;
        end else if (we) begin
            mem[waddr] <= wdata;
        end
    end

endmodule
