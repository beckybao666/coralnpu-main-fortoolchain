// ==============================================================================
// Module: PE_ZA_Array
// Description: PE_ZA_Array 架构顶层模块，负责整合运算阵列(PE_Array)与 Load/Store 路由网络(ZA_Array_Ldr_Control)
// ==============================================================================
module PE_ZA_Array (
    input  wire            clk,
    input  wire            rst_n,

    // ================= 全局控制信号 =================
    input  wire            i_ZA_Clear,
    input  wire            i_Compute_Mode,
    input  wire [ 2:0]     i_Compute_Precision,
    input  wire            i_Is_Widening,
    input  wire            i_Add_or_Subtract,
    input  wire            i_ZmIsSigned,
    input  wire            i_ZnIsSigned,
    input  wire            i_Num_of_Vector_Group,
    input  wire [ 1:0]     i_Vector_Group_Num,
    input  wire [19:0]     i_Exception_Handling,
    input  wire            i_compute_or_ldr_mode, // 0:计算模式 1:Load/Store 模式 (全局切换信号，优先级高于所有局部控制信号)
    
    // ================= PE 阵列相关数据 =================
    input  wire [31:0]     i_ZA_Base_Address_PE,
    input  wire [ 1:0]     i_ZA_da,
    input  wire [ 2:0]     i_Slice_Offset,
    
    input  wire [511:0]    i_VectorA_0,
    input  wire [511:0]    i_VectorA_1,
    input  wire [511:0]    i_VectorA_2,
    input  wire [511:0]    i_VectorA_3,
    input  wire [511:0]    i_VectorB_0,
    input  wire [511:0]    i_VectorB_1,
    input  wire [511:0]    i_VectorB_2,
    input  wire [511:0]    i_VectorB_3,
    input  wire [63:0]     i_Active_Element_A, 
    input  wire [63:0]     i_Active_Element_B,
    
    // ================= ZA Load/Store 控制数据 =================
    input  wire            i_v_h,
    input  wire [2:0]      i_tile_type,
    input  wire            i_wr_en,
    input  wire            i_rd_en,
    input  wire [ 3:0]     i_da,
    input  wire [ 5:0]     i_base_addr_LDR,
    input  wire [ 5:0]     i_bias_addr_LDR,
    input  wire [63:0]     i_p,
    input  wire [ 1:0]     i_vector_num,
    input  wire [2047:0]   i_LDR_VECTOR,
    output wire [2047:0]   o_LDR_VECTOR,          // LDR 读出向量
    
    // ================= 全局输出 =================
    output wire [127:0]    o_ZA_Array [0:15][0:15], // 供测试或旁路监视使用的阵列全景输出
    output wire [3:0]      o_pe_exception
);

    // ==========================================
    // 内部互联交叉网络声明 (3D 矩阵路由)
    // ==========================================
    wire [ 3:0] w_sub_za_en         [0:15][0:15];
    wire [31:0] w_sub_za_slice_data [0:15][0:15][0:3];
    wire [ 3:0] w_sub_za_slice_p    [0:15][0:15][0:3];
    wire [31:0] w_za_read_data      [0:15][0:15][0:3];

    // ==========================================
    // 位宽重组：将 PE_Array 吐出的 [127:0] 分片给路由网络做 [31:0]*4 提取
    // ==========================================
    genvar r, c;
    generate
        for(r=0; r<16; r=r+1) begin : reshape_r
            for(c=0; c<16; c=c+1) begin : reshape_c
                assign w_za_read_data[r][c][3] = o_ZA_Array[r][c][127:96];
                assign w_za_read_data[r][c][2] = o_ZA_Array[r][c][95:64];
                assign w_za_read_data[r][c][1] = o_ZA_Array[r][c][63:32];
                assign w_za_read_data[r][c][0] = o_ZA_Array[r][c][31:0];
            end
        end
    endgenerate

    // ==========================================
    // 1. 例化 Load/Store 专用跨步路由单元
    // ==========================================
    ZA_Array_Ldr u_za_router (
        .clk                      (clk            ),
        .rst_n                    (rst_n          ),
        .i_tile_type              (i_tile_type    ), 
        .i_v_h                    (i_v_h          ),
        .i_wr_en                  (i_wr_en        ),
        .i_rd_en                  (i_rd_en        ),
        .i_da                     (i_da           ),
        .i_base_addr              (i_base_addr_LDR),
        .i_bias_addr              (i_bias_addr_LDR),
        .i_p                      (i_p            ),
        .i_vector_num             (i_vector_num   ),
        .i_LDR_VECTOR             (i_LDR_VECTOR   ),
        .o_LDR_VECTOR             (o_LDR_VECTOR   ),
        
        // ------------- 核心 3D 数据下发矩阵 -------------
        .o_sub_za_en              (w_sub_za_en        ),
        .o_sub_za_slice_data      (w_sub_za_slice_data),
        .o_sub_za_slice_p         (w_sub_za_slice_p   ),
        .i_sub_za_slice_read_data (w_za_read_data     )
    );

    // ==========================================
    // 2. 例化 PE 计算引擎实体
    // ==========================================
    PE_Array u_pe_array (
        .clk                      (clk),
        .rst_n                    (rst_n),
        
        // 计算控制参数
        .i_ZA_Clear               (i_ZA_Clear),
        .i_Compute_Mode           (i_Compute_Mode),
        .i_Compute_Precision      (i_Compute_Precision),
        .i_Is_Widening            (i_Is_Widening),
        .i_Add_or_Subtract        (i_Add_or_Subtract),
        .i_ZmIsSigned             (i_ZmIsSigned),
        .i_ZnIsSigned             (i_ZnIsSigned),
        .i_Num_of_Vector_Group    (i_Num_of_Vector_Group),
        .i_Vector_Group_Num       (i_Vector_Group_Num),
        .i_Exception_Handling     (i_Exception_Handling),
        .i_ZA_Base_Address        (i_ZA_Base_Address_PE),
        .i_ZA_da                  (i_ZA_da),
        .i_Slice_Offset           (i_Slice_Offset),
        
        // 计算向量输入
        .i_VectorA_0              (i_VectorA_0),
        .i_VectorA_1              (i_VectorA_1),
        .i_VectorA_2              (i_VectorA_2),
        .i_VectorA_3              (i_VectorA_3),
        .i_VectorB_0              (i_VectorB_0),
        .i_VectorB_1              (i_VectorB_1),
        .i_VectorB_2              (i_VectorB_2),
        .i_VectorB_3              (i_VectorB_3),
        .i_Active_Element_A       (i_Active_Element_A),
        .i_Active_Element_B       (i_Active_Element_B),
        
        // ------------- 核心 3D 旁路控制直插 -------------
        .i_compute_or_ldr_mode    (i_compute_or_ldr_mode), // 0:计算模式 1:Load/Store 模式 (全局切换信号，优先级高于所有局部控制信号)
        .i_v_h                    (i_v_h),
        .i_tile_type              (i_tile_type    ), 
        .i_sub_za_en              (w_sub_za_en),
        .i_sub_za_slice_data      (w_sub_za_slice_data),
        .i_sub_za_slice_p         (w_sub_za_slice_p),
        
        .o_ZA_Array               (o_ZA_Array),
        .o_pe_exception           (o_pe_exception)
    );

endmodule