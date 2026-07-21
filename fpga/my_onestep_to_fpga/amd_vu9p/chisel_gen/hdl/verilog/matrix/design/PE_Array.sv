// `timescale 1ns/1ps
// `include "/home/zhaoyingjie/SME/SME/rtl/src/Macro_Definition.v"
`include "hdl/verilog/matrix/design/PE/Macro_Definition.v"

module PE_Array (
    input            clk,
    input            rst_n,

    input            i_ZA_Clear,  //ZA清零信号，置位时清零内部ZA状态，优先级高于其他控制信号
    // Global Control Signals
    input            i_Compute_Mode,
    input  [ 2:0]    i_Compute_Precision,
    input            i_Is_Widening,
    input            i_Add_or_Subtract,
    input            i_ZmIsSigned,
    input            i_ZnIsSigned,
    input            i_Num_of_Vector_Group,
    input  [ 1:0]    i_Vector_Group_Num,
    input  [19:0]    i_Exception_Handling,
    input  [31:0]    i_ZA_Base_Address,
    input  [ 1:0]    i_ZA_da,
    input  [ 2:0]    i_Slice_Offset,
    
    // Data Vectors (512-bit SVL) - up to 4 groups for Multi-Vector
    input  [511:0]   i_VectorA_0,
    input  [511:0]   i_VectorA_1,
    input  [511:0]   i_VectorA_2,
    input  [511:0]   i_VectorA_3,
    input  [511:0]   i_VectorB_0,
    input  [511:0]   i_VectorB_1,
    input  [511:0]   i_VectorB_2,
    input  [511:0]   i_VectorB_3,
    input  [63:0]    i_Active_Element_A, 
    input  [63:0]    i_Active_Element_B,
    
    // Load/Store data and control
    input            i_compute_or_ldr_mode, // 0:计算模式 1:Load/Store 模式 (全局切换信号，优先级高于所有局部控制信号)
    input            i_v_h,
    input  [2:0]     i_tile_type,
    input  [ 3:0]    i_sub_za_en         [0:15][0:15],
    input  [31:0]    i_sub_za_slice_data [0:15][0:15][0:3],
    input  [ 3:0]    i_sub_za_slice_p    [0:15][0:15][0:3],
    // -------------------------------------------------------------

    output [127:0]   o_ZA_Array [0:15][0:15],
    output [3:0]     o_pe_exception
);

    genvar i, j;
    wire [3:0] pe_exception [0:15][0:15];
    logic [3:0] exception_or;

    always_comb begin
        exception_or = 4'd0;
        for (int er = 0; er < 16; er++) begin
            for (int ec = 0; ec < 16; ec++) begin
                exception_or |= pe_exception[er][ec];
            end
        end
    end

    assign o_pe_exception = exception_or;
    generate
        for (i = 0; i < 16; i = i + 1) begin : ROW
            
            wire is_slice_mode = (i_Compute_Mode == `Inner_Product);
            wire [3:0] slot_mask;
            wire [1:0] group_idx;

            PE_Array_Control u_PE_Array_Control (

                .i_ZA_da               ( i_ZA_da               ),
                .i_PE_Row_ID           ( i[3:0]                ),
                .i_Compute_Mode        ( i_Compute_Mode        ),
                .i_ZA_Base_Address     ( i_ZA_Base_Address     ),
                .i_Slice_Offset        ( i_Slice_Offset        ),
                .i_Num_of_Vector_Group ( i_Num_of_Vector_Group ),
                .i_Vector_Group_Num    ( i_Vector_Group_Num    ),
                .i_Compute_Precision   ( i_Compute_Precision   ),
                .i_Is_Widening         ( i_Is_Widening         ),
                .o_Slot_Mask           ( slot_mask             ),
                .o_Group_Idx           ( group_idx             )
            );

            // Mux: select the vector pair for this row based on group_idx
            reg [511:0] sel_VectorA;
            reg [511:0] sel_VectorB;

            always @(*) begin
                case(group_idx)
                    2'd0: begin sel_VectorA = i_VectorA_0;
                                sel_VectorB = i_VectorB_0;
                            end
                    2'd1: begin sel_VectorA = i_VectorA_1;
                                sel_VectorB = i_VectorB_1;
                            end
                    2'd2: begin sel_VectorA = i_VectorA_2;
                                sel_VectorB = i_VectorB_2;
                            end
                    2'd3: begin sel_VectorA = i_VectorA_3;
                                sel_VectorB = i_VectorB_3;
                            end
                endcase
            end

            for (j = 0; j < 16; j = j + 1) begin : COL
                
                // Operand Distribution
                // Outer Mode: A=Broadcast to Row (index i), B=Broadcast to Col (index j)
                // Slice Mode: A=per-group element (index j), B=per-group element (index j)
                wire [31:0] w_OpA = is_slice_mode ? sel_VectorA[j*32 +: 32] : i_VectorA_0[i*32 +: 32];
                wire [31:0] w_OpB = is_slice_mode ? sel_VectorB[j*32 +: 32] : i_VectorB_0[j*32 +: 32];
                
                wire [31:0] pe_za_0, pe_za_1, pe_za_2, pe_za_3;

                PE_Node u_PE_Node (
                    .clk                    ( clk                    ),
                    .rst_n                  ( rst_n                  ),
                    .i_ZA_Clear             ( i_ZA_Clear             ),
                    .i_Compute_Mode         ( i_Compute_Mode         ),
                    .i_Compute_Precision    ( i_Compute_Precision    ),
                    .i_Is_Widening          ( i_Is_Widening          ),
                    .i_Add_or_Subtract      ( i_Add_or_Subtract      ),
                    .i_ZmIsSigned           ( i_ZmIsSigned           ),
                    .i_ZnIsSigned           ( i_ZnIsSigned           ),
                    .i_Num_of_Vector_Group  ( i_Num_of_Vector_Group  ),
                    .i_Vector_Group_Num     ( i_Vector_Group_Num     ),
                    .i_Exception_Handling   ( i_Exception_Handling   ),
                    .i_ZA_Base_Address      ( i_ZA_Base_Address      ),
                    .i_PE_Row_ID            ( i[3:0]                 ),
                    .i_Slot_Mask            ( slot_mask              ),
                    // --- 新增: 将 3D 矩阵剥离为一维引脚传入当前 PE_Node ---
                    .i_compute_or_ldr_mode    ( i_compute_or_ldr_mode    ), // 0:计算模式 1:Load/Store 模式 (全局切换信号，优先级高于所有局部控制信号)
                    .i_v_h                  ( i_v_h                        ),
                    .i_tile_type            ( i_tile_type                  ),
                    .i_ldr_data_we          ( i_sub_za_en[i][j]            ),
                    .i_ldr_data_0           ( i_sub_za_slice_data[i][j][0] ),
                    .i_ldr_data_1           ( i_sub_za_slice_data[i][j][1] ),
                    .i_ldr_data_2           ( i_sub_za_slice_data[i][j][2] ),
                    .i_ldr_data_3           ( i_sub_za_slice_data[i][j][3] ),
                    .i_ldr_p_0              ( i_sub_za_slice_p[i][j][0]    ),
                    .i_ldr_p_1              ( i_sub_za_slice_p[i][j][1]    ),
                    .i_ldr_p_2              ( i_sub_za_slice_p[i][j][2]    ),
                    .i_ldr_p_3              ( i_sub_za_slice_p[i][j][3]    ),
                    //-------------------------------------------------------
                    .i_Active_Element_A     ( i_Active_Element_A[i*4 +: 4] ),
                    .i_Active_Element_B     ( i_Active_Element_B[j*4 +: 4] ),
                    .i_Operand_A            ( w_OpA                  ),
                    .i_Operand_B            ( w_OpB                  ),
                    .o_za_val_0             ( pe_za_0                ),
                    .o_za_val_1             ( pe_za_1                ),
                    .o_za_val_2             ( pe_za_2                ),
                    .o_za_val_3             ( pe_za_3                ),
                    .o_pe_exception         ( pe_exception[i][j]     )
                );
                assign o_ZA_Array[i][j] = {pe_za_3, pe_za_2, pe_za_1, pe_za_0};
            end
        end
    endgenerate

endmodule


