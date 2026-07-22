`timescale 1ns / 1ps

module tb_matrix_frontend_flush_ready;
    reg         clk;
    reg         rstn;
    reg         i_inst_valid;
    reg [31:0]  i_inst_pc;
    reg [31:0]  i_inst_inst;
    reg [2:0]   i_frm;
    wire        o_inst_ready;
    reg         i_flush;
    reg         i_backend_ready;
    wire        o_valid;
    wire [31:0] o_pc;
    wire [31:0] o_inst;
    wire [2:0]  o_frm;
    wire        o_idle;

    MatrixFrontEnd dut (
        .clk(clk),
        .rstn(rstn),
        .i_inst_valid(i_inst_valid),
        .i_inst_pc(i_inst_pc),
        .i_inst_inst(i_inst_inst),
        .i_frm(i_frm),
        .o_inst_ready(o_inst_ready),
        .i_flush(i_flush),
        .i_backend_ready(i_backend_ready),
        .o_valid(o_valid),
        .o_pc(o_pc),
        .o_inst(o_inst),
        .o_frm(o_frm),
        .o_idle(o_idle)
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    task automatic check(input bit cond, input [255:0] msg);
        begin
            if (!cond) begin
                $display("FAIL: %0s", msg);
                $finish;
            end
        end
    endtask

    initial begin
        rstn = 1'b0;
        i_inst_valid = 1'b0;
        i_inst_pc = 32'd0;
        i_inst_inst = 32'd0;
        i_frm = 3'd0;
        i_flush = 1'b0;
        i_backend_ready = 1'b0;

        repeat (2) tick();
        rstn = 1'b1;
        tick();
        check(o_inst_ready, "frontend should be ready when empty");

        i_flush = 1'b1;
        i_inst_valid = 1'b1;
        i_inst_pc = 32'h1000_0000;
        i_inst_inst = 32'hDEAD_BEEF;
        i_frm = 3'd5;
        tick();
        check(!o_inst_ready, "frontend must not accept instructions during flush");
        check(!o_valid, "flush-cycle instruction must not be queued");

        i_flush = 1'b0;
        i_inst_valid = 1'b1;
        i_inst_pc = 32'h2000_0000;
        i_inst_inst = 32'hCAFE_BABE;
        i_frm = 3'd3;
        tick();
        i_inst_valid = 1'b0;
        check(o_valid, "post-flush instruction should be queued");
        check(o_pc == 32'h2000_0000, "queued PC mismatch");
        check(o_inst == 32'hCAFE_BABE, "queued instruction mismatch");
        check(o_frm == 3'd3, "queued frm mismatch");

        i_backend_ready = 1'b1;
        tick();
        i_backend_ready = 1'b0;
        check(!o_valid, "queued instruction should pop when backend ready");

        $display("PASS: MatrixFrontEnd blocks accepts during flush");
        $finish;
    end
endmodule
