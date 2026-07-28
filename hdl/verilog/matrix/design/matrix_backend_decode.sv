// 矩阵后端组合译码器。
// 端口说明：
// - i_inst_valid：来自前端 FIFO 的指令有效信号；本模块不寄存，只组合产生 uop。
// - i_inst：32-bit 自定义矩阵指令机器码，包含 SME 原指令被映射后的 Custom-1/Custom-2 编码。
// - o_uop_valid：下游 dispatch 看到的 uop 有效信号，仅当 opcode 命中矩阵 Custom 空间时有效。
// - o_uop_data：72-bit 微操作包，字段定义见文件末尾打包段注释。
module matrix_backend_decode (
    // 基础输入
    input  wire        i_inst_valid,
    input  wire [31:0] i_inst,
    
    // uop 打包输出
    output reg         o_uop_valid,
    output reg  [71:0] o_uop_data
);

    // 提取指令固定比特段：Custom-1 用 funct7，Custom-2 访存用 funct5。
    wire [6:0] opcode    = i_inst[6:0];   // RISC-V custom opcode，0101011/1011011。
    wire [6:0] funct7    = i_inst[31:25]; // SME 计算/MOVA/ZERO/lim 的主功能码。
    wire [4:0] funct5    = i_inst[31:27]; // SME LD1/ST1/LDR/STR 的访存功能码。
    
    // Custom-1 寄存器字段直接连线提取。
    wire [4:0] field_zn  = i_inst[24:20]; // SME Zn 源向量寄存器号。
    wire [2:0] field_pm  = i_inst[19:17]; // SME Pm/Pg 谓词寄存器号，当前架构可见 P0-P7。
    wire [2:0] field_pn  = i_inst[16:14]; // SME Pn 谓词寄存器号，当前架构可见 P0-P7。
    wire [4:0] field_zm  = i_inst[13:9];  // SME Zm 源向量寄存器号。
    wire [1:0] field_zada= i_inst[8:7];   // SME ZAda/ZAda tile 低位选择。
    
    // 标量寄存器 Rs/Rv 物理对应连线：译码后拼到 MSRF[12]~MSRF[15]，不读 SCore XRF。
    wire [1:0] field_rs  = i_inst[14:13]; // SME Rs/Rv 的低 2 位编码。
    
    // Custom-2 访存指令特有寄存器位置提取；Rn/Rm 都是矩阵本地 MSRF 地址。
    wire [4:0] field_rm  = i_inst[26:22]; // SME Rm/MSRF 偏移寄存器索引。
    wire [4:0] field_rn  = i_inst[11:7];  // SME Rn/MSRF 基址寄存器索引。
    wire       field_vl  = i_inst[12];    // SME Vl/V 方向控制，0=水平，1=垂直。
    
    // 指令集分类：Custom-1 承载计算/MOVA/ZERO/XLIM，Custom-2 承载访存/PSET。
    wire is_custom1 = (opcode == 7'b0101011);
    wire is_custom2 = (opcode == 7'b1011011);
    wire custom2_vector_mem_fields_ok =
        (i_inst[17:15] == 3'd0) && (field_vl == 1'b0);
    wire custom1_xzerot_fields_ok =
        (funct7 == 7'h3B) && (i_inst[24:7] == 18'd0);
    wire custom2_pset_fields_ok =
        (funct7 == 7'h3D) &&
        (i_inst[24:17] == 8'd0) &&
        (field_rn[4:3] == 2'b00) &&
        (field_vl == 1'b0);
    wire custom2_pldr_fields_ok =
        (i_inst[17:16] == 2'b00) &&
        (i_inst[15] == 1'b0); // This implementation exposes only P0-P7.
    wire custom2_zst1_fields_ok =
        (i_inst[16] == 1'b0) && (i_inst[12] == 1'b0);
    wire custom2_zstr_fields_ok = (i_inst[17] == 1'b0);
    wire custom2_pstr_fields_ok =
        (i_inst[17:16] == 2'b00) &&
        (i_inst[15] == 1'b0); // This implementation exposes only P0-P7.

    // 内部控制信号声明：这些寄存器只在组合 always 中赋值，不形成时序寄存器。
    reg [6:0]  uop_funct;       // SME 子功能码；ZERO/XLIM 保持 7'h3B/7'h3C。
    reg        uop_inst_type;   // 后端路由类：0=计算，1=LSU/立即完成辅助类。
    reg [4:0]  uop_rs1;         // Zn 或 MSRF[Rn] 地址。
    reg [4:0]  uop_rs2;         // Zm 或 MSRF[Rm] 地址。
    reg [4:0]  uop_rd;          // Zd 写回地址或 ZA tile/切片选择字段。
    reg [4:0]  uop_rs3;         // MSRF[Rs/Rv] 地址，固定映射到 12~15 区间。
    reg        uop_v_h;         // 行/列方向，0=horizontal，1=vertical。
    reg [2:0]  uop_precision;   // 000=FP32/S，001=FP16/H，010=INT16，011=BF16，100=INT8/B。
    reg        uop_widening;    // 1=扩宽累加，0=非扩宽。
    reg        uop_sub;         // 1=加/加载，0=减/存储。
    reg [1:0]  uop_vector_num;  // 00=无效，01=1V，10=2V，11=4V。
    reg [5:0]  uop_base_slice;  // ZA 基础切片偏移。
    reg [5:0]  uop_bias_slice;  // 多向量连续切片步进，2V=32，4V=16。
    reg [11:0] uop_imm;         // lim 立即数或 MOVA/ZERO 辅助编码。
    reg [2:0]  uop_pm_reg;      // Pm/Pg 谓词寄存器号。
    reg [2:0]  uop_pn_reg;      // Pn 谓词寄存器号。
    reg        uop_pe_num_of_vector_group; // PE i_Num_of_Vector_Group: 0=2 groups, 1=4 groups.
    reg [1:0]  uop_pe_vector_group_num;    // PE i_Vector_Group_Num: 00=single, 01=double, 10=quad.
    reg        uop_aux;                     // bit10 auxiliary field: MLIM uses it as hi/lo selector.

    localparam [6:0] FUNCT_ILLEGAL = 7'h7F;
    localparam       PE_TWO_VECTOR_GROUPS  = 1'b0;
    localparam       PE_FOUR_VECTOR_GROUPS = 1'b1;
    localparam [1:0] PE_SINGLE_VECTOR      = 2'b00;
    localparam [1:0] PE_DOUBLE_VECTOR      = 2'b01;
    localparam [1:0] PE_QUAD_VECTOR        = 2'b10;

    wire is_custom1_mova_decode =
        is_custom1 &&
        (((funct7 >= 7'h13) && (funct7 <= 7'h1C)) ||
         ((funct7 >= 7'h31) && (funct7 <= 7'h3A)));

    // 重要编码约定：
    // uop_vector_num 全工程统一为 00=无效，01=1V，10=2V，11=4V。
    // 多向量访存/MOVA 使用 uop_bias_slice 做 ZA 切片步进时，后级 compute_unit
    // 会强制按 ZA.B 切片解释，避免 S/D/Q 等类型截低位导致地址别名。

    // --------------------------------------------------------------------------
    // uop_bias_slice (Stride stri) 恒定跨步自增逻辑 (统一按照 ZA.B 64 切片基准计算)
    // --------------------------------------------------------------------------
    always @(*) begin
        if (is_custom1_mova_decode) begin
            uop_bias_slice = 6'd0;  // MOVE/MOVA has no architectural bias_slice.
        end else if (uop_vector_num <= 2'b01) begin
            uop_bias_slice = 6'd0;  // 1V - 无自增步长
        end else if (uop_vector_num == 2'b10) begin
            uop_bias_slice = 6'd32; // 2V: 恒定为 64 / 2 = 32
        end else begin
            uop_bias_slice = 6'd16; // 4V: 恒定为 64 / 4 = 16
        end
    end

    always @(*) begin
        // 默认配置复位，消除 Latch 生成
        o_uop_valid    = i_inst_valid && (is_custom1 || is_custom2);
        uop_funct      = FUNCT_ILLEGAL;
        uop_inst_type  = 1'b0;
        uop_rs1        = 5'b0;
        uop_rs2        = 5'b0;
        uop_rd         = 5'b0;
        uop_rs3        = 5'b0;
        uop_v_h        = 1'b0;
        uop_precision  = 3'b0;
        uop_widening   = 1'b0;
        uop_sub        = 1'b1;  // 默认加法/加载
        uop_vector_num = 2'b00; // invalid/no vector
        uop_base_slice = 6'b0;
        uop_imm        = 12'b0;
        uop_pm_reg     = 3'b0;
        uop_pn_reg     = 3'b0;
        uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
        uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
        uop_aux        = 1'b0;

        if (is_custom1) begin
            uop_inst_type = 1'b0;
            uop_funct     = funct7;
            uop_vector_num = 2'b01; // 有效 Custom-1/SME 计算默认 1V。
            uop_pm_reg    = field_pm;
            uop_pn_reg    = field_pn;
            uop_rd        = {3'b0, field_zada};
            // Outer-product/ADD instructions do not read MSRF. MOVA and
            // multi-vector inner-product instructions override this field.
            uop_rs3       = (funct7 >= 7'h13) ? {3'b011, field_rs} : 5'b0;

            case (funct7)
                // ==================== 1. 矩阵外积指令 ====================
                7'h01: begin // ADDHA
                    uop_rs1       = field_zn;
                    uop_precision = 3'b010;
                end
                7'h02: begin // ADDVA
                    uop_rs1       = field_zn;
                    uop_precision = 3'b010;
                    uop_v_h       = 1'b1; // 垂直
                end
                7'h03: begin // SME FMOPAH (non-widening)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b001; // FP16
                end
                7'h04: begin // SME FMOPAS (non-widening)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b000; // FP32
                end
                7'h05: begin // SME FMOPSH (non-widening)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b001;
                    uop_sub       = 1'b0;   // 累减
                end
                7'h06: begin // SME FMOPSS (non-widening)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b000;
                    uop_sub       = 1'b0;
                end
                7'h07: begin // SME FMOPA widening FP16->FP32
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b001;
                    uop_widening  = 1'b1;
                end
                7'h08: begin // SME FMOPS widening FP16->FP32
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b001;
                    uop_widening  = 1'b1;
                    uop_sub       = 1'b0;
                end
                7'h09: begin // SME BF16 widening outer-product add
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b011;
                    uop_widening  = 1'b1;
                end
                7'h0A: begin // SME BF16 widening outer-product subtract
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b011;
                    uop_widening  = 1'b1;
                    uop_sub       = 1'b0;
                end
                7'h0B: begin // SME SMOPA (signed x signed add)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b100; // INT8
                end
                7'h0C: begin // SME SMOPS (signed x signed subtract)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b100;
                    uop_sub       = 1'b0;
                end
                7'h0D: begin // SME SUMOPA (signed x unsigned add)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b100;
                end
                7'h0E: begin // SME SUMOPS (signed x unsigned subtract)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b100;
                    uop_sub       = 1'b0;
                end
                7'h0F: begin // SME UMOPA (unsigned x unsigned add)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b100;
                end
                7'h10: begin // SME UMOPS (unsigned x unsigned subtract)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b100;
                    uop_sub       = 1'b0;
                end
                7'h11: begin // SME USMOPA (unsigned x signed add)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b100;
                end
                7'h12: begin // SME USMOPS (unsigned x signed subtract)
                    uop_rs1       = field_zn;
                    uop_rs2       = field_zm;
                    uop_precision = 3'b100;
                    uop_sub       = 1'b0;
                end

                // ==================== 2. 数据移动与切片提取指令 (MOVA) ====================
                7'h13: begin // SME MOVA (tile to vector, 8-bit single)
                    uop_rd         = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b100;
                    uop_base_slice = {2'b0, i_inst[12:9]}; // off4
                    uop_vector_num = 2'b01;
                end
                7'h14: begin // SME MOVA (tile to vector, 16-bit single)
                    uop_rd         = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b001;
                    uop_base_slice = {3'b0, i_inst[11:9]}; // off3
                    uop_vector_num = 2'b01;
                    uop_imm[0]     = i_inst[7];
                end
                7'h15: begin // SME MOVA (tile to vector, 32-bit single)
                    uop_rd         = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b000;
                    uop_base_slice = {4'b0, i_inst[10:9]}; // off2
                    uop_vector_num = 2'b01;
                    uop_imm[1:0]   = i_inst[8:7];
                end
                7'h16: begin // SME MOVA (tile to vector, 64-bit single)
                    uop_rd         = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b000;
                    uop_base_slice = {5'b0, i_inst[12]};
                    uop_vector_num = 2'b01;
                    uop_imm[2:0]   = i_inst[9:7];
                end
                7'h17: begin // SME MOVA (tile to vector, 128-bit single)
                    uop_rd         = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b000;
                    uop_imm[3:0]   = i_inst[10:7];
                    uop_vector_num = 2'b01;
                end
                7'h18: begin // SME MOVA (vector to tile, 8-bit single)
                    uop_rs1        = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b100;
                    uop_base_slice = {2'b0, i_inst[12:9]}; // off4
                    uop_vector_num = 2'b01;
                end
                7'h19: begin // SME MOVA (vector to tile, 16-bit single)
                    uop_rs1        = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b001;
                    uop_base_slice = {3'b0, i_inst[11:9]}; // off3
                    uop_vector_num = 2'b01;
                    uop_rd         = {4'b0, i_inst[7]};
                end
                7'h1A: begin // SME MOVA (vector to tile, 32-bit single)
                    uop_rs1        = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b000;
                    uop_base_slice = {4'b0, i_inst[10:9]}; // off2
                    uop_vector_num = 2'b01;
                    uop_rd         = {3'b0, i_inst[8:7]};
                end
                7'h1B: begin // SME MOVA (vector to tile, 64-bit single)
                    uop_rs1        = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b000;
                    uop_base_slice = {5'b0, i_inst[12]};
                    uop_vector_num = 2'b01;
                    uop_rd         = {2'b0, i_inst[9:7]};
                end
                7'h1C: begin // SME MOVA (vector to tile, 128-bit single)
                    uop_rs1        = field_zn;
                    uop_v_h        = i_inst[19];
                    uop_pm_reg     = i_inst[17:15];
                    uop_precision  = 3'b000;
                    uop_vector_num = 2'b01;
                    uop_rd         = {1'b0, i_inst[10:7]};
                end

                // ==================== 3. 向量点积与内积指令 ====================
                7'h1D: begin // SME FDOT/VDOT style FP16 dot-product add, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b001; // FP16
                    uop_widening   = 1'b1;
                    uop_vector_num = 2'b10; // 2V
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h1E: begin // SME FDOT/VDOT style FP16 dot-product add, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b001;
                    uop_widening   = 1'b1;
                    uop_vector_num = 2'b11; // 4V
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h1F: begin // SME FMLA FP32 multi-vector multiply-add, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b000; // FP32
                    uop_vector_num = 2'b10;
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h20: begin // SME FMLA FP16 multi-vector multiply-add, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b001;
                    uop_vector_num = 2'b10;
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h21: begin // SME FMLA FP32 multi-vector multiply-add, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b000;
                    uop_vector_num = 2'b11;
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h22: begin // SME FMLA FP16 multi-vector multiply-add, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b001;
                    uop_vector_num = 2'b11;
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h23: begin // SME FMLA widening FP16->FP32, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b001;
                    uop_widening   = 1'b1;
                    uop_vector_num = 2'b10;
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_DOUBLE_VECTOR;
                    uop_base_slice = {4'b0, i_inst[10:9]};
                    uop_rd         = 5'b0;
                end
                7'h24: begin // SME FMLA widening FP16->FP32, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b001;
                    uop_widening   = 1'b1;
                    uop_vector_num = 2'b11;
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_DOUBLE_VECTOR;
                    uop_base_slice = {4'b0, i_inst[10:9]};
                    uop_rd         = 5'b0;
                end
                7'h25: begin // SME SDOT INT16-style signed dot-product, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b010; // INT16
                    uop_vector_num = 2'b10;
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h26: begin // SME SDOT INT16-style signed dot-product, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b010;
                    uop_vector_num = 2'b11;
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h27: begin // SME UDOT INT16-style unsigned dot-product, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b010;
                    uop_vector_num = 2'b10;
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h28: begin // SME UDOT INT16-style unsigned dot-product, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b010;
                    uop_vector_num = 2'b11;
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_SINGLE_VECTOR;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                    uop_rd         = 5'b0;
                end
                7'h29: begin // SME SMLAL INT16 signed multiply-add, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b010;
                    uop_vector_num = 2'b10;
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_DOUBLE_VECTOR;
                    uop_base_slice = {4'b0, i_inst[10:9]};
                    uop_rd         = 5'b0;
                end
                7'h2A: begin // SME SMLAL INT16 signed multiply-add, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b010;
                    uop_vector_num = 2'b11;
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_DOUBLE_VECTOR;
                    uop_base_slice = {4'b0, i_inst[10:9]};
                    uop_rd         = 5'b0;
                end
                7'h2B: begin // SME SMLALL INT8 signed long multiply-add, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b100;
                    uop_vector_num = 2'b10;
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_QUAD_VECTOR;
                    uop_imm[0]     = i_inst[12];
                    uop_base_slice = 6'b0;
                    uop_rd         = 5'b0;
                end
                7'h2C: begin // SME SMLALL INT8 signed long multiply-add, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b100;
                    uop_vector_num = 2'b11;
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_QUAD_VECTOR;
                    uop_imm[0]     = i_inst[12];
                    uop_base_slice = 6'b0;
                    uop_rd         = 5'b0;
                end
                7'h2D: begin // SME UMLAL INT16 unsigned multiply-add, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b010;
                    uop_vector_num = 2'b10;
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_DOUBLE_VECTOR;
                    uop_base_slice = {4'b0, i_inst[10:9]};
                    uop_rd         = 5'b0;
                end
                7'h2E: begin // SME UMLAL INT16 unsigned multiply-add, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b010;
                    uop_vector_num = 2'b11;
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_DOUBLE_VECTOR;
                    uop_base_slice = {4'b0, i_inst[10:9]};
                    uop_rd         = 5'b0;
                end
                7'h2F: begin // SME UMLALL INT8 unsigned long multiply-add, 2V
                    uop_rs1        = {i_inst[18:15], 1'b0};
                    uop_rs2        = {i_inst[24:21], 1'b0};
                    uop_precision  = 3'b100;
                    uop_vector_num = 2'b10;
                    uop_pe_num_of_vector_group = PE_TWO_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_QUAD_VECTOR;
                    uop_imm[0]     = i_inst[12];
                    uop_base_slice = 6'b0;
                    uop_rd         = 5'b0;
                end
                7'h30: begin // SME UMLALL INT8 unsigned long multiply-add, 4V
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_rs2        = {i_inst[23:21], 2'b00};
                    uop_precision  = 3'b100;
                    uop_vector_num = 2'b11;
                    uop_pe_num_of_vector_group = PE_FOUR_VECTOR_GROUPS;
                    uop_pe_vector_group_num    = PE_QUAD_VECTOR;
                    uop_imm[0]     = i_inst[12];
                    uop_base_slice = 6'b0;
                    uop_rd         = 5'b0;
                end

                // ==================== 4. 多寄存器与向量组搬运 ====================
                7'h31: begin // SME MOVA (tile to vector, 8-bit, four registers)
                    uop_rd         = {i_inst[22:20], 2'b00};
                    uop_v_h        = i_inst[19];
                    uop_precision  = 3'b100;
                    uop_vector_num = 2'b11; // 4V
                    uop_base_slice = {4'b0, i_inst[10:9]};
                end
                7'h32: begin // SME MOVA (tile to vector, 16-bit, four registers)
                    uop_rd         = {i_inst[22:20], 2'b00};
                    uop_v_h        = i_inst[19];
                    uop_precision  = 3'b001;
                    uop_vector_num = 2'b11;
                    uop_base_slice = {5'b0, i_inst[12]};
                    uop_imm[0]     = i_inst[7];
                end
                7'h33: begin // SME MOVA (tile to vector, 32-bit, four registers)
                    uop_rd         = {i_inst[22:20], 2'b00};
                    uop_v_h        = i_inst[19];
                    uop_precision  = 3'b000;
                    uop_vector_num = 2'b11;
                    uop_base_slice = 6'd0;
                    uop_imm[1:0]   = i_inst[8:7];
                end
                7'h34: begin // SME MOVA (tile to vector, 64-bit, four registers)
                    uop_rd         = {i_inst[22:20], 2'b00};
                    uop_v_h        = i_inst[19];
                    uop_precision  = 3'b000;
                    uop_vector_num = 2'b11;
                    uop_base_slice = 6'd0;
                    uop_imm[2:0]   = i_inst[9:7];
                end
                7'h35: begin // SME MOVA (vector to tile, 8-bit, four registers)
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_v_h        = i_inst[19];
                    uop_precision  = 3'b100;
                    uop_vector_num = 2'b11;
                    uop_base_slice = {4'b0, i_inst[10:9]};
                end
                7'h36: begin // SME MOVA (vector to tile, 16-bit, four registers)
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_v_h        = i_inst[19];
                    uop_precision  = 3'b001;
                    uop_vector_num = 2'b11;
                    uop_base_slice = {5'b0, i_inst[12]};
                    uop_rd         = {4'b0, i_inst[7]};
                end
                7'h37: begin // SME MOVA (vector to tile, 32-bit, four registers)
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_v_h        = i_inst[19];
                    uop_precision  = 3'b000;
                    uop_vector_num = 2'b11;
                    uop_base_slice = 6'd0;
                    uop_rd         = {3'b0, i_inst[8:7]};
                end
                7'h38: begin // SME MOVA (vector to tile, 64-bit, four registers)
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_v_h        = i_inst[19];
                    uop_precision  = 3'b000;
                    uop_vector_num = 2'b11;
                    uop_base_slice = 6'd0;
                    uop_rd         = {2'b0, i_inst[9:7]};
                end
                7'h39: begin // SME MOVA (array/tile group to vector, four registers)
                    uop_rd         = {i_inst[22:20], 2'b00};
                    uop_precision  = 3'b000;
                    uop_vector_num = 2'b11;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                end
                7'h3A: begin // SME MOVA (vector to array/tile group, four registers)
                    uop_rs1        = {i_inst[17:15], 2'b00};
                    uop_precision  = 3'b000;
                    uop_vector_num = 2'b11;
                    uop_base_slice = {3'b0, i_inst[11:9]};
                end
                7'h3B: begin // XZEROT: custom1 opcode, remapped to the helper route.
                    if (custom1_xzerot_fields_ok) begin
                        uop_inst_type  = 1'b1;
                        uop_imm        = 12'd0;
                        uop_rd         = 5'd0;
                        uop_vector_num = 2'b00;
                    end else begin
                        uop_funct      = FUNCT_ILLEGAL;
                        uop_vector_num = 2'b00;
                    end
                end
                7'h3C: begin // XLIM/MLIM: custom1 opcode, immediate write to local MSRF.
                    uop_inst_type  = 1'b1;
                    uop_imm        = i_inst[24:13];
                    uop_aux        = field_vl;
                    uop_rd         = field_rn;
                    uop_rs1        = 5'd0;
                    uop_rs2        = 5'd0;
                    uop_rs3        = 5'd0;
                    uop_vector_num = 2'b00;
                end
                default: begin
                    uop_funct = FUNCT_ILLEGAL;
                    uop_vector_num = 2'b00;
                end
            endcase
        end
        else if (is_custom2) begin
            uop_inst_type = 1'b1;
            uop_funct     = {2'b00, funct5};
            uop_vector_num = 2'b01; // 有效 Custom-2/SME 访存默认 1V。
            uop_rs1       = field_rn; // Rn 映射至 rs1
            uop_rs2       = field_rm; // Rm 映射至 rs2
            uop_pm_reg    = i_inst[17:15];
            uop_v_h       = field_vl;
            uop_rs3       = {3'b011, field_rs}; // Rs 映射至 rs3

            case (funct5)
                // ==================== 5. 存储器加载与回写 ====================
                5'h01: begin // SME LD1B (scalar plus scalar, tile slice)
                    uop_precision  = 3'b100; // 8-bit
                    uop_base_slice = {2'b0, i_inst[21:18]};
                    uop_vector_num = 2'b01;
                end
                5'h02: begin // SME LD1D (scalar plus scalar, tile slice)
                    uop_precision  = 3'b000; // 64-bit tile, routed as ZA.D
                    uop_base_slice = {5'b0, i_inst[18]};
                    uop_rd         = {2'b0, i_inst[21:19]};
                    uop_vector_num = 2'b01;
                end
                5'h03: begin // SME LD1H (scalar plus scalar, tile slice)
                    uop_precision  = 3'b001; // ZA.H
                    uop_base_slice = {3'b0, i_inst[20:18]};
                    uop_rd         = {4'b0, i_inst[21]};
                    uop_vector_num = 2'b01;
                end
                5'h04: begin // SME LD1Q (scalar plus scalar, tile slice)
                    uop_precision  = 3'b000; // 128-bit tile, routed as ZA.Q
                    uop_base_slice = 6'd0;
                    uop_rd         = {1'b0, i_inst[21:18]};
                    uop_vector_num = 2'b01; // One VL-wide ZA tile slice.
                end
                5'h05: begin // SME LD1W (scalar plus scalar, tile slice)
                    uop_precision  = 3'b000; // 32-bit
                    uop_base_slice = {4'b0, i_inst[19:18]};
                    uop_rd         = {3'b0, i_inst[21:20]};
                    uop_vector_num = 2'b01;
                end
                5'h06: begin // SME LDR (single ZA array-vector load)
                    if (custom2_vector_mem_fields_ok) begin
                        uop_precision  = 3'b000;
                        uop_base_slice = {2'b0, i_inst[21:18]};
                        uop_rd         = {1'b0, field_rs, 2'b00};
                        uop_vector_num = 2'b01; // One SVL-wide ZA array vector.
                    end else begin
                        uop_funct      = FUNCT_ILLEGAL;
                        uop_vector_num = 2'b00;
                    end
                end
                5'h07: begin // SME ST1B (scalar plus scalar, tile slice)
                    uop_precision  = 3'b100; // 8-bit
                    uop_base_slice = {2'b0, i_inst[21:18]};
                    uop_vector_num = 2'b01;
                    uop_sub        = 1'b0;
                end
                5'h08: begin // SME ST1D (scalar plus scalar, tile slice)
                    uop_precision  = 3'b000;
                    uop_base_slice = {5'b0, i_inst[18]};
                    uop_rd         = {2'b0, i_inst[21:19]};
                    uop_vector_num = 2'b01;
                    uop_sub        = 1'b0;
                end
                5'h09: begin // SME ST1H (scalar plus scalar, tile slice)
                    uop_precision  = 3'b001; // ZA.H
                    uop_base_slice = {3'b0, i_inst[20:18]};
                    uop_rd         = {4'b0, i_inst[21]};
                    uop_vector_num = 2'b01;
                    uop_sub        = 1'b0;
                end
                5'h0A: begin // SME ST1Q (scalar plus scalar, tile slice)
                    uop_precision  = 3'b000;
                    uop_base_slice = 6'd0;
                    uop_rd         = {1'b0, i_inst[21:18]};
                    uop_vector_num = 2'b01; // One VL-wide ZA tile slice.
                    uop_sub        = 1'b0;
                end
                5'h0B: begin // SME ST1W (scalar plus scalar, tile slice)
                    uop_precision  = 3'b000;
                    uop_base_slice = {4'b0, i_inst[19:18]};
                    uop_rd         = {3'b0, i_inst[21:20]};
                    uop_vector_num = 2'b01;
                    uop_sub        = 1'b0;
                end
                5'h0C: begin // SME STR (single ZA array-vector store)
                    if (custom2_vector_mem_fields_ok) begin
                        uop_precision  = 3'b000;
                        uop_base_slice = {2'b0, i_inst[21:18]};
                        uop_rd         = {1'b0, field_rs, 2'b00};
                        uop_vector_num = 2'b01; // One SVL-wide ZA array vector.
                        uop_sub        = 1'b0;
                    end else begin
                        uop_funct      = FUNCT_ILLEGAL;
                        uop_vector_num = 2'b00;
                    end
                end

                5'h0D: begin // ZLD1B: Zt = load bytes from Rn + Rm, Pg/Z.
                    uop_precision  = 3'b100;
                    uop_rd         = i_inst[21:17];
                    uop_pm_reg     = i_inst[15:13];
                    uop_rs3        = 5'd0;
                    uop_v_h        = 1'b0;
                    uop_base_slice = 6'd0;
                    uop_vector_num = 2'b01;
                end
                5'h0E: begin // ZLD1H: Zt = load halfwords from Rn + (Rm << 1), Pg/Z.
                    uop_precision  = 3'b001;
                    uop_rd         = i_inst[21:17];
                    uop_pm_reg     = i_inst[15:13];
                    uop_rs3        = 5'd0;
                    uop_v_h        = 1'b0;
                    uop_base_slice = 6'd0;
                    uop_vector_num = 2'b01;
                end
                5'h0F: begin
                    // PSET keeps its existing helper encoding. All remaining
                    // funct5=0x0f words are ZLD1W because XLIM moved to custom1.
                    if (custom2_pset_fields_ok) begin
                        uop_funct = 7'h3D;
                        uop_imm   = {8'd0, i_inst[16:13]};
                        uop_rd    = {2'b00, field_rn[2:0]};
                        uop_rs2   = 5'd0;
                        uop_rs3   = 5'd0;
                        uop_vector_num = 2'b00;
                    end else begin
                        uop_precision  = 3'b000;
                        uop_rd         = i_inst[21:17];
                        uop_pm_reg     = i_inst[15:13];
                        uop_rs3        = 5'd0;
                        uop_v_h        = 1'b0;
                        uop_base_slice = 6'd0;
                        uop_vector_num = 2'b01;
                    end
                end
                5'h10: begin // ZLD1D: Zt = load doublewords from Rn + (Rm << 3), Pg/Z.
                    uop_precision  = 3'b000;
                    uop_rd         = i_inst[21:17];
                    uop_pm_reg     = i_inst[15:13];
                    uop_rs3        = 5'd0;
                    uop_v_h        = 1'b0;
                    uop_base_slice = 6'd0;
                    uop_vector_num = 2'b01;
                end
                5'h11: begin // Matrix ZLDR: load one ZRF vector from MSRF[Rn], imm9 saved for future AGU scaling.
                    uop_precision  = 3'b000;
                    uop_base_slice = 6'd0;
                    uop_rd         = i_inst[16:12];
                    uop_rs2        = 5'd0;
                    uop_imm        = {3'd0, i_inst[26:18]};
                    uop_vector_num = 2'b01;
                end
                5'h12: begin // PLDR: load one 64-bit predicate from Rn + signext(imm9) * 8.
                    if (custom2_pldr_fields_ok) begin
                        uop_precision  = 3'b000;
                        uop_base_slice = 6'd0;
                        uop_rd         = {1'b0, i_inst[15:12]};
                        uop_rs2        = 5'd0;
                        uop_rs3        = 5'd0;
                        uop_imm        = {3'd0, i_inst[26:18]};
                        uop_vector_num = 2'b00;
                    end else begin
                        uop_funct      = FUNCT_ILLEGAL;
                        uop_vector_num = 2'b00;
                    end
                end
                5'h13, 5'h14, 5'h15, 5'h16: begin
                    // Simplified ZST1B/H/W/D: source and memory element widths
                    // match. Zt is carried in uop_rd for the dispatch-time ZRF
                    // read; the instruction has no architectural destination.
                    if (custom2_zst1_fields_ok) begin
                        case (funct5)
                            5'h13: uop_precision = 3'b100; // 8-bit
                            5'h14: uop_precision = 3'b001; // 16-bit
                            default: uop_precision = 3'b000; // 32/64-bit
                        endcase
                        uop_rd         = i_inst[21:17];
                        uop_pm_reg     = i_inst[15:13];
                        uop_rs3        = 5'd0;
                        uop_v_h        = 1'b0;
                        uop_base_slice = 6'd0;
                        uop_vector_num = 2'b01;
                        uop_sub        = 1'b0;
                    end else begin
                        uop_funct      = FUNCT_ILLEGAL;
                        uop_vector_num = 2'b00;
                    end
                end
                5'h17: begin // ZSTR: store Zt at Rn + signext(imm9) * 64.
                    if (custom2_zstr_fields_ok) begin
                        uop_rd         = i_inst[16:12];
                        uop_rs2        = 5'd0;
                        uop_rs3        = 5'd0;
                        uop_pm_reg     = 3'd0;
                        uop_base_slice = 6'd0;
                        uop_imm        = {3'd0, i_inst[26:18]};
                        uop_vector_num = 2'b01;
                        uop_sub        = 1'b0;
                    end else begin
                        uop_funct      = FUNCT_ILLEGAL;
                        uop_vector_num = 2'b00;
                    end
                end
                5'h18: begin // PSTR: store Pt at Rn + signext(imm9) * 8.
                    if (custom2_pstr_fields_ok) begin
                        uop_rd         = 5'd0;
                        uop_rs2        = 5'd0;
                        uop_rs3        = 5'd0;
                        uop_pm_reg     = i_inst[14:12];
                        uop_base_slice = 6'd0;
                        uop_imm        = {3'd0, i_inst[26:18]};
                        uop_vector_num = 2'b00;
                        uop_sub        = 1'b0;
                    end else begin
                        uop_funct      = FUNCT_ILLEGAL;
                        uop_vector_num = 2'b00;
                    end
                end
                default: begin
                    uop_funct = FUNCT_ILLEGAL;
                    uop_vector_num = 2'b00;
                end
            endcase
        end
    end

    // uop 数据包字段打包输出
    always @(*) begin
        o_uop_data[71]    = o_uop_valid;
        o_uop_data[70:64] = uop_funct;
        o_uop_data[63]    = uop_inst_type;
        o_uop_data[62:58] = uop_rs1;
        o_uop_data[57:53] = uop_rs2;
        o_uop_data[52:48] = uop_rd;
        o_uop_data[47:43] = uop_rs3;
        o_uop_data[42]    = uop_v_h;
        o_uop_data[41:39] = uop_precision;
        o_uop_data[38]    = uop_widening;
        o_uop_data[37]    = uop_sub;
        o_uop_data[36:35] = uop_vector_num;
        o_uop_data[34:29] = uop_base_slice;
        o_uop_data[28:23] = uop_bias_slice;
        o_uop_data[22:11] = uop_imm;
        o_uop_data[10]    = uop_aux;
        o_uop_data[9:7]   = uop_pm_reg;
        o_uop_data[6:4]   = uop_pn_reg;
        o_uop_data[3]     = uop_pe_num_of_vector_group;
        o_uop_data[2:1]   = uop_pe_vector_group_num;
        o_uop_data[0]     = 1'b0;
    end

endmodule
