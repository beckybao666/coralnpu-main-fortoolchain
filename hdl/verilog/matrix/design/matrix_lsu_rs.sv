`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// LSU reservation station.
// This module buffers the dispatched memory uop, ROB index, MSRF source
// operand values, predicate mask, and optional store data. Address generation
// is intentionally kept in matrix_lsu, not here.
module matrix_lsu_rs (
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  i_flush,

    // Dispatch interface
    input  wire                  i_disp_valid,
    input  wire [71:0]           i_disp_uop,
    input  wire [3:0]            i_disp_rob_idx,
    output wire                  o_disp_ready,

    // Source operand values read from matrix-local MSRF.
    input  wire [31:0]           i_base_addr_rn,
    input  wire [31:0]           i_offset_addr_rm,
    input  wire [31:0]           i_za_base_scalar,
    input  wire [2047:0]         i_store_data_z,
    input  wire [63:0]           i_p_mask,

    // Output to LSU memory stage.
    output wire                  o_lsu_valid,
    output wire [71:0]           o_lsu_uop,
    output wire [3:0]            o_lsu_rob_idx,
    output wire [31:0]           o_lsu_base_addr_rn,
    output wire [31:0]           o_lsu_offset_addr_rm,
    output wire [31:0]           o_lsu_za_base_scalar,
    output wire [2047:0]         o_lsu_store_data_z,
    output wire [63:0]           o_lsu_p_mask,
    input  wire                  i_lsu_ready,

    output wire                  o_empty
);

    localparam int DEPTH = 4;
    localparam int PTR_W = $clog2(DEPTH);

    reg [71:0]   uop_q    [0:DEPTH-1];
    reg [3:0]    rob_q    [0:DEPTH-1];
    reg [31:0]   base_q   [0:DEPTH-1];
    reg [31:0]   offset_q [0:DEPTH-1];
    reg [31:0]   za_base_q[0:DEPTH-1];
    reg [2047:0] store_q  [0:DEPTH-1];
    reg [63:0]   p_q      [0:DEPTH-1];

    reg [PTR_W-1:0] wptr;
    reg [PTR_W-1:0] rptr;
    reg [$clog2(DEPTH):0] count;

    wire full = (count == DEPTH);
    wire push = i_disp_valid && o_disp_ready;
    wire pop  = o_lsu_valid && i_lsu_ready;

    assign o_disp_ready = !full && !i_flush;
    assign o_lsu_valid  = (count != 0) && !i_flush;
    assign o_empty      = (count == 0) || i_flush;

    assign o_lsu_uop            = uop_q[rptr];
    assign o_lsu_rob_idx        = rob_q[rptr];
    assign o_lsu_base_addr_rn   = base_q[rptr];
    assign o_lsu_offset_addr_rm = offset_q[rptr];
    assign o_lsu_za_base_scalar = za_base_q[rptr];
    assign o_lsu_store_data_z   = store_q[rptr];
    assign o_lsu_p_mask         = p_q[rptr];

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
                uop_q[wptr]    <= i_disp_uop;
                rob_q[wptr]    <= i_disp_rob_idx;
                base_q[wptr]   <= i_base_addr_rn;
                offset_q[wptr] <= i_offset_addr_rm;
                za_base_q[wptr] <= i_za_base_scalar;
                store_q[wptr]  <= i_store_data_z;
                p_q[wptr]      <= i_p_mask;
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
