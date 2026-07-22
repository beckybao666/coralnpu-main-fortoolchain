`timescale 1ns / 1ps

module tb_matrix_lsu_remap_za_mem;
    reg          clk;
    reg          rst_n;
    reg          i_flush;
    reg          i_lsu_valid;
    reg  [71:0]  i_lsu_uop;
    reg  [3:0]   i_lsu_rob_idx;
    reg  [31:0]  i_lsu_addr;
    wire         o_lsu_ready;
    reg  [2047:0] i_store_data_z;
    reg  [63:0]  i_p_mask;

    wire         o_mem_req;
    wire         o_mem_we;
    wire [31:0]  o_mem_addr;
    wire [255:0] o_mem_wdata;
    wire [31:0]  o_mem_wstrb;
    wire         o_mem_last;
    reg          i_mem_gnt;
    reg          i_mem_valid;
    reg  [255:0] i_mem_rdata;
    reg          i_mem_last;
    reg          i_mem_fault_valid;
    reg  [31:0]  i_mem_fault_cause;

    wire         o_za_valid;
    wire         o_za_write;
    wire [71:0]  o_za_uop;
    wire [2047:0] o_za_wdata;
    wire [63:0]  o_za_p_mask;
    reg          i_za_ready;
    reg  [2047:0] i_za_rdata;

    wire         o_wb_we;
    wire [63:0]  o_wb_we_byte;
    wire [4:0]   o_wb_waddr;
    wire [2047:0] o_wb_wdata;
    wire [3:0]   o_wb_rob_idx;
    wire         o_wb_exception;
    wire [31:0]  o_wb_cause;
    wire [4:0]   o_wb_fflags;
    reg          i_lsu_hold;
    reg          i_wb_ack;

    reg          i_done_ready;
    wire         o_done_valid;
    wire [3:0]   o_done_rob_idx;
    wire         o_busy;

    localparam [6:0] FUNCT_LDR = 7'h06;
    localparam [6:0] FUNCT_STR = 7'h0C;

    matrix_backend_lsu_remap dut (
        .clk(clk),
        .rst_n(rst_n),
        .i_flush(i_flush),
        .i_lsu_valid(i_lsu_valid),
        .i_lsu_uop(i_lsu_uop),
        .i_lsu_rob_idx(i_lsu_rob_idx),
        .i_lsu_addr(i_lsu_addr),
        .o_lsu_ready(o_lsu_ready),
        .i_store_data_z(i_store_data_z),
        .i_p_mask(i_p_mask),
        .o_mem_req(o_mem_req),
        .o_mem_we(o_mem_we),
        .o_mem_addr(o_mem_addr),
        .o_mem_wdata(o_mem_wdata),
        .o_mem_wstrb(o_mem_wstrb),
        .o_mem_last(o_mem_last),
        .i_mem_gnt(i_mem_gnt),
        .i_mem_valid(i_mem_valid),
        .i_mem_rdata(i_mem_rdata),
        .i_mem_last(i_mem_last),
        .i_mem_fault_valid(i_mem_fault_valid),
        .i_mem_fault_cause(i_mem_fault_cause),
        .o_za_valid(o_za_valid),
        .o_za_write(o_za_write),
        .o_za_uop(o_za_uop),
        .o_za_wdata(o_za_wdata),
        .o_za_p_mask(o_za_p_mask),
        .i_za_ready(i_za_ready),
        .i_za_rdata(i_za_rdata),
        .o_wb_we(o_wb_we),
        .o_wb_we_byte(o_wb_we_byte),
        .o_wb_waddr(o_wb_waddr),
        .o_wb_wdata(o_wb_wdata),
        .o_wb_rob_idx(o_wb_rob_idx),
        .o_wb_exception(o_wb_exception),
        .o_wb_cause(o_wb_cause),
        .o_wb_fflags(o_wb_fflags),
        .i_lsu_hold(i_lsu_hold),
        .i_wb_ack(i_wb_ack),
        .i_done_ready(i_done_ready),
        .o_done_valid(o_done_valid),
        .o_done_rob_idx(o_done_rob_idx),
        .o_busy(o_busy)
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

    task automatic issue_uop(input [6:0] funct, input bit is_load);
        begin
            i_lsu_uop = 72'd0;
            i_lsu_uop[70:64] = funct;
            i_lsu_uop[37] = is_load;
            i_lsu_uop[36:35] = 2'b01;
            i_lsu_valid = 1'b1;
            tick();
            i_lsu_valid = 1'b0;
        end
    endtask

    initial begin
        rst_n = 1'b0;
        i_flush = 1'b0;
        i_lsu_valid = 1'b0;
        i_lsu_uop = 72'd0;
        i_lsu_rob_idx = 4'd3;
        i_lsu_addr = 32'h1000_0000;
        i_store_data_z = {2048{1'b1}};
        i_p_mask = 64'hFFFF_FFFF_FFFF_FFFF;
        i_mem_gnt = 1'b0;
        i_mem_valid = 1'b0;
        i_mem_rdata = 256'd0;
        i_mem_last = 1'b0;
        i_mem_fault_valid = 1'b0;
        i_mem_fault_cause = 32'd0;
        i_za_ready = 1'b1;
        i_za_rdata = 2048'd0;
        i_lsu_hold = 1'b0;
        i_wb_ack = 1'b1;
        i_done_ready = 1'b1;

        repeat (3) tick();
        rst_n = 1'b1;
        tick();

        issue_uop(FUNCT_LDR, 1'b1);
        check(o_mem_req && !o_mem_we, "LDR must request memory read");
        i_mem_gnt = 1'b1;
        tick();

        i_mem_gnt = 1'b0;
        i_mem_valid = 1'b1;
        i_mem_rdata = 256'h1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111;
        i_mem_last = 1'b0;
        tick();

        i_mem_valid = 1'b0;
        i_mem_last = 1'b0;
        i_mem_gnt = 1'b1;
        tick();

        i_mem_gnt = 1'b0;
        i_mem_valid = 1'b1;
        i_mem_rdata = 256'h2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222;
        i_mem_last = 1'b1;
        tick();

        i_mem_valid = 1'b0;
        i_mem_last = 1'b0;
        check(o_za_valid && o_za_write, "LDR must write ZA");
        check(!o_wb_we, "LDR must not write ZRF");
        check(o_za_wdata[255:0] == 256'h1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111_1111, "LDR beat 0 data mismatch");
        check(o_za_wdata[511:256] == 256'h2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222_2222, "LDR beat 1 data mismatch");
        tick();
        check(o_done_valid, "LDR must complete through done path");
        tick();

        i_za_rdata = 2048'd0;
        i_za_rdata[255:0] = 256'hAAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA;
        i_za_rdata[511:256] = 256'hBBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB;
        i_store_data_z = 2048'd0;
        i_store_data_z[255:0] = 256'hCCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC;

        issue_uop(FUNCT_STR, 1'b0);
        check(o_za_valid && !o_za_write, "STR must read ZA first");
        tick();

        check(o_mem_req && o_mem_we, "STR must request memory write beat 0");
        check(o_mem_wdata == 256'hAAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA_AAAA, "STR beat 0 must come from ZA");
        check(o_mem_wdata != 256'hCCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC_CCCC, "STR must not use ZRF store data");
        i_mem_gnt = 1'b1;
        tick();

        check(o_mem_req && o_mem_we, "STR must request memory write beat 1");
        check(o_mem_wdata == 256'hBBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB_BBBB, "STR beat 1 must come from ZA");
        check(o_mem_last, "STR beat 1 must be last for 1V");
        tick();
        i_mem_gnt = 1'b0;

        check(o_done_valid, "STR must complete through done path");
        check(!o_wb_we, "STR must not write ZRF");

        $display("PASS: matrix_backend_lsu_remap 06/0C use ZA path");
        $finish;
    end
endmodule
