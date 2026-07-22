`timescale 1ns/1ps

module tb_matrix_compute_rs_forwarding;
    logic clk;
    logic rst_n;
    logic flush;

    logic        disp_valid;
    logic [71:0] disp_uop;
    logic [2:0]  disp_frm;
    logic [3:0]  disp_rob_idx;
    logic [7:0]  src_ready;
    logic [31:0] src_rob_idx;
    logic [39:0] src_reg_idx;
    logic        disp_ready;

    logic [1023:0] z0;
    logic [1023:0] z1;
    logic [1023:0] z2;
    logic [1023:0] z3;
    logic [63:0]   pa;
    logic [63:0]   pb;
    logic [31:0]   scalar;

    logic        wb_valid;
    logic [3:0]  wb_rob_idx;
    logic [4:0]  wb_waddr;
    logic [2047:0] wb_data;
    logic        retire_valid;
    logic [4:0]  retire_waddr;
    logic [511:0] retire_wdata;

    logic        ex_valid;
    logic [71:0] ex_uop;
    logic [2:0]  ex_frm;
    logic [3:0]  ex_rob_idx;
    logic [1023:0] ex_z0;
    logic [1023:0] ex_z1;
    logic [1023:0] ex_z2;
    logic [1023:0] ex_z3;
    logic [63:0]   ex_pa;
    logic [63:0]   ex_pb;
    logic [31:0]   ex_scalar;
    logic        ex_ready;
    logic        empty;

    localparam [511:0] WB_WORD = {16{32'hA5A5_1001}};
    localparam [511:0] RT_WORD = {16{32'h5A5A_2002}};

    matrix_compute_rs dut (
        .clk(clk),
        .rst_n(rst_n),
        .i_flush(flush),
        .i_disp_valid(disp_valid),
        .i_disp_uop(disp_uop),
        .i_disp_frm(disp_frm),
        .i_disp_rob_idx(disp_rob_idx),
        .i_src_z_ready(src_ready),
        .i_src_z_rob_idx(src_rob_idx),
        .i_src_z_reg_idx(src_reg_idx),
        .o_disp_ready(disp_ready),
        .i_z_rdata0(z0),
        .i_z_rdata1(z1),
        .i_z_rdata2(z2),
        .i_z_rdata3(z3),
        .i_p_rdata_a(pa),
        .i_p_rdata_b(pb),
        .i_msrf_rdata(scalar),
        .i_wb_valid(wb_valid),
        .i_wb_rob_idx(wb_rob_idx),
        .i_wb_waddr(wb_waddr),
        .i_wb_data(wb_data),
        .i_zrf_retire_valid(retire_valid),
        .i_zrf_retire_waddr(retire_waddr),
        .i_zrf_retire_wdata(retire_wdata),
        .o_ex_valid(ex_valid),
        .o_ex_uop(ex_uop),
        .o_ex_frm(ex_frm),
        .o_ex_rob_idx(ex_rob_idx),
        .o_ex_src_z0(ex_z0),
        .o_ex_src_z1(ex_z1),
        .o_ex_src_z2(ex_z2),
        .o_ex_src_z3(ex_z3),
        .o_ex_src_pa(ex_pa),
        .o_ex_src_pb(ex_pb),
        .o_ex_src_scalar(ex_scalar),
        .i_ex_ready(ex_ready),
        .o_empty(empty)
    );

    always #5 clk = ~clk;

    task automatic tick;
        begin
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        flush = 1'b0;
        disp_valid = 1'b0;
        disp_uop = 72'd0;
        disp_frm = 3'd0;
        disp_rob_idx = 4'd0;
        src_ready = 8'hFF;
        src_rob_idx = 32'd0;
        src_reg_idx = 40'd0;
        z0 = 1024'd0;
        z1 = 1024'd0;
        z2 = 1024'd0;
        z3 = 1024'd0;
        pa = 64'd0;
        pb = 64'd0;
        scalar = 32'd0;
        wb_valid = 1'b0;
        wb_rob_idx = 4'd0;
        wb_waddr = 5'd0;
        wb_data = 2048'd0;
        retire_valid = 1'b0;
        retire_waddr = 5'd0;
        retire_wdata = 512'd0;
        ex_ready = 1'b0;

        repeat (2) tick();
        rst_n = 1'b1;
        tick();

        src_ready = 8'hFE;
        src_rob_idx[3:0] = 4'd3;
        src_reg_idx[4:0] = 5'd5;
        disp_valid = 1'b1;
        disp_rob_idx = 4'd9;
        tick();
        disp_valid = 1'b0;
        src_ready = 8'hFF;
        if (ex_valid) $fatal(1, "entry issued before arb-forwarded source was ready");

        wb_valid = 1'b1;
        wb_rob_idx = 4'd3;
        wb_waddr = 5'd4;
        wb_data[1023:512] = WB_WORD;
        tick();
        wb_valid = 1'b0;
        if (!ex_valid) $fatal(1, "entry did not issue after arb forwarding");
        if (ex_z0[511:0] !== WB_WORD) $fatal(1, "arb-forwarded word mismatch");
        ex_ready = 1'b1;
        tick();
        ex_ready = 1'b0;

        src_ready = 8'hEF;
        src_rob_idx[19:16] = 4'd7;
        src_reg_idx[24:20] = 5'd12;
        disp_valid = 1'b1;
        disp_rob_idx = 4'd10;
        tick();
        disp_valid = 1'b0;
        src_ready = 8'hFF;
        if (ex_valid) $fatal(1, "entry issued before retire-forwarded source was ready");

        retire_valid = 1'b1;
        retire_waddr = 5'd12;
        retire_wdata = RT_WORD;
        tick();
        retire_valid = 1'b0;
        if (!ex_valid) $fatal(1, "entry did not issue after retire forwarding");
        if (ex_z2[511:0] !== RT_WORD) $fatal(1, "retire-forwarded word mismatch");

        $finish;
    end
endmodule
