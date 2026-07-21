`timescale 1ns/1ps

module tb_matrix_arb_flush_guard;
    reg clk;
    reg rst_n;
    reg i_flush;

    reg         i_alu_we;
    reg [63:0]  i_alu_we_byte;
    reg [4:0]   i_alu_waddr;
    reg [2047:0] i_alu_wdata;
    reg [3:0]   i_alu_rob_idx;
    reg         i_alu_exception;
    reg [31:0]  i_alu_cause;
    reg [4:0]   i_alu_fflags;
    wire        o_alu_ack;

    reg         i_lsu_we;
    reg [63:0]  i_lsu_we_byte;
    reg [4:0]   i_lsu_waddr;
    reg [2047:0] i_lsu_wdata;
    reg [3:0]   i_lsu_rob_idx;
    reg         i_lsu_exception;
    reg [31:0]  i_lsu_cause;
    reg [4:0]   i_lsu_fflags;
    wire        o_lsu_ack;
    wire        o_lsu_hold;

    reg         i_compute_za_active;
    reg         i_compute_za_mode_req;
    reg         i_compute_za_rd_req;
    reg         i_compute_za_wr_req;
    reg         i_lsu_za_valid;
    reg         i_lsu_za_fire;
    reg         i_lsu_za_write;
    wire        o_compute_or_ldr_mode;
    wire        o_za_mode_hold;
    wire        o_za_wr_en;
    wire        o_za_rd_en;

    wire        o_wb_valid;
    wire [3:0]  o_wb_rob_idx;
    wire [4:0]  o_wb_waddr;
    wire [2047:0] o_wb_vector_data;
    wire        o_wb_exception;
    wire [31:0] o_wb_cause;
    wire [4:0]  o_wb_fflags;

    matrix_backend_arb dut (
        .clk(clk),
        .rst_n(rst_n),
        .i_flush(i_flush),
        .i_alu_we(i_alu_we),
        .i_alu_we_byte(i_alu_we_byte),
        .i_alu_waddr(i_alu_waddr),
        .i_alu_wdata(i_alu_wdata),
        .i_alu_rob_idx(i_alu_rob_idx),
        .i_alu_exception(i_alu_exception),
        .i_alu_cause(i_alu_cause),
        .i_alu_fflags(i_alu_fflags),
        .o_alu_ack(o_alu_ack),
        .i_lsu_we(i_lsu_we),
        .i_lsu_we_byte(i_lsu_we_byte),
        .i_lsu_waddr(i_lsu_waddr),
        .i_lsu_wdata(i_lsu_wdata),
        .i_lsu_rob_idx(i_lsu_rob_idx),
        .i_lsu_exception(i_lsu_exception),
        .i_lsu_cause(i_lsu_cause),
        .i_lsu_fflags(i_lsu_fflags),
        .o_lsu_ack(o_lsu_ack),
        .o_lsu_hold(o_lsu_hold),
        .i_compute_za_active(i_compute_za_active),
        .i_compute_za_mode_req(i_compute_za_mode_req),
        .i_compute_za_rd_req(i_compute_za_rd_req),
        .i_compute_za_wr_req(i_compute_za_wr_req),
        .i_lsu_za_valid(i_lsu_za_valid),
        .i_lsu_za_fire(i_lsu_za_fire),
        .i_lsu_za_write(i_lsu_za_write),
        .o_compute_or_ldr_mode(o_compute_or_ldr_mode),
        .o_za_mode_hold(o_za_mode_hold),
        .o_za_wr_en(o_za_wr_en),
        .o_za_rd_en(o_za_rd_en),
        .o_wb_valid(o_wb_valid),
        .o_wb_rob_idx(o_wb_rob_idx),
        .o_wb_waddr(o_wb_waddr),
        .o_wb_vector_data(o_wb_vector_data),
        .o_wb_exception(o_wb_exception),
        .o_wb_cause(o_wb_cause),
        .o_wb_fflags(o_wb_fflags)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task check(input bit cond, input string msg);
        begin
            if (!cond) begin
                $fatal(1, "%s", msg);
            end
        end
    endtask

    initial begin
        rst_n = 1'b0;
        i_flush = 1'b0;
        i_alu_we = 1'b0;
        i_alu_we_byte = 64'd0;
        i_alu_waddr = 5'd0;
        i_alu_wdata = 2048'd0;
        i_alu_rob_idx = 4'd0;
        i_alu_exception = 1'b0;
        i_alu_cause = 32'd0;
        i_alu_fflags = 5'd0;
        i_lsu_we = 1'b0;
        i_lsu_we_byte = 64'd0;
        i_lsu_waddr = 5'd0;
        i_lsu_wdata = 2048'd0;
        i_lsu_rob_idx = 4'd0;
        i_lsu_exception = 1'b0;
        i_lsu_cause = 32'd0;
        i_lsu_fflags = 5'd0;
        i_compute_za_active = 1'b0;
        i_compute_za_mode_req = 1'b0;
        i_compute_za_rd_req = 1'b0;
        i_compute_za_wr_req = 1'b0;
        i_lsu_za_valid = 1'b0;
        i_lsu_za_fire = 1'b0;
        i_lsu_za_write = 1'b0;

        repeat (2) tick();
        rst_n = 1'b1;
        tick();

        i_lsu_za_valid = 1'b1;
        i_lsu_za_fire = 1'b1;
        i_lsu_za_write = 1'b1;
        #1;
        check(o_za_wr_en == 1'b0, "ZA write enabled during mode switch");
        check(o_lsu_hold == 1'b1, "LSU was not held during mode switch");

        tick();
        check(o_compute_or_ldr_mode == 1'b1, "mode did not switch to loader");
        check(o_za_wr_en == 1'b0, "ZA write enabled during guard cycle");
        check(o_lsu_hold == 1'b1, "LSU was not held during guard cycle");

        tick();
        check(o_compute_or_ldr_mode == 1'b1, "mode did not stay in loader");
        check(o_za_wr_en == 1'b1, "ZA write not released after guard cycle");
        check(o_lsu_hold == 1'b0, "LSU still held after guard cycle");

        i_alu_we = 1'b1;
        i_lsu_we = 1'b1;
        i_flush = 1'b1;
        #1;
        check(o_compute_or_ldr_mode == 1'b0, "flush did not force compute mode output");
        check(o_za_wr_en == 1'b0, "flush did not block ZA write");
        check(o_za_rd_en == 1'b0, "flush did not block ZA read");
        check(o_wb_valid == 1'b0, "flush did not block writeback valid");
        check(o_alu_ack == 1'b0, "flush did not block ALU ack");
        check(o_lsu_ack == 1'b0, "flush did not block LSU ack");
        check(o_lsu_hold == 1'b0, "flush left LSU hold asserted");

        tick();
        i_flush = 1'b0;
        i_alu_we = 1'b0;
        i_lsu_we = 1'b0;
        i_lsu_za_valid = 1'b0;
        i_lsu_za_fire = 1'b0;
        i_lsu_za_write = 1'b0;
        tick();
        check(o_compute_or_ldr_mode == 1'b0, "mode was not cleared by flush");
        check(o_za_wr_en == 1'b0, "ZA write remained high after flush");

        $display("PASS: matrix_backend_arb flush and mode guard");
        $finish;
    end
endmodule
