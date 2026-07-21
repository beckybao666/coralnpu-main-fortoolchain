`timescale 1ns/1ps
// Copyright 2024
// Matrix Co-processor Integration

// compute 执行单元。
// 统一拥有 PE_ZA_Array 实例，因此所有 PE 计算、SME MOVA ZA<->ZRF、SME ZERO、ZA load/store
// 最终都通过本模块访问同一个物理 ZA。外部 arb 只提供 mode/read/write enable，
// 本模块负责在 mode 保护期内停止接收会影响 ZA 的新操作。
// 端口/信号说明：
// - i_ex_*：compute RS 发来的已就绪计算/SME MOVA/SME ZERO uop 和 ROB idx。
// - i_src_z*：本地 ZRF 读出的最多 4 个 1024-bit 源窗口，内部拆成 PE 需要的 512-bit 向量。
// - i_src_pa/pb：本地 PRF 读出的谓词掩码。
// - i_src_scalar：本地 MSRF[Rs/Rv] 读数，用作 ZA slice 基址或矩阵内部标量控制，不来自 SCore XRF。
// - i_za_lsu_* / o_za_lsu_*：LSU remap 访问 ZA 的侧口，load 写 ZA，store 读 ZA。
// - i_arb_*：backend arbiter 输出的共享 ZA mode/read/write 许可，mode guard 期间禁止新 ZA 操作。
// - o_wb_*：计算/MOVA tile-to-vector/异常完成后回填本地 ROB 的完成信息。
module matrix_backend_compute_unit (
    input  wire                  clk,       // 全局时钟。
    input  wire                  rst_n,     // 低有效异步复位。
    input  wire                  i_flush,   // 精确异常 flush，清空执行状态。
    input  wire [2:0]            i_frm,     // CSR frm，译码成 PE FPCR 舍入模式。

    // Interface from Compute Reservation Station
    input  wire                  i_ex_valid,   // compute RS 队头 uop 有效。
    input  wire [71:0]           i_ex_uop,     // 72-bit 计算/MOVA/ZERO uop。
    input  wire [3:0]            i_ex_rob_idx, // 当前 uop 对应 ROB idx。

    // Source operands from local ZRF/PRF/MSRF。
    // i_src_scalar 来自矩阵本地 MSRF[Rs/Rv]，不是 SCore 标量寄存器。
    input  wire [1023:0]         i_src_z0,     // ZRF 源窗口 0，通常含 Zn/Zm 单向量。
    input  wire [1023:0]         i_src_z1,     // ZRF 源窗口 1，通常含 Zn 的后续向量。
    input  wire [1023:0]         i_src_z2,     // ZRF 源窗口 2，通常含 Zm 的向量组。
    input  wire [1023:0]         i_src_z3,     // ZRF 源窗口 3，通常含 Zm 的后续向量。
    input  wire [63:0]           i_src_pa,     // Pm/Pg 谓词掩码。
    input  wire [63:0]           i_src_pb,     // Pn 谓词掩码。
    input  wire [31:0]           i_src_scalar, // MSRF[Rs/Rv] 读数。

    output wire                  o_ex_ready,   // 本模块可接收 compute RS 队头。

    // LSU side ZA access。LSU remap 通过此侧口读/写 ZA。
    // store 先读 ZA，load 收齐 DBus beat 后写 ZA。
    input  wire                  i_za_lsu_valid, // LSU remap 请求访问 ZA。
    input  wire                  i_za_lsu_write, // 1=LSU load 写 ZA，0=LSU store 读 ZA。
    input  wire [71:0]           i_za_lsu_uop,   // LSU 侧访问 ZA 使用的访存 uop。
    input  wire [2047:0]         i_za_lsu_wdata, // LSU load 拼接后的 ZA 写数据。
    input  wire [63:0]           i_za_lsu_p,     // LSU 侧谓词掩码。
    output wire                  o_za_lsu_ready, // 本模块可接受 LSU 侧 ZA 请求。
    output wire [2047:0]         o_za_lsu_rdata, // LSU store 从 ZA 读出的 2048-bit 数据。
    output wire                  o_compute_za_busy,     // compute 侧 ZA/PE 正忙。
    output wire                  o_za_lsu_fire,         // LSU 侧 ZA 请求本周期被接收。
    output wire                  o_compute_za_active,   // PE 计算路径正在或即将访问 ZA。
    output wire                  o_compute_za_mode_req, // compute 侧请求 loader/router mode。
    output wire                  o_compute_za_rd_req,   // compute 侧请求读 ZA。
    output wire                  o_compute_za_wr_req,   // compute 侧请求写 ZA。

    // ZA mode/read/write enable 由 backend arbiter 统一控制。
    // 当 i_arb_za_mode_hold=1 时，说明 mode 正在翻转或刚翻转，不能启动 ZA 操作。
    input  wire                  i_arb_compute_or_ldr_mode, // 送 PE_ZA_Array 的 mode：0=compute，1=loader。
    input  wire                  i_arb_za_mode_hold,        // mode 翻转保护窗口。
    input  wire                  i_arb_za_wr_en,            // 受 arb 保护后的 ZA 写使能。
    input  wire                  i_arb_za_rd_en,            // 受 arb 保护后的 ZA 读使能。

    // Completion Interface to Writeback Arbiter / ROB
    output reg                   o_wb_we,        // compute/MOVA 完成回填 ROB 有效。
    output reg  [255:0]          o_wb_we_byte,   // ZRF byte 写使能语义，退休时使用。
    output reg  [4:0]            o_wb_waddr,     // 完成结果目的 ZRF 地址。
    output reg  [2047:0]         o_wb_wdata,     // 完成结果数据窗口。
    output reg  [3:0]            o_wb_rob_idx,   // 完成结果对应 ROB idx。
    output reg                   o_wb_exception, // PE/非法执行异常标志。
    output reg  [31:0]           o_wb_cause,     // PE/非法执行异常 cause。
    output reg  [4:0]            o_wb_fflags,    // PE 浮点异常标志。
    input  wire                  i_wb_ack        // arb 已接收当前完成。
);

    localparam [3:0] COMPUTE_LATENCY = 4'd8;
    localparam [6:0] FUNCT_ILLEGAL = 7'h7F;
    localparam       PE_INNER_PRODUCT = 1'b0;
    localparam       PE_OUTER_PRODUCT = 1'b1;

    wire [6:0] uop_funct      = i_ex_uop[70:64];
    wire       uop_inst_type  = i_ex_uop[63];
    wire [4:0] uop_rd         = i_ex_uop[52:48];
    wire [4:0] uop_rs3        = i_ex_uop[47:43];
    wire       uop_v_h        = i_ex_uop[42];
    wire [2:0] uop_precision  = i_ex_uop[41:39];
    wire       uop_widening   = i_ex_uop[38];
    wire       uop_sub        = i_ex_uop[37];
    wire [1:0] uop_vector_num = i_ex_uop[36:35];
    wire [5:0] uop_base_slice = i_ex_uop[34:29];
    wire [5:0] uop_bias_slice = i_ex_uop[28:23];
    wire [11:0] uop_imm       = i_ex_uop[22:11];
    wire       uop_pe_num_of_vector_group = i_ex_uop[3];
    wire [1:0] uop_pe_vector_group_num    = i_ex_uop[2:1];

    wire [6:0] za_uop_funct      = i_za_lsu_uop[70:64];
    wire       za_uop_v_h        = i_za_lsu_uop[42];
    wire [2:0] za_uop_precision  = i_za_lsu_uop[41:39];
    wire [1:0] za_uop_vector_num = i_za_lsu_uop[36:35];
    wire [5:0] za_uop_base_slice = i_za_lsu_uop[34:29];
    wire [5:0] za_uop_bias_slice = i_za_lsu_uop[28:23];
    wire [4:0] za_uop_rd         = i_za_lsu_uop[52:48];
    wire [11:0] za_uop_imm       = i_za_lsu_uop[22:11];

    wire is_xzerot = uop_inst_type && (uop_funct == 7'h3B);
    wire writes_zrf =
        !uop_inst_type && ((uop_funct == 7'h13) || (uop_funct == 7'h14) ||
                           (uop_funct == 7'h15) || (uop_funct == 7'h16) ||
                           (uop_funct == 7'h17) ||
                           (uop_funct == 7'h31) || (uop_funct == 7'h32) ||
                           (uop_funct == 7'h33) || (uop_funct == 7'h34) ||
                           (uop_funct == 7'h39));
    wire mova_vector_to_tile =
        !uop_inst_type && ((uop_funct == 7'h18) || (uop_funct == 7'h19) ||
                           (uop_funct == 7'h1A) || (uop_funct == 7'h1B) ||
                           (uop_funct == 7'h1C) ||
                           (uop_funct == 7'h35) || (uop_funct == 7'h36) ||
                           (uop_funct == 7'h37) || (uop_funct == 7'h38) ||
                           (uop_funct == 7'h3A));
    wire normal_compute = !uop_inst_type && (uop_funct != FUNCT_ILLEGAL) &&
                          !writes_zrf && !mova_vector_to_tile;
    wire za_router_op = writes_zrf || mova_vector_to_tile;
    wire za_affecting_op = za_router_op || normal_compute || is_xzerot;

    reg        ex_busy;
    reg [3:0]  latency_count;
    reg        pending_writes_zrf;
    reg        pending_normal_compute;
    reg [4:0]  pending_rd;
    reg [3:0]  pending_rob;
    reg [2047:0] pending_vector_data;
    reg [255:0] pending_vector_we_byte;

    reg        pe_compute_mode_q;
    reg [2:0]  pe_precision_q;
    reg        pe_widening_q;
    reg        pe_sub_q;
    reg        pe_zm_signed_q;
    reg        pe_zn_signed_q;
    reg        pe_num_of_vector_group_q;
    reg [1:0]  pe_vector_group_num_q;
    reg [4:0]  pe_rd_q;
    reg [5:0]  pe_base_slice_q;
    reg [31:0] pe_scalar_q;
    reg [511:0] pe_vec_a0_q;
    reg [511:0] pe_vec_a1_q;
    reg [511:0] pe_vec_a2_q;
    reg [511:0] pe_vec_a3_q;
    reg [511:0] pe_vec_b0_q;
    reg [511:0] pe_vec_b1_q;
    reg [511:0] pe_vec_b2_q;
    reg [511:0] pe_vec_b3_q;
    reg [63:0] pe_pa_q;
    reg [63:0] pe_pb_q;
    reg [19:0] pe_fpcr_q;

    // 对会访问 ZA 的操作，必须等待 arb 的 mode guard 结束后才能真正 fire。
    assign o_ex_ready     = !i_flush && !ex_busy && !o_wb_we && !(i_arb_za_mode_hold && za_affecting_op);
    assign o_za_lsu_ready = !i_flush && !ex_busy && !o_wb_we && !i_ex_valid;

    wire ex_fire  = i_ex_valid && o_ex_ready;
    wire za_fire  = i_za_lsu_valid && o_za_lsu_ready;
    assign o_compute_za_busy = !i_flush && (ex_busy || ex_fire);
    assign o_za_lsu_fire = za_fire;
    assign o_compute_za_active = !i_flush && (pending_normal_compute || (i_ex_valid && (normal_compute || is_xzerot)));
    assign o_compute_za_mode_req = !i_flush && i_ex_valid && za_router_op;
    assign o_compute_za_rd_req = ex_fire && writes_zrf;
    assign o_compute_za_wr_req = ex_fire && mova_vector_to_tile;

    // MOVA vector->tile 写 ZA 时，将最多 4 个 512-bit Z 寄存器打包成 ZA loader 窗口。
    wire [2047:0] ex_ldr_vector = {i_src_z1[1023:512], i_src_z1[511:0],
                                   i_src_z0[1023:512], i_src_z0[511:0]};

    wire [511:0] vec_a0 = i_src_z0[511:0];
    wire [511:0] vec_a1 = i_src_z0[1023:512];
    wire [511:0] vec_a2 = i_src_z1[511:0];
    wire [511:0] vec_a3 = i_src_z1[1023:512];
    wire [511:0] vec_b0 = i_src_z2[511:0];
    wire [511:0] vec_b1 = i_src_z2[1023:512];
    wire [511:0] vec_b2 = i_src_z3[511:0];
    wire [511:0] vec_b3 = i_src_z3[1023:512];

    wire [2047:0] pe_ldr_rdata;
    wire [127:0]  pe_za_array [0:15][0:15];
    wire [3:0]    pe_exception;

    // frm -> PE FPCR 舍入模式译码。该组合逻辑等价于原 helper 逻辑：
    // RNE=0、RTZ=3、RDN=2、RUP=1，其余动态舍入编码先按 RNE 处理。
    logic [1:0] frm_rmode_dec;              // i_frm 对应的 PE 舍入模式字段。

    // SME/SME2 计算类 funct7 的组合译码结果，直接驱动 PE 配置或进入流水寄存器。
    logic       uop_compute_mode_dec;       // 0=外积/加法类，1=内积/点积类 PE mode。
    logic       uop_zm_signed_dec;          // Zm 操作数是否按有符号解释。
    logic       uop_zn_signed_dec;          // Zn 操作数是否按有符号解释。

    // ZA loader/router 组合译码结果。uop_bias_slice 非 0 时，后续会强制 ZA.B。
    logic [2:0] ldr_tile_type_dec;          // SME LD1/ST1/MOVA 对应的 ZA.B/H/S/D/Q 类型。
    logic       ldr_uses_imm_tile_dec;      // 部分 MOVA tile-to-vector 用 imm[3:0] 选择 ZA tile。
    logic [3:0] ldr_da_dec;                 // 送入 PE_ZA_Array loader 的目标/源 ZA tile 编号。

    logic [1:0] ldr_vector_num_dec;         // 送 ZA_Array_Ldr 的向量数量编码。

    // PE 异常映射到 RISC-V fflags：NV/DZ/OF/UF/NX 中 DZ 当前没有 PE 输入，固定 0。
    wire [4:0] pe_fflags_dec = {pe_exception[3], 1'b0, pe_exception[2], pe_exception[1], pe_exception[0]};

    always_comb begin
        case (i_frm)
            3'd0:    frm_rmode_dec = 2'd0; // RNE
            3'd1:    frm_rmode_dec = 2'd3; // RTZ
            3'd2:    frm_rmode_dec = 2'd2; // RDN
            3'd3:    frm_rmode_dec = 2'd1; // RUP
            default: frm_rmode_dec = 2'd0; // DYN/保留编码先按 RNE 处理
        endcase
    end

    always_comb begin
        case (uop_funct)
            7'h1D, 7'h1E, 7'h1F, 7'h20, 7'h21, 7'h22,
            7'h23, 7'h24, 7'h25, 7'h26, 7'h27, 7'h28,
            7'h29, 7'h2A, 7'h2B, 7'h2C, 7'h2D, 7'h2E,
            7'h2F, 7'h30: uop_compute_mode_dec = PE_INNER_PRODUCT; // SME FDOT/FMLA/SDOT/UDOT/SMLAL/UMLAL
            default:      uop_compute_mode_dec = PE_OUTER_PRODUCT; // SME ADDHA/ADDVA/FMOPA/SMOPA/UMOPA/MOVA
        endcase
    end

    always_comb begin
        case (uop_funct)
            7'h0D, 7'h0E,                 // SME SUMOPA/SUMOPS: Zm unsigned
            7'h0F, 7'h10,                 // SME UMOPA/UMOPS: Zn/Zm unsigned
            7'h27, 7'h28,                 // SME UDOT: unsigned INT8 dot
            7'h2D, 7'h2E,                 // SME UMLAL/UMLSL
            7'h2F, 7'h30:                 // SME UMLALL/UMLSL
                uop_zm_signed_dec = 1'b0;
            default:
                uop_zm_signed_dec = 1'b1;
        endcase
    end

    always_comb begin
        case (uop_funct)
            7'h0F, 7'h10,                 // SME UMOPA/UMOPS: Zn/Zm unsigned
            7'h11, 7'h12,                 // SME USMOPA/USMOPS: Zn unsigned
            7'h27, 7'h28,                 // SME UDOT: unsigned INT8 dot
            7'h2D, 7'h2E,                 // SME UMLAL/UMLSL
            7'h2F, 7'h30:                 // SME UMLALL/UMLSL
                uop_zn_signed_dec = 1'b0;
            default:
                uop_zn_signed_dec = 1'b1;
        endcase
    end

    wire [19:0] fpcr_from_frm = {1'b0, 1'b0, 1'b0,
                                 frm_rmode_dec,
                                 15'd0};

    wire compute_launch = ex_fire && normal_compute;
    wire ldr_ex_launch  = ex_fire && za_router_op;

    wire        pe_compute_mode =
        compute_launch ? uop_compute_mode_dec :
        (pending_normal_compute ? pe_compute_mode_q : PE_INNER_PRODUCT);
    wire [2:0]  pe_precision =
        compute_launch ? uop_precision :
        (pending_normal_compute ? pe_precision_q : 3'd0);
    wire        pe_widening =
        compute_launch ? uop_widening :
        (pending_normal_compute ? pe_widening_q : 1'b0);
    wire        pe_sub =
        compute_launch ? uop_sub :
        (pending_normal_compute ? pe_sub_q : 1'b1);
    wire        pe_zm_signed =
        compute_launch ? uop_zm_signed_dec :
        (pending_normal_compute ? pe_zm_signed_q : 1'b1);
    wire        pe_zn_signed =
        compute_launch ? uop_zn_signed_dec :
        (pending_normal_compute ? pe_zn_signed_q : 1'b1);
    wire        pe_num_of_vector_group =
        compute_launch ? uop_pe_num_of_vector_group :
        (pending_normal_compute ? pe_num_of_vector_group_q : 1'b0);
    wire [1:0]  pe_vector_group_num =
        compute_launch ? uop_pe_vector_group_num :
        (pending_normal_compute ? pe_vector_group_num_q : 2'd0);
    wire [4:0]  pe_rd =
        compute_launch ? uop_rd :
        (pending_normal_compute ? pe_rd_q : 5'd0);
    wire [5:0]  pe_base_slice =
        compute_launch ? uop_base_slice :
        (pending_normal_compute ? pe_base_slice_q : 6'd0);
    wire [31:0] pe_scalar =
        compute_launch ? i_src_scalar :
        (pending_normal_compute ? pe_scalar_q : 32'd0);
    wire [511:0] pe_vec_a0 = compute_launch ? vec_a0 : (pending_normal_compute ? pe_vec_a0_q : 512'd0);
    wire [511:0] pe_vec_a1 = compute_launch ? vec_a1 : (pending_normal_compute ? pe_vec_a1_q : 512'd0);
    wire [511:0] pe_vec_a2 = compute_launch ? vec_a2 : (pending_normal_compute ? pe_vec_a2_q : 512'd0);
    wire [511:0] pe_vec_a3 = compute_launch ? vec_a3 : (pending_normal_compute ? pe_vec_a3_q : 512'd0);
    wire [511:0] pe_vec_b0 = compute_launch ? vec_b0 : (pending_normal_compute ? pe_vec_b0_q : 512'd0);
    wire [511:0] pe_vec_b1 = compute_launch ? vec_b1 : (pending_normal_compute ? pe_vec_b1_q : 512'd0);
    wire [511:0] pe_vec_b2 = compute_launch ? vec_b2 : (pending_normal_compute ? pe_vec_b2_q : 512'd0);
    wire [511:0] pe_vec_b3 = compute_launch ? vec_b3 : (pending_normal_compute ? pe_vec_b3_q : 512'd0);
    // PRF read-port semantics: i_src_pa is Pm/Pg and i_src_pb is Pn.
    // PE outer-product semantics: A/row is Zn masked by Pn, B/col is Zm masked by Pm/Pg.
    wire [63:0]  pe_pred_a = i_src_pb;
    wire [63:0]  pe_pred_b = i_src_pa;
    wire [63:0]  pe_pa     = compute_launch ? pe_pred_a : (pending_normal_compute ? pe_pa_q : 64'd0);
    wire [63:0]  pe_pb     = compute_launch ? pe_pred_b : (pending_normal_compute ? pe_pb_q : 64'd0);
    wire [19:0]  pe_exception_handling =
        compute_launch ? fpcr_from_frm :
        (pending_normal_compute ? pe_fpcr_q : 20'd0);

    function automatic [5:0] mova_group_addr_step;
        input [6:0] funct;
        input [1:0] vector_num;
        begin
            if (vector_num == 2'b11) begin
                case (funct)
                    7'h39, 7'h3A: begin
                        mova_group_addr_step = 6'd16;
                    end
                    7'h31, 7'h32, 7'h33, 7'h34,
                    7'h35, 7'h36, 7'h37, 7'h38: begin
                        mova_group_addr_step = 6'd1;
                    end
                    default: mova_group_addr_step = 6'd0;
                endcase
            end else begin
                mova_group_addr_step = 6'd0;
            end
        end
    endfunction

    function automatic [63:0] mova_pg_to_zrf_we_byte;
        input [2:0] tile_type;
        input [63:0] p;
        integer m;
        begin
            mova_pg_to_zrf_we_byte = 64'd0;
            for (m = 0; m < 16; m = m + 1) begin
                case (tile_type)
                    3'b000: mova_pg_to_zrf_we_byte[m*4 +: 4] = p[m*4 +: 4];
                    3'b001: mova_pg_to_zrf_we_byte[m*4 +: 4] = {p[m*4+2], p[m*4+2], p[m*4], p[m*4]};
                    3'b010: mova_pg_to_zrf_we_byte[m*4 +: 4] = {4{p[m*4]}};
                    3'b011: mova_pg_to_zrf_we_byte[m*4 +: 4] = {4{p[(m/2)*8]}};
                    3'b100: mova_pg_to_zrf_we_byte[m*4 +: 4] = {4{p[(m/4)*16]}};
                    default: mova_pg_to_zrf_we_byte[m*4 +: 4] = 4'hF;
                endcase
            end
        end
    endfunction

    wire [6:0]   ldr_funct      = za_fire ? za_uop_funct      : (ldr_ex_launch ? uop_funct      : 7'd0);
    wire         ldr_v_h        = za_fire ? za_uop_v_h        : (ldr_ex_launch ? uop_v_h        : 1'b0);
    wire [1:0]   ldr_vector_num_backend = za_fire ? za_uop_vector_num : (ldr_ex_launch ? uop_vector_num : 2'b00);
    wire [1:0]   ldr_vector_num = (za_fire || ldr_ex_launch) ? ldr_vector_num_dec : 2'b00;
    // Custom-1 MOVA uses MSRF[Rs/Rv] as the ZA base and the encoded slice as an offset.
    wire [6:0]   ldr_mova_base_addr =
        {1'b0, i_src_scalar[5:0]} + {1'b0, uop_base_slice};
    wire [5:0]   ldr_base_slice = za_fire ? za_uop_base_slice :
                                   (ldr_ex_launch ? ldr_mova_base_addr[5:0] : 6'd0);
    wire [2:0]   ldr_tile_type_raw = (za_fire || ldr_ex_launch) ? ldr_tile_type_dec : 3'd0;
    wire [5:0]   mova_addr_step = ldr_ex_launch ?
                                   mova_group_addr_step(ldr_funct, ldr_vector_num_backend) :
                                   6'd0;
    wire [5:0]   ldr_bias_slice = za_fire ? za_uop_bias_slice :
                                   (ldr_ex_launch ? mova_addr_step : 6'd0);
    wire [2:0]   ldr_tile_type  = ldr_ex_launch ? ldr_tile_type_raw :
                                   ((za_fire && (ldr_bias_slice != 6'd0)) ? 3'b000 : ldr_tile_type_raw);
    wire [4:0]   ldr_rd         = za_fire ? za_uop_rd         : (ldr_ex_launch ? uop_rd         : 5'd0);
    wire [11:0]  ldr_imm        = za_fire ? za_uop_imm        : (ldr_ex_launch ? uop_imm        : 12'd0);
    wire [3:0]   ldr_da         = (za_fire || ldr_ex_launch) ? ldr_da_dec : 4'd0;
    // Four-register MOVA is unpredicated; model it as all byte enables active.
    wire         mova_4v_unpredicated =
        ldr_ex_launch && (ldr_vector_num_backend == 2'b11);
    wire [63:0]  ldr_p          = za_fire ? i_za_lsu_p :
                                  (ldr_ex_launch ?
                                      (mova_4v_unpredicated ? 64'hFFFF_FFFF_FFFF_FFFF : i_src_pa)
                                      : 64'd0);
    wire [2047:0] ldr_vector    = za_fire ? i_za_lsu_wdata    : (ldr_ex_launch ? ex_ldr_vector  : 2048'd0);
    wire [63:0]  mova_zrf_we_byte_512 = mova_pg_to_zrf_we_byte(ldr_tile_type_raw, ldr_p);
    reg  [255:0] mova_zrf_we_byte_2048;

    always_comb begin
        mova_zrf_we_byte_2048 = 256'd0;
        case (ldr_vector_num_backend)
            2'b01: begin
                mova_zrf_we_byte_2048[63:0] = mova_zrf_we_byte_512;
            end
            2'b10: begin
                mova_zrf_we_byte_2048[63:0]   = mova_zrf_we_byte_512;
                mova_zrf_we_byte_2048[127:64] = mova_zrf_we_byte_512;
            end
            2'b11: begin
                mova_zrf_we_byte_2048[63:0]    = mova_zrf_we_byte_512;
                mova_zrf_we_byte_2048[127:64]  = mova_zrf_we_byte_512;
                mova_zrf_we_byte_2048[191:128] = mova_zrf_we_byte_512;
                mova_zrf_we_byte_2048[255:192] = mova_zrf_we_byte_512;
            end
            default: begin
                mova_zrf_we_byte_2048 = 256'd0;
            end
        endcase
    end

    always_comb begin
        case (ldr_funct)
            7'h13, 7'h18, 7'h31, 7'h35, 7'h39, 7'h3A, // SME MOVA .B / ZA array group
            7'h01, 7'h06, 7'h07, 7'h0C:   // SME LD1B/LDR/ST1B/STR
                ldr_tile_type_dec = 3'b000; // ZA.B
            7'h14, 7'h19, 7'h32, 7'h36,   // SME MOVA .H
            7'h03, 7'h09:                 // SME LD1H/ST1H
                ldr_tile_type_dec = 3'b001; // ZA.H
            7'h15, 7'h1A, 7'h33, 7'h37,   // SME MOVA .S
            7'h05, 7'h0B:                 // SME LD1W/ST1W
                ldr_tile_type_dec = 3'b010; // ZA.S
            7'h16, 7'h1B, 7'h34, 7'h38,   // SME MOVA .D
            7'h02, 7'h08:                 // SME LD1D/ST1D
                ldr_tile_type_dec = 3'b011; // ZA.D
            7'h17, 7'h1C,                 // SME MOVA .Q
            7'h04, 7'h0A:                 // SME LD1Q/ST1Q
                ldr_tile_type_dec = 3'b100; // ZA.Q
            default:
                ldr_tile_type_dec = 3'b000; // 默认 ZA.B，避免非法 uop 扩散 X
        endcase
    end

    always_comb begin
        case (ldr_funct)
            7'h14, 7'h15, 7'h16, 7'h17,   // SME MOVA tile->vector 单寄存器 .H/.S/.D/.Q
            7'h32, 7'h33, 7'h34:          // SME MOVA tile->vector 四寄存器 .H/.S/.D
                ldr_uses_imm_tile_dec = 1'b1;
            default:
                ldr_uses_imm_tile_dec = 1'b0;
        endcase
    end

    always_comb begin
        case (ldr_funct)
            7'h39, 7'h3A: ldr_da_dec = 4'd0; // SME MOVA ZA array group <-> four Z registers
            default:      ldr_da_dec = ldr_uses_imm_tile_dec ? ldr_imm[3:0] : ldr_rd[3:0];
        endcase
    end

    always_comb begin
        case (ldr_vector_num_backend)
            2'b01:   ldr_vector_num_dec = 2'b01; // 1V
            2'b10:   ldr_vector_num_dec = 2'b10; // 2V
            2'b11:   ldr_vector_num_dec = 2'b11; // 4V
            default: ldr_vector_num_dec = 2'b00; // 无效/无向量
        endcase
    end

    PE_ZA_Array u_pe_za_array (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .i_ZA_Clear            (ex_fire && is_xzerot),
        .i_Compute_Mode        (pe_compute_mode),
        .i_Compute_Precision   (pe_precision),
        .i_Is_Widening         (pe_widening),
        .i_Add_or_Subtract     (pe_sub),
        .i_ZmIsSigned          (pe_zm_signed),
        .i_ZnIsSigned          (pe_zn_signed),
        .i_Num_of_Vector_Group (pe_num_of_vector_group),
        .i_Vector_Group_Num    (pe_vector_group_num),
        .i_Exception_Handling  (pe_exception_handling),
        .i_compute_or_ldr_mode (i_arb_compute_or_ldr_mode),
        .i_ZA_Base_Address_PE  (pe_scalar),
        .i_ZA_da               (pe_rd[1:0]),
        .i_Slice_Offset        (pe_base_slice[2:0]),
        .i_VectorA_0           (pe_vec_a0),
        .i_VectorA_1           (pe_vec_a1),
        .i_VectorA_2           (pe_vec_a2),
        .i_VectorA_3           (pe_vec_a3),
        .i_VectorB_0           (pe_vec_b0),
        .i_VectorB_1           (pe_vec_b1),
        .i_VectorB_2           (pe_vec_b2),
        .i_VectorB_3           (pe_vec_b3),
        .i_Active_Element_A    (pe_pa),
        .i_Active_Element_B    (pe_pb),
        .i_v_h                 (ldr_v_h),
        .i_tile_type           (ldr_tile_type),
        .i_wr_en               (i_arb_za_wr_en),
        .i_rd_en               (i_arb_za_rd_en),
        .i_da                  (ldr_da),
        .i_base_addr_LDR       (ldr_base_slice),
        .i_bias_addr_LDR       (ldr_bias_slice),
        .i_p                   (ldr_p),
        .i_vector_num          (ldr_vector_num),
        .i_LDR_VECTOR          (ldr_vector),
        .o_LDR_VECTOR          (pe_ldr_rdata),
        .o_ZA_Array            (pe_za_array),
        .o_pe_exception        (pe_exception)
    );

    assign o_za_lsu_rdata = pe_ldr_rdata;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ex_busy             <= 1'b0;
            latency_count       <= 4'd0;
            pending_writes_zrf  <= 1'b0;
            pending_normal_compute <= 1'b0;
            pending_rd          <= 5'd0;
            pending_rob         <= 4'd0;
            pending_vector_data <= 2048'd0;
            pending_vector_we_byte <= 256'd0;
            pe_compute_mode_q   <= PE_INNER_PRODUCT;
            pe_precision_q      <= 3'd0;
            pe_widening_q       <= 1'b0;
            pe_sub_q            <= 1'b1;
            pe_zm_signed_q      <= 1'b1;
            pe_zn_signed_q      <= 1'b1;
            pe_num_of_vector_group_q <= 1'b0;
            pe_vector_group_num_q    <= 2'd0;
            pe_rd_q             <= 5'd0;
            pe_base_slice_q     <= 6'd0;
            pe_scalar_q         <= 32'd0;
            pe_vec_a0_q         <= 512'd0;
            pe_vec_a1_q         <= 512'd0;
            pe_vec_a2_q         <= 512'd0;
            pe_vec_a3_q         <= 512'd0;
            pe_vec_b0_q         <= 512'd0;
            pe_vec_b1_q         <= 512'd0;
            pe_vec_b2_q         <= 512'd0;
            pe_vec_b3_q         <= 512'd0;
            pe_pa_q             <= 64'd0;
            pe_pb_q             <= 64'd0;
            pe_fpcr_q           <= 20'd0;
            o_wb_we             <= 1'b0;
            o_wb_we_byte        <= 256'd0;
            o_wb_waddr          <= 5'd0;
            o_wb_wdata          <= 2048'd0;
            o_wb_rob_idx        <= 4'd0;
            o_wb_exception      <= 1'b0;
            o_wb_cause          <= 32'd0;
            o_wb_fflags         <= 5'd0;
        end else if (i_flush) begin
            ex_busy             <= 1'b0;
            latency_count       <= 4'd0;
            pending_writes_zrf  <= 1'b0;
            pending_normal_compute <= 1'b0;
            pending_rd          <= 5'd0;
            pending_rob         <= 4'd0;
            pending_vector_data <= 2048'd0;
            pending_vector_we_byte <= 256'd0;
            pe_compute_mode_q   <= PE_INNER_PRODUCT;
            pe_precision_q      <= 3'd0;
            pe_widening_q       <= 1'b0;
            pe_sub_q            <= 1'b1;
            pe_zm_signed_q      <= 1'b1;
            pe_zn_signed_q      <= 1'b1;
            pe_num_of_vector_group_q <= 1'b0;
            pe_vector_group_num_q    <= 2'd0;
            pe_rd_q             <= 5'd0;
            pe_base_slice_q     <= 6'd0;
            pe_scalar_q         <= 32'd0;
            pe_vec_a0_q         <= 512'd0;
            pe_vec_a1_q         <= 512'd0;
            pe_vec_a2_q         <= 512'd0;
            pe_vec_a3_q         <= 512'd0;
            pe_vec_b0_q         <= 512'd0;
            pe_vec_b1_q         <= 512'd0;
            pe_vec_b2_q         <= 512'd0;
            pe_vec_b3_q         <= 512'd0;
            pe_pa_q             <= 64'd0;
            pe_pb_q             <= 64'd0;
            pe_fpcr_q           <= 20'd0;
            o_wb_we             <= 1'b0;
            o_wb_we_byte        <= 256'd0;
            o_wb_waddr          <= 5'd0;
            o_wb_wdata          <= 2048'd0;
            o_wb_rob_idx        <= 4'd0;
            o_wb_exception      <= 1'b0;
            o_wb_cause          <= 32'd0;
            o_wb_fflags         <= 5'd0;
        end else begin
            if (o_wb_we && i_wb_ack) begin
                o_wb_we        <= 1'b0;
                o_wb_exception <= 1'b0;
                o_wb_cause     <= 32'd0;
                o_wb_fflags    <= 5'd0;
            end

            if (ex_fire) begin
                ex_busy             <= 1'b1;
                latency_count       <= (is_xzerot || writes_zrf || mova_vector_to_tile) ? 4'd1 : COMPUTE_LATENCY;
                pending_writes_zrf  <= writes_zrf;
                pending_normal_compute <= normal_compute;
                pending_rd          <= uop_rd;
                pending_rob         <= i_ex_rob_idx;
                pending_vector_data <= writes_zrf ? pe_ldr_rdata : 2048'd0;
                pending_vector_we_byte <= writes_zrf ? mova_zrf_we_byte_2048 : 256'd0;
                if (normal_compute) begin
                    pe_compute_mode_q <= uop_compute_mode_dec;
                    pe_precision_q    <= uop_precision;
                    pe_widening_q     <= uop_widening;
                    pe_sub_q          <= uop_sub;
                    pe_zm_signed_q    <= uop_zm_signed_dec;
                    pe_zn_signed_q    <= uop_zn_signed_dec;
                    pe_num_of_vector_group_q <= uop_pe_num_of_vector_group;
                    pe_vector_group_num_q    <= uop_pe_vector_group_num;
                    pe_rd_q           <= uop_rd;
                    pe_base_slice_q   <= uop_base_slice;
                    pe_scalar_q       <= i_src_scalar;
                    pe_vec_a0_q       <= vec_a0;
                    pe_vec_a1_q       <= vec_a1;
                    pe_vec_a2_q       <= vec_a2;
                    pe_vec_a3_q       <= vec_a3;
                    pe_vec_b0_q       <= vec_b0;
                    pe_vec_b1_q       <= vec_b1;
                    pe_vec_b2_q       <= vec_b2;
                    pe_vec_b3_q       <= vec_b3;
                    pe_pa_q           <= pe_pred_a;
                    pe_pb_q           <= pe_pred_b;
                    pe_fpcr_q         <= fpcr_from_frm;
                end
            end else if (ex_busy && !o_wb_we) begin
                if (latency_count != 4'd0) begin
                    latency_count <= latency_count - 4'd1;
                end
                if (latency_count <= 4'd1) begin
                    ex_busy       <= 1'b0;
                    pending_normal_compute <= 1'b0;
                    o_wb_we       <= 1'b1;
                    o_wb_we_byte  <= pending_writes_zrf ? pending_vector_we_byte : 256'd0;
                    o_wb_waddr    <= pending_rd;
                    o_wb_wdata    <= pending_vector_data;
                    o_wb_rob_idx  <= pending_rob;
                    o_wb_exception <= 1'b0;
                    o_wb_cause     <= 32'd0;
                    o_wb_fflags    <= pending_normal_compute ? pe_fflags_dec : 5'd0;
                end
            end
        end
    end

endmodule
