`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

module matrix_backend_lsu_v2_top (
    input  logic         clk,                 // 全局时钟。
    input  logic         rstn,                // 低有效异步复位。

    input  logic         i_inst_valid,        // MatrixFrontEnd 输出的单条矩阵指令有效。
    input  logic [31:0]  i_inst_pc,           // 指令 PC，用于矩阵本地 ROB 和 SCore retirement 匹配。
    input  logic [31:0]  i_inst_inst,         // 原始 32-bit 指令，异常时回传 mtval。
    input  logic [2:0]   i_inst_frm,          // CSR frm，送 PE 浮点舍入控制。
    input  logic         i_global_flush,      // SCore 全局退休级 flush/kill，清空尚未全局提交的年轻矩阵指令。
    output logic         o_inst_ready,        // backend 可接收前端指令。
    output logic         o_flush,             // 精确异常 flush，清空前端队列和 backend 状态。

    output logic         o_mem_req_valid,     // Matrix LSU 对 SCore DBus 的 256-bit beat 请求有效。
    output logic         o_mem_req_write,     // 0=load 请求，1=store 请求。
    output logic [31:0]  o_mem_req_addr,      // 由本地 MSRF[Rn]+MSRF[Rm] 形成的物理地址。
    output logic [255:0] o_mem_req_data,      // store 当前 beat 写数据。
    output logic [31:0]  o_mem_req_wstrb,     // store 当前 beat byte strobe。
    output logic         o_mem_req_last,      // 当前访存 beat 是否为该 uop 最后一拍。
    input  logic         i_mem_req_ready,     // SCore DBus 桥接收当前请求。
    input  logic         i_lsu_valid,         // SCore DBus 桥返回 load beat 有效。
    input  logic [255:0] i_lsu_data,          // SCore DBus 桥返回的 256-bit load 数据。
    input  logic         i_lsu_last,          // SCore DBus 桥返回 load 最后一拍标志。
    input  logic         i_mem_fault_valid,   // SCore 侧地址保护/访存异常。
    input  logic [31:0]  i_mem_fault_cause,   // SCore 侧异常 cause。

    output logic         o_rd_valid,          // 兼容旧接口，固定不写 SCore XRF。
    output logic [4:0]   o_rd_addr,           // 兼容旧接口的地址占位。
    output logic [31:0]  o_rd_data,           // 兼容旧接口的数据占位。

    output logic         o_rob2rt_valid,      // 矩阵本地 ROB 头项完成，可进入 SCore retirement。
    output logic         o_rob2rt_w_valid,    // 完成事件是否携带 MOVA tile-to-vector 的 ZRF 写回摘要。
    output logic [4:0]   o_rob2rt_w_index,    // ZRF 目的寄存器号，不是 SCore XRF 地址。
    output logic [127:0] o_rob2rt_w_data,     // 给 SCore retirement 跟踪的低 128-bit 数据摘要。
    output logic [31:0]  o_rob2rt_uop_pc,     // 完成事件 PC。
    input  logic         i_rob2rt_ready,      // SCore retirement 队列反压，低时禁止本地 ROB pop。

    output logic         o_trap_valid,        // 退休阶段产生的精确异常有效。
    output logic [31:0]  o_trap_cause,        // 精确异常 cause。
    output logic [31:0]  o_trap_pc,           // 精确异常 PC。
    output logic [31:0]  o_trap_inst,         // 精确异常原始指令。
    output logic         o_idle,              // backend 全部队列、RS、ROB、LSU 空闲。
    output logic         o_fflags_valid,      // 浮点矩阵指令退休时 fflags 更新有效。
    output logic [4:0]   o_fflags_bits        // 退休时 OR 入 CSR fflags 的异常标志。
);

    // 本文件例化连接说明：
    // - u_decode：i_inst_* -> decode_uop_data/decode_valid，纯组合译码，注释中使用 SME 原指令名。
    // - u_dispatch：decode_uop_data -> compute/LSU/imm 三路；同时维护 MSRF/ZRF/PRF/ZA scoreboard。
    // - u_zrf/u_prf/u_msrf：矩阵核本地寄存器堆包装器；所有读写均在矩阵域内完成，不连接 SCore XRF。
    // - u_compute_rs：暂存 compute/MOVA/ZERO uop，等待 ZRF 生产者旁路或退休后再发射。
    // - u_compute：唯一例化 PE_ZA_Array 的执行适配层，负责 PE 计算、MOVA、ZERO、ZA 侧访问。
    // - u_lsu_rs：暂存 SME LD1/ST1/LDR/STR 访存 uop，并锁存 MSRF[Rn]+MSRF[Rm] 生成的地址。
    // - u_lsu：在 256-bit DBus beat 与 2048-bit ZA 窗口之间拆分/拼接，正常完成只标记 ROB done。
    // - u_arb：仲裁 compute/LSU 完成写回，并为共享 ZA mode/read/write 产生保护后的控制信号。
    // - u_rob/u_retire：本地 ROB 按序提交 MSRF/ZRF/ZA busy 清除和 SCore retirement 可见完成。
    //
    // 关键信号组说明：
    // - *_disp_*：dispatch 发往 RS 或 imm 完成路径的同周期握手与 uop。
    // - *_ex_*：RS 发往执行单元的已就绪 uop 和锁存后的源操作数。
    // - *_wb_*：执行/LSU/立即数完成后回填本地 ROB 的完成信息，不代表直接写物理寄存器。
    // - retire_*：ROB 头项送往 retire 的按序提交信息，物理 MSRF/ZRF 写口只在此阶段生效。

    // -------------------------------------------------------------------------
    // Decode / Dispatch
    // dispatch 同时承担本地 scoreboard：
    // - MSRF busy 保护 lim 写后的 Rn/Rm/Rs RAW。
    // - ZRF busy 保护 MOVA tile->vector 等 ZRF 写回。
    // - ZA busy 保护所有读/写 ZA 的指令按文档要求串行化。
    // -------------------------------------------------------------------------
    logic        decode_valid;
    logic [71:0] decode_uop_data;
    logic        dispatch_ready;

    logic        alloc_valid;
    logic [31:0] alloc_pc;
    logic [31:0] alloc_inst;
    logic [4:0]  alloc_rd_addr;
    logic [1:0]  alloc_vector_num;
    logic        alloc_is_custom2;
    logic        alloc_writes_msrf;
    logic        alloc_writes_zrf;
    logic        alloc_writes_prf;
    logic        alloc_touches_za;
    logic        alloc_ready;
    logic [3:0]  alloc_idx;

    logic        comp_disp_valid;
    logic [71:0] comp_disp_uop_data;
    logic [2:0]  comp_disp_frm;
    logic [3:0]  comp_disp_rob_idx;
    logic [7:0]  comp_disp_src_z_ready;
    logic [31:0] comp_disp_src_z_rob_idx;
    logic [39:0] comp_disp_src_z_reg_idx;
    logic        comp_disp_ready;

    logic        lsu_disp_valid;
    logic [71:0] lsu_disp_uop_data;
    logic [3:0]  lsu_disp_rob_idx;
    logic        lsu_disp_ready;

    logic        imm_wb_valid;
    logic [3:0]  imm_wb_rob_idx;
    logic [31:0] imm_wb_data;
    logic        imm_wb_exception;
    logic [31:0] imm_wb_cause;
    logic        imm_ready;

    logic        trap_flush;
    logic        trap_flush_d;
    logic        global_flush_d;
    logic        local_trap_flush;
    logic        global_kill_flush;

    logic        retire_msrf_we;
    logic [4:0]  retire_msrf_waddr;
    logic [31:0] retire_msrf_wdata;
    logic          retire_zrf_we;
    logic [63:0]   retire_zrf_we_byte;
    logic [4:0]    retire_zrf_waddr;
    logic [511:0]  retire_zrf_wdata;
    logic          retire_prf_we;
    logic [3:0]    retire_prf_waddr;
    logic [63:0]   retire_prf_wdata;
    logic          retire_za_commit_valid;

    // local_trap_flush 保持两个周期：当前矩阵退休异常周期和后一周期都禁止继续接收指令。
    // i_global_flush 来自 SCore 全局退休级 trap，也保持到后一周期，挡住 trap redirect 前后的旧路径残留发射。
    assign o_inst_ready = dispatch_ready && !trap_flush;
    assign o_flush = trap_flush;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            trap_flush_d <= 1'b0;
            global_flush_d <= 1'b0;
        end else begin
            trap_flush_d <= o_trap_valid;
            global_flush_d <= i_global_flush;
        end
    end

    assign local_trap_flush = o_trap_valid || trap_flush_d;
    assign global_kill_flush = i_global_flush || global_flush_d;
    assign trap_flush = global_kill_flush || local_trap_flush;

    matrix_backend_decode u_decode (
        .i_inst_valid (i_inst_valid),
        .i_inst       (i_inst_inst),
        .o_uop_valid  (decode_valid),
        .o_uop_data   (decode_uop_data)
    );

    matrix_backend_dispatch u_dispatch (
        .clk                 (clk),
        .rstn                (rstn),
        .i_flush             (trap_flush),
        .i_uop_valid         (decode_valid),
        .i_uop_data          (decode_uop_data),
        .i_inst_pc           (i_inst_pc),
        .i_inst_inst         (i_inst_inst),
        .i_uop_frm           (i_inst_frm),
        .o_decode_ready      (dispatch_ready),
        .o_alloc_valid       (alloc_valid),
        .o_alloc_pc          (alloc_pc),
        .o_alloc_inst        (alloc_inst),
        .o_alloc_rd_addr     (alloc_rd_addr),
        .o_alloc_vector_num  (alloc_vector_num),
        .o_alloc_is_custom2  (alloc_is_custom2),
        .o_alloc_writes_msrf (alloc_writes_msrf),
        .o_alloc_writes_zrf  (alloc_writes_zrf),
        .o_alloc_writes_prf  (alloc_writes_prf),
        .o_alloc_touches_za  (alloc_touches_za),
        .i_alloc_ready       (alloc_ready),
        .i_alloc_idx         (alloc_idx),
        .o_comp_valid        (comp_disp_valid),
        .o_comp_uop_data     (comp_disp_uop_data),
        .o_comp_frm          (comp_disp_frm),
        .o_comp_rob_idx      (comp_disp_rob_idx),
        .o_comp_src_z_ready  (comp_disp_src_z_ready),
        .o_comp_src_z_rob_idx(comp_disp_src_z_rob_idx),
        .o_comp_src_z_reg_idx(comp_disp_src_z_reg_idx),
        .i_comp_ready        (comp_disp_ready),
        .o_lsu_valid         (lsu_disp_valid),
        .o_lsu_uop_data      (lsu_disp_uop_data),
        .o_lsu_rob_idx       (lsu_disp_rob_idx),
        .i_lsu_ready         (lsu_disp_ready),
        .i_imm_ready         (imm_ready),
        .i_msrf_commit_valid (retire_msrf_we),
        .i_msrf_commit_addr  (retire_msrf_waddr),
        .i_zrf_commit_valid  (retire_zrf_we),
        .i_zrf_commit_addr   (retire_zrf_waddr),
        .i_prf_commit_valid  (retire_prf_we),
        .i_prf_commit_addr   (retire_prf_waddr[2:0]),
        .i_retire_commit_valid(o_rob2rt_valid),
        .i_za_commit_valid   (retire_za_commit_valid),
        .o_imm_wb_valid      (imm_wb_valid),
        .o_imm_wb_rob_idx    (imm_wb_rob_idx),
        .o_imm_wb_data       (imm_wb_data),
        .o_imm_wb_exception  (imm_wb_exception),
        .o_imm_wb_cause      (imm_wb_cause)
    );

    // -------------------------------------------------------------------------
    // Register file wrappers
    // 三类矩阵寄存器均为矩阵核本地资源：
    // ZRF: 32 x 512-bit，用于向量操作数和 MOVA tile->vector 写回。
    // PRF: 谓词寄存器，用于 ZA load/store 的 byte mask。
    // MSRF: 32 x 32-bit，保存矩阵专用标量地址/控制值。
    // -------------------------------------------------------------------------
    logic [71:0]   rf_read_uop_data;
    logic          rf_read_valid;
    logic [71:0]   zrf_read_uop_data;
    logic          zrf_read_valid;
    logic [1023:0] z_rdata0;
    logic [1023:0] z_rdata1;
    logic [1023:0] z_rdata2;
    logic [1023:0] z_rdata3;
    logic [63:0]   p_rdata_a;
    logic [63:0]   p_rdata_b;
    logic [31:0]   msrf_rdata_a;
    logic [31:0]   msrf_rdata_b;
    logic [31:0]   msrf_rdata_scalar;

    // compute 和 lsu 不会在同一条 uop 上同时发射；这里复用一组 MSRF/PRF 读地址。
    assign rf_read_valid    = comp_disp_valid || lsu_disp_valid;
    assign rf_read_uop_data = comp_disp_valid ? comp_disp_uop_data : lsu_disp_uop_data;

    wire [6:0] lsu_disp_funct = lsu_disp_uop_data[70:64];
    wire lsu_disp_is_zrf_store = lsu_disp_valid &&
        (lsu_disp_funct >= 7'h13) && (lsu_disp_funct <= 7'h17);
    wire lsu_disp_is_pstr = lsu_disp_valid && (lsu_disp_funct == 7'h18);

    // Register-store uops retain MSRF Rn/Rm in rs1/rs2 and carry Zt in rd.
    // Build a ZRF-only view without changing the uop seen by MSRF and PRF.
    always_comb begin
        zrf_read_uop_data = rf_read_uop_data;
        if (lsu_disp_is_zrf_store) begin
            zrf_read_uop_data[62:58] = lsu_disp_uop_data[52:48];
            zrf_read_uop_data[57:53] = 5'd0;
            zrf_read_uop_data[36:35] = 2'b01;
        end
    end
    assign zrf_read_valid = comp_disp_valid || lsu_disp_is_zrf_store;

    matrix_backend_zrf u_zrf (
        .clk          (clk),
        .rst_n        (rstn),
        .i_uop_valid  (zrf_read_valid),
        .i_uop_data   (zrf_read_uop_data),
        .o_z_rdata0   (z_rdata0),
        .o_z_rdata1   (z_rdata1),
        .o_z_rdata2   (z_rdata2),
        .o_z_rdata3   (z_rdata3),
        .i_z_we       (retire_zrf_we),
        .i_z_we_byte  (retire_zrf_we_byte),
        .i_z_waddr    (retire_zrf_waddr),
        .i_z_wdata    (retire_zrf_wdata)
    );

    matrix_backend_prf u_prf (
        .clk          (clk),
        .rst_n        (rstn),
        .i_uop_valid  (rf_read_valid),
        .i_uop_data   (rf_read_uop_data),
        .o_p_rdata_a  (p_rdata_a),
        .o_p_rdata_b  (p_rdata_b),
        .i_p_we       (retire_prf_we),
        .i_p_waddr    (retire_prf_waddr),
        .i_p_wdata    (retire_prf_wdata)
    );

    matrix_backend_msrf u_msrf (
        .clk                 (clk),
        .rst_n               (rstn),
        .i_uop_valid         (rf_read_valid),
        .i_uop_data          (rf_read_uop_data),
        .o_msrf_rdata_a      (msrf_rdata_a),
        .o_msrf_rdata_b      (msrf_rdata_b),
        .o_msrf_rdata_scalar (msrf_rdata_scalar),
        .i_we                (retire_msrf_we),
        .i_waddr             (retire_msrf_waddr),
        .i_wdata             (retire_msrf_wdata),
        .i_debug_ren         (1'b0),
        .i_debug_raddr       (5'd0),
        .o_debug_rdata       ()
    );

    // -------------------------------------------------------------------------
    // Compute path
    // compute RS 缓冲已发射的计算 uop，等待 ZRF producer 完成后再送入 PE/ZA 单元。
    // -------------------------------------------------------------------------
    logic          comp_ex_valid;
    logic [71:0]   comp_ex_uop;
    logic [2:0]    comp_ex_frm;
    logic [3:0]    comp_ex_rob_idx;
    logic [1023:0] comp_ex_src_z0;
    logic [1023:0] comp_ex_src_z1;
    logic [1023:0] comp_ex_src_z2;
    logic [1023:0] comp_ex_src_z3;
    logic [63:0]   comp_ex_src_pa;
    logic [63:0]   comp_ex_src_pb;
    logic [31:0]   comp_ex_src_scalar;
    logic          comp_ex_ready;
    logic          comp_rs_empty;

    logic          comp_wb_we;
    logic [255:0]  comp_wb_we_byte;
    logic [4:0]    comp_wb_waddr;
    logic [2047:0] comp_wb_wdata;
    logic [3:0]    comp_wb_rob_idx;
    logic          comp_wb_exception;
    logic [31:0]   comp_wb_cause;
    logic [4:0]    comp_wb_fflags;
    logic          comp_wb_ack;
    logic          comp_za_busy;

    logic          za_lsu_valid;
    logic          za_lsu_write;
    logic [71:0]   za_lsu_uop;
    logic [2047:0] za_lsu_wdata;
    logic [63:0]   za_lsu_p;
    logic          za_lsu_ready;
    logic [2047:0] za_lsu_rdata;
    logic          za_lsu_fire;
    logic          compute_za_active;
    logic          compute_za_mode_req;
    logic          compute_za_rd_req;
    logic          compute_za_wr_req;
    logic          arb_compute_or_ldr_mode;
    logic          arb_za_mode_hold;
    logic          arb_za_wr_en;
    logic          arb_za_rd_en;

    logic          arb_wb_valid;
    logic [3:0]    arb_wb_rob_idx;
    logic [4:0]    arb_wb_waddr;
    logic [2047:0] arb_wb_vector_data;
    logic [255:0]  arb_wb_we_byte;
    logic          arb_wb_exception;
    logic [31:0]   arb_wb_cause;
    logic [4:0]    arb_wb_fflags;

    matrix_compute_rs u_compute_rs (
        .clk             (clk),
        .rst_n           (rstn),
        .i_flush         (trap_flush),
        .i_disp_valid    (comp_disp_valid),
        .i_disp_uop      (comp_disp_uop_data),
        .i_disp_frm      (comp_disp_frm),
        .i_disp_rob_idx  (comp_disp_rob_idx),
        .i_src_z_ready   (comp_disp_src_z_ready),
        .i_src_z_rob_idx (comp_disp_src_z_rob_idx),
        .i_src_z_reg_idx (comp_disp_src_z_reg_idx),
        .o_disp_ready    (comp_disp_ready),
        .i_z_rdata0      (z_rdata0),
        .i_z_rdata1      (z_rdata1),
        .i_z_rdata2      (z_rdata2),
        .i_z_rdata3      (z_rdata3),
        .i_p_rdata_a     (p_rdata_a),
        .i_p_rdata_b     (p_rdata_b),
        .i_msrf_rdata    (msrf_rdata_scalar),
        .i_wb_valid      (arb_wb_valid),
        .i_wb_rob_idx    (arb_wb_rob_idx),
        .i_wb_waddr      (arb_wb_waddr),
        .i_wb_data       (arb_wb_vector_data),
        .i_wb_we_byte    (arb_wb_we_byte),
        .i_zrf_retire_valid(retire_zrf_we),
        .i_zrf_retire_waddr(retire_zrf_waddr),
        .i_zrf_retire_wdata(retire_zrf_wdata),
        .i_zrf_retire_we_byte(retire_zrf_we_byte),
        .o_ex_valid      (comp_ex_valid),
        .o_ex_uop        (comp_ex_uop),
        .o_ex_frm        (comp_ex_frm),
        .o_ex_rob_idx    (comp_ex_rob_idx),
        .o_ex_src_z0     (comp_ex_src_z0),
        .o_ex_src_z1     (comp_ex_src_z1),
        .o_ex_src_z2     (comp_ex_src_z2),
        .o_ex_src_z3     (comp_ex_src_z3),
        .o_ex_src_pa     (comp_ex_src_pa),
        .o_ex_src_pb     (comp_ex_src_pb),
        .o_ex_src_scalar (comp_ex_src_scalar),
        .i_ex_ready      (comp_ex_ready),
        .o_empty         (comp_rs_empty)
    );

    matrix_backend_compute_unit u_compute (
        .clk            (clk),
        .rst_n          (rstn),
        .i_flush        (trap_flush),
        .i_frm          (comp_ex_frm),
        .i_ex_valid     (comp_ex_valid),
        .i_ex_uop       (comp_ex_uop),
        .i_ex_rob_idx   (comp_ex_rob_idx),
        .i_src_z0       (comp_ex_src_z0),
        .i_src_z1       (comp_ex_src_z1),
        .i_src_z2       (comp_ex_src_z2),
        .i_src_z3       (comp_ex_src_z3),
        .i_src_pa       (comp_ex_src_pa),
        .i_src_pb       (comp_ex_src_pb),
        .i_src_scalar   (comp_ex_src_scalar),
        .o_ex_ready     (comp_ex_ready),
        .i_za_lsu_valid (za_lsu_valid),
        .i_za_lsu_write (za_lsu_write),
        .i_za_lsu_uop   (za_lsu_uop),
        .i_za_lsu_wdata (za_lsu_wdata),
        .i_za_lsu_p     (za_lsu_p),
        .o_za_lsu_ready (za_lsu_ready),
        .o_za_lsu_rdata (za_lsu_rdata),
        .o_compute_za_busy(comp_za_busy),
        .o_za_lsu_fire  (za_lsu_fire),
        .o_compute_za_active(compute_za_active),
        .o_compute_za_mode_req(compute_za_mode_req),
        .o_compute_za_rd_req(compute_za_rd_req),
        .o_compute_za_wr_req(compute_za_wr_req),
        .i_arb_compute_or_ldr_mode(arb_compute_or_ldr_mode),
        .i_arb_za_mode_hold(arb_za_mode_hold),
        .i_arb_za_wr_en(arb_za_wr_en),
        .i_arb_za_rd_en(arb_za_rd_en),
        .o_wb_we        (comp_wb_we),
        .o_wb_we_byte   (comp_wb_we_byte),
        .o_wb_waddr     (comp_wb_waddr),
        .o_wb_wdata     (comp_wb_wdata),
        .o_wb_rob_idx   (comp_wb_rob_idx),
        .o_wb_exception (comp_wb_exception),
        .o_wb_cause     (comp_wb_cause),
        .o_wb_fflags    (comp_wb_fflags),
        .i_wb_ack       (comp_wb_ack)
    );

    // -------------------------------------------------------------------------
    // LSU path.
    // Custom-2 中的 SME LDR/STR 以及 LD1/ST1 都是 ZA 访存：
    // - load: DBus 读回多个 256-bit beat，remap 拼成 2048-bit 后写 ZA。
    // - store: remap 先通过 PE_ZA_Array 读 ZA，再拆成多个 256-bit beat 写 DBus。
    // Chisel SCore 只负责把 MatrixCoreTop 的请求转到 DBus，不提供标量寄存器数据。
    // -------------------------------------------------------------------------
    logic          lsu_exec_valid;
    logic [71:0]   lsu_exec_uop;
    logic [3:0]    lsu_exec_rob_idx;
    logic [31:0]   lsu_exec_base_addr_rn;
    logic [31:0]   lsu_exec_offset_addr_rm;
    logic [31:0]   lsu_exec_za_base_scalar;
    logic [2047:0] lsu_exec_store_data_z;
    logic [2047:0] lsu_dispatch_store_data;
    logic [63:0]   lsu_exec_p_mask;
    logic          lsu_exec_ready;
    logic          lsu_rs_empty;

    logic          lsu_wb_we;
    logic [255:0]  lsu_wb_we_byte;
    logic [4:0]    lsu_wb_waddr;
    logic [2047:0] lsu_wb_wdata;
    logic [3:0]    lsu_wb_rob_idx;
    logic          lsu_wb_ack;
    logic          lsu_wb_exception;
    logic [31:0]   lsu_wb_cause;
    logic [4:0]    lsu_wb_fflags;
    logic          lsu_hold;
    logic          lsu_busy;
    logic          lsu_done_raw_valid;
    logic [3:0]    lsu_done_raw_rob_idx;
    logic          lsu_done_pending_valid;
    logic [3:0]    lsu_done_pending_rob_idx;
    logic          lsu_done_valid;
    logic [3:0]    lsu_done_rob_idx;

    // Snapshot either one ZRF vector or one predicate payload at dispatch.
    always_comb begin
        lsu_dispatch_store_data = {1536'd0, z_rdata0[511:0]};
        if (lsu_disp_is_pstr) begin
            lsu_dispatch_store_data = {1984'd0, p_rdata_a};
        end
    end

    matrix_lsu_rs u_lsu_rs (
        .clk                (clk),
        .rst_n              (rstn),
        .i_flush            (trap_flush),
        .i_disp_valid       (lsu_disp_valid),
        .i_disp_uop         (lsu_disp_uop_data),
        .i_disp_rob_idx     (lsu_disp_rob_idx),
        .o_disp_ready       (lsu_disp_ready),
        .i_base_addr_rn     (msrf_rdata_a),
        .i_offset_addr_rm   (msrf_rdata_b),
        .i_za_base_scalar   (msrf_rdata_scalar),
        // SME STR/ST1 的真实 store 数据由 lsu_remap 从 ZA 读出；这里不从 ZRF 取 store 数据。
        .i_store_data_z     (lsu_dispatch_store_data),
        .i_p_mask           (p_rdata_a),
        .o_lsu_valid        (lsu_exec_valid),
        .o_lsu_uop          (lsu_exec_uop),
        .o_lsu_rob_idx      (lsu_exec_rob_idx),
        .o_lsu_base_addr_rn    (lsu_exec_base_addr_rn),
        .o_lsu_offset_addr_rm  (lsu_exec_offset_addr_rm),
        .o_lsu_za_base_scalar  (lsu_exec_za_base_scalar),
        .o_lsu_store_data_z (lsu_exec_store_data_z),
        .o_lsu_p_mask       (lsu_exec_p_mask),
        .i_lsu_ready        (lsu_exec_ready),
        .o_empty            (lsu_rs_empty)
    );

    matrix_lsu u_lsu (
        .clk                     (clk),
        .rst_n                   (rstn),
        .i_flush                 (trap_flush),
        .i_lsu_rs_valid          (lsu_exec_valid),
        .o_lsu_rs_ready          (lsu_exec_ready),
        .i_lsu_rs_uop            (lsu_exec_uop),
        .i_lsu_rs_rob_idx        (lsu_exec_rob_idx),
        .i_lsu_rs_base_addr_rn   (lsu_exec_base_addr_rn),
        .i_lsu_rs_offset_addr_rm (lsu_exec_offset_addr_rm),
        .i_lsu_rs_za_base_scalar (lsu_exec_za_base_scalar),
        .i_lsu_rs_store_data_z   (lsu_exec_store_data_z),
        .i_lsu_p_mask            (lsu_exec_p_mask),
        .o_mem_req_valid         (o_mem_req_valid),
        .i_mem_req_ready         (i_mem_req_ready),
        .o_mem_req_write         (o_mem_req_write),
        .o_mem_req_addr          (o_mem_req_addr),
        .o_mem_req_data          (o_mem_req_data),
        .o_mem_req_wstrb         (o_mem_req_wstrb),
        .o_mem_req_last          (o_mem_req_last),
        .i_lsu_valid             (i_lsu_valid),
        .i_lsu_data              (i_lsu_data),
        .i_lsu_last              (i_lsu_last),
        .i_mem_fault_valid       (i_mem_fault_valid),
        .i_mem_fault_cause       (i_mem_fault_cause),
        .o_lsu_arb_wb_valid      (lsu_wb_we),
        .o_lsu_arb_wb_rob_idx    (lsu_wb_rob_idx),
        .o_lsu_arb_wb_waddr      (lsu_wb_waddr),
        .o_lsu_arb_wb_wdata      (lsu_wb_wdata),
        .o_lsu_arb_wb_we_byte    (lsu_wb_we_byte),
        .o_lsu_arb_wb_exception  (lsu_wb_exception),
        .o_lsu_arb_wb_cause      (lsu_wb_cause),
        .o_lsu_arb_wb_fflags     (lsu_wb_fflags),
        .i_lsu_arb_wb_ack        (lsu_wb_ack),
        .i_lsu_arb_hold          (lsu_hold),
        .o_lsu_rob_done_valid    (lsu_done_raw_valid),
        .o_lsu_rob_done_rob_idx  (lsu_done_raw_rob_idx),
        .i_lsu_rob_done_ready    (!lsu_done_pending_valid),
        .o_lsu_za_valid          (za_lsu_valid),
        .o_lsu_za_write          (za_lsu_write),
        .o_lsu_za_uop            (za_lsu_uop),
        .o_lsu_za_wdata          (za_lsu_wdata),
        .o_lsu_za_p_mask         (za_lsu_p),
        .i_lsu_za_ready          (za_lsu_ready),
        .i_lsu_za_rdata          (za_lsu_rdata),
        .o_lsu_busy              (lsu_busy)
    );

    // -------------------------------------------------------------------------
    // Writeback arbitration and ROB completion
    // arb 同时做两件事：
    // 1. compute/LSU 写回仲裁，生成 ROB complete。
    // 2. PE_ZA_Array mode/read/write enable 仲裁，确保 mode 翻转后一周期不写 ZA。
    // -------------------------------------------------------------------------
    matrix_backend_arb u_arb (
        .clk              (clk),
        .rst_n            (rstn),
        .i_flush          (trap_flush),
        .i_alu_we         (comp_wb_we),
        .i_alu_we_byte    (comp_wb_we_byte),
        .i_alu_waddr      (comp_wb_waddr),
        .i_alu_wdata      (comp_wb_wdata),
        .i_alu_rob_idx    (comp_wb_rob_idx),
        .i_alu_exception  (comp_wb_exception),
        .i_alu_cause      (comp_wb_cause),
        .i_alu_fflags     (comp_wb_fflags),
        .o_alu_ack        (comp_wb_ack),
        .i_lsu_we         (lsu_wb_we),
        .i_lsu_we_byte    (lsu_wb_we_byte),
        .i_lsu_waddr      (lsu_wb_waddr),
        .i_lsu_wdata      (lsu_wb_wdata),
        .i_lsu_rob_idx    (lsu_wb_rob_idx),
        .i_lsu_exception  (lsu_wb_exception),
        .i_lsu_cause      (lsu_wb_cause),
        .i_lsu_fflags     (lsu_wb_fflags),
        .o_lsu_ack        (lsu_wb_ack),
        .o_lsu_hold       (lsu_hold),
        .i_compute_za_active(compute_za_active),
        .i_compute_za_mode_req(compute_za_mode_req),
        .i_compute_za_rd_req(compute_za_rd_req),
        .i_compute_za_wr_req(compute_za_wr_req),
        .i_lsu_za_valid   (za_lsu_valid),
        .i_lsu_za_fire    (za_lsu_fire),
        .i_lsu_za_write   (za_lsu_write),
        .o_compute_or_ldr_mode(arb_compute_or_ldr_mode),
        .o_za_mode_hold   (arb_za_mode_hold),
        .o_za_wr_en       (arb_za_wr_en),
        .o_za_rd_en       (arb_za_rd_en),
        .o_wb_valid       (arb_wb_valid),
        .o_wb_rob_idx     (arb_wb_rob_idx),
        .o_wb_waddr       (arb_wb_waddr),
        .o_wb_vector_data (arb_wb_vector_data),
        .o_wb_we_byte     (arb_wb_we_byte),
        .o_wb_exception   (arb_wb_exception),
        .o_wb_cause       (arb_wb_cause),
        .o_wb_fflags      (arb_wb_fflags)
    );

    // ZA load/store 正常完成时不写 ZRF，也没有异常数据要回写，只需要标记 ROB 完成。
    // 如果同周期 arb 已有 compute/exception 写回，则把 LSU done 暂存一拍，避免丢完成。
    assign lsu_done_valid   = lsu_done_pending_valid || lsu_done_raw_valid;
    assign lsu_done_rob_idx = lsu_done_pending_valid ? lsu_done_pending_rob_idx : lsu_done_raw_rob_idx;
    assign imm_ready        = !arb_wb_valid && !lsu_done_valid;

    always_ff @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            lsu_done_pending_valid   <= 1'b0;
            lsu_done_pending_rob_idx <= 4'd0;
        end else if (trap_flush) begin
            lsu_done_pending_valid   <= 1'b0;
            lsu_done_pending_rob_idx <= 4'd0;
        end else begin
            if (lsu_done_pending_valid) begin
                if (!arb_wb_valid) begin
                    lsu_done_pending_valid <= 1'b0;
                end
            end else if (lsu_done_raw_valid && arb_wb_valid) begin
                lsu_done_pending_valid   <= 1'b1;
                lsu_done_pending_rob_idx <= lsu_done_raw_rob_idx;
            end
        end
    end

    logic         wb_valid;
    logic [3:0]   wb_idx;
    logic [31:0]  wb_scalar_data;
    logic [2047:0] wb_vector_data;
    logic [255:0]  wb_vector_we_byte;
    logic         wb_exception;
    logic [31:0]  wb_cause;
    logic [4:0]   wb_fflags;

    assign wb_valid       = arb_wb_valid || lsu_done_valid || imm_wb_valid;
    assign wb_idx         = arb_wb_valid ? arb_wb_rob_idx :
                            lsu_done_valid ? lsu_done_rob_idx : imm_wb_rob_idx;
    assign wb_scalar_data = imm_wb_valid ? imm_wb_data : 32'd0;
    assign wb_vector_data = arb_wb_valid ? arb_wb_vector_data : 2048'd0;
    assign wb_vector_we_byte = arb_wb_valid ? arb_wb_we_byte : 256'd0;
    assign wb_exception   = arb_wb_valid ? arb_wb_exception :
                            (imm_wb_valid ? imm_wb_exception : 1'b0);
    assign wb_cause       = arb_wb_valid ? arb_wb_cause :
                            (imm_wb_valid ? imm_wb_cause : 32'd0);
    assign wb_fflags      = arb_wb_valid ? arb_wb_fflags : 5'd0;

    // -------------------------------------------------------------------------
    // ROB and retire
    // 本地 ROB 保存矩阵指令的 pc/原始指令/目标寄存器/异常状态。
    // retire 单元按序提交 MSRF/ZRF/ZA busy 清除和 SCore retirement buffer 完成信号。
    // -------------------------------------------------------------------------
    logic         retire_valid;
    logic [4:0]   retire_rd_addr;
    logic [1:0]   retire_vector_num;
    logic [31:0]  retire_scalar_data;
    logic [2047:0] retire_vector_data;
    logic [255:0]  retire_vector_we_byte;
    logic [31:0]  retire_pc;
    logic [31:0]  retire_inst;
    logic         retire_exception;
    logic [31:0]  retire_cause;
    logic [4:0]   retire_fflags;
    logic         retire_is_custom2;
    logic         retire_writes_msrf;
    logic         retire_writes_zrf;
    logic         retire_writes_prf;
    logic         retire_touches_za;
    logic         retire_ready;
    logic         rob_empty;

    matrix_backend_rob #(
        .ROB_DEPTH(16),
        .ROB_IDX_W(4)
    ) u_rob (
        .clk                  (clk),
        .rstn                 (rstn),
        .i_flush              (trap_flush),
        .i_alloc_valid        (alloc_valid),
        .i_alloc_pc           (alloc_pc),
        .i_alloc_inst         (alloc_inst),
        .i_alloc_rd_addr      (alloc_rd_addr),
        .i_alloc_vector_num   (alloc_vector_num),
        .i_alloc_is_custom2   (alloc_is_custom2),
        .i_alloc_writes_msrf  (alloc_writes_msrf),
        .i_alloc_writes_zrf   (alloc_writes_zrf),
        .i_alloc_writes_prf   (alloc_writes_prf),
        .i_alloc_touches_za   (alloc_touches_za),
        .o_alloc_ready        (alloc_ready),
        .o_alloc_idx          (alloc_idx),
        .o_empty              (rob_empty),
        .i_wb_valid           (wb_valid),
        .i_wb_idx             (wb_idx),
        .i_wb_scalar_data     (wb_scalar_data),
        .i_wb_vector_data     (wb_vector_data),
        .i_wb_vector_we_byte  (wb_vector_we_byte),
        .i_wb_exception       (wb_exception),
        .i_wb_cause           (wb_cause),
        .i_wb_fflags          (wb_fflags),
        .o_retire_valid       (retire_valid),
        .o_retire_rd_addr     (retire_rd_addr),
        .o_retire_vector_num  (retire_vector_num),
        .o_retire_scalar_data (retire_scalar_data),
        .o_retire_vector_data (retire_vector_data),
        .o_retire_vector_we_byte(retire_vector_we_byte),
        .o_retire_pc          (retire_pc),
        .o_retire_inst        (retire_inst),
        .o_retire_exception   (retire_exception),
        .o_retire_cause       (retire_cause),
        .o_retire_fflags      (retire_fflags),
        .o_retire_is_custom2  (retire_is_custom2),
        .o_retire_writes_msrf (retire_writes_msrf),
        .o_retire_writes_zrf  (retire_writes_zrf),
        .o_retire_writes_prf  (retire_writes_prf),
        .o_retire_touches_za  (retire_touches_za),
        .i_retire_ready       (retire_ready)
    );

    matrix_backend_retire u_retire (
        .clk                  (clk),
        .rstn                 (rstn),
        .i_flush              (trap_flush),
        .i_kill_flush         (global_kill_flush),
        .i_retire_valid       (retire_valid),
        .i_retire_rd_addr     (retire_rd_addr),
        .i_retire_vector_num  (retire_vector_num),
        .i_retire_scalar_data (retire_scalar_data),
        .i_retire_vector_data (retire_vector_data),
        .i_retire_vector_we_byte(retire_vector_we_byte),
        .i_retire_pc          (retire_pc),
        .i_retire_inst        (retire_inst),
        .i_retire_exception   (retire_exception),
        .i_retire_cause       (retire_cause),
        .i_retire_fflags      (retire_fflags),
        .i_retire_is_custom2  (retire_is_custom2),
        .i_retire_writes_msrf (retire_writes_msrf),
        .i_retire_writes_zrf  (retire_writes_zrf),
        .i_retire_writes_prf  (retire_writes_prf),
        .i_retire_touches_za  (retire_touches_za),
        .i_rob2rt_ready       (i_rob2rt_ready),     // SCore retirement 队列反压，禁止完成事件丢失。
        .o_retire_ready       (retire_ready),
        .o_za_commit_valid    (retire_za_commit_valid),
        .o_rd_valid           (o_rd_valid),
        .o_rd_addr            (o_rd_addr),
        .o_rd_data            (o_rd_data),
        .o_msrf_we            (retire_msrf_we),
        .o_msrf_waddr         (retire_msrf_waddr),
        .o_msrf_wdata         (retire_msrf_wdata),
        .o_zrf_we             (retire_zrf_we),
        .o_zrf_we_byte        (retire_zrf_we_byte),
        .o_zrf_waddr          (retire_zrf_waddr),
        .o_zrf_wdata          (retire_zrf_wdata),
        .o_prf_we             (retire_prf_we),
        .o_prf_waddr          (retire_prf_waddr),
        .o_prf_wdata          (retire_prf_wdata),
        .o_rob2rt_valid       (o_rob2rt_valid),
        .o_rob2rt_w_valid     (o_rob2rt_w_valid),
        .o_rob2rt_w_index     (o_rob2rt_w_index),
        .o_rob2rt_w_data      (o_rob2rt_w_data),
        .o_rob2rt_uop_pc      (o_rob2rt_uop_pc),
        .o_trap_valid         (o_trap_valid),
        .o_trap_cause         (o_trap_cause),
        .o_trap_pc            (o_trap_pc),
        .o_trap_inst          (o_trap_inst),
        .o_fflags_valid       (o_fflags_valid),
        .o_fflags_bits        (o_fflags_bits)
    );

/*
    // idle 供 SCore 精确异常/取指 fault 判断使用：只有前端、RS、执行、LSU、ROB 全空才为 1。
    assign o_idle = !i_inst_valid &&
    // idle 供 SCore 判断矩阵核是否完全空闲：前端、RS、执行、LSU、ROB 全空才为 1。
    assign o_idle = !i_inst_valid &&
*/
    assign o_idle = !i_inst_valid &&
                    !decode_valid &&
                    comp_rs_empty &&
                    lsu_rs_empty &&
                    !comp_ex_valid &&
                    !comp_za_busy &&
                    !comp_wb_we &&
                    !lsu_exec_valid &&
                    !lsu_busy &&
                    !lsu_wb_we &&
                    !arb_wb_valid &&
                    !lsu_done_valid &&
                    !imm_wb_valid &&
                    rob_empty;

endmodule
