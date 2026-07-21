`timescale 1ns/1ps

`ifndef VCS_FSDB
`include "Macro_Definition.v"
`endif

/*
    Function    : 
    Description : 
*/

module C1_FPMultiplyComb (
    input                i_Compute_Mode         ,
    input      [ 2:0]    i_Compute_Precision    ,
    input                i_Is_Widening          ,
    input                i_Add_or_Subtract      ,
    input                i_ZmIsSigned           ,
    input                i_ZnIsSigned           ,
    input                i_Num_of_Vector_Group  ,
    input      [  1:0]   i_Vector_Group_Num     ,
    input      [ 19:0]   i_Exception_Handling   ,
    input      [ 31:0]   i_ZA_Base_Address      ,
    input      [ 3:0]    i_Active_Element_A     ,
    input      [ 3:0]    i_Active_Element_B     ,
    input      [ 31:0]   i_Operand_A            ,
    input      [ 31:0]   i_Operand_B            ,
    input      [127:0]   i_Operand_C            ,
    input  [  3:0]    i_Product_Active       ,
    output     [  2:0]   o_Precision_Addend     ,
    output     [127:0]   o_Result               ,
    output     [  3:0]   o_OutSign              ,
    output     [ 35:0]   o_OutExpo              ,
    output               o_IsBfloat16           ,
    output               o_N                    ,
    output     [ 11:0]   o_TypeA                ,
    output     [  3:0]   o_SignA                ,
    output     [ 31:0]   o_ExpoA                ,
    output     [  3:0]   o_Is_Exception         ,
    output     [ 95:0]   o_MantA                ,
    output               o_Keep_Expo_signed     ,
    output               o_Internal_Acc         ,
    output               o_FMOP_FP16_Non_Widening ,
    output               o_Widening_SBF         
);

wire [ 11:0]    T_TypeA                ;
wire [  3:0]    T_SignA                ;
wire [127:0]    T_ValueA               ;
wire [  5:0]    T_Type1                ;
wire [  1:0]    T_Sign1                ;
wire [ 15:0]    T_Expo1                ;
wire [ 47:0]    T_Mant1                ;
wire [ 63:0]    T_Value1               ;
wire [  2:0]    T_Precision_Operand1   ;
wire [  5:0]    T_Type2                ;
wire [  1:0]    T_Sign2                ;
wire [ 15:0]    T_Expo2                ;
wire [ 47:0]    T_Mant2                ;
wire [ 63:0]    T_Value2               ;
wire [  2:0]    T_Precision_Operand2   ;
wire [ 31:0]    T_Operand_A            ;
wire [ 31:0]    T_Operand_B            ;
wire [ 31:0]    T_Operand_A_8          ;
wire [ 31:0]    T_Operand_B_8          ;
wire [ 31:0]    T_Operand_A_16         ;
wire [ 31:0]    T_Operand_B_16         ;
wire [ 31:0]    T_Operand_A_32         ;
wire [ 31:0]    T_Operand_B_32         ;
wire            is_8_bits              ;
wire            is_16_bits             ;
wire            is_32_bits             ;
wire            o_FMLAL                ;

wire [127:0] C1_Result_raw;
wire [  3:0] C1_Is_Exception_raw;
wire         fp32_mul_lane_active;
wire [ 3:0]  C1_OutSign_raw;
wire [35:0]  C1_OutExpo_raw;
wire        fp16_widen_outer;
wire [3:0]  fp16_widen_product_active;
wire [3:0]  c1_lane_active_mask;

wire [3:0]   C1_Is_Exception_masked;
wire [127:0] C1_Result_masked;
wire [3:0]   C1_OutSign_masked;
wire [35:0]  C1_OutExpo_masked;

wire        fp16_widen_dot_active;
wire [3:0]  c1_exception_active_mask;
wire fp16_bf16_widen_outer;
wire C1_Result_raw_lane3_is_fp32_nan;
wire [3:0] Product_Active_Effective;
wire        fp16_nonwiden_outer;
wire [3:0]  fp16_nonwiden_inactive_default_nan;
wire [3:0]  c1_sign_active_mask;
wire [3:0]  active_element_a_eff;
wire [3:0]  active_element_b_eff;
genvar i;

assign is_8_bits                    = (i_Compute_Precision == `INT8)                                    ;
assign is_16_bits                   = ((i_Compute_Precision == `BF16) | (i_Compute_Precision == `FP16) | (i_Compute_Precision == `INT16)) ;
assign is_32_bits                   = ((i_Compute_Precision == `FP32))                                  ;
assign active_element_a_eff         = i_Active_Element_A | {4{(i_Compute_Mode == `Inner_Product)}}       ;
assign active_element_b_eff         = i_Active_Element_B | {4{(i_Compute_Mode == `Inner_Product)}}       ;

generate
    for(i = 0 ; i < 4 ; i = i + 1) begin
        assign T_Operand_A_8[8*i+:8] = {8{active_element_a_eff[i]}} & i_Operand_A[8*i+:8];
        assign T_Operand_B_8[8*i+:8] = {8{active_element_b_eff[i]}} & i_Operand_B[8*i+:8];
    end

    for(i = 0 ; i < 2 ; i = i + 1) begin
        assign T_Operand_A_16[16*i+:16] = {16{active_element_a_eff[2*i]}} & i_Operand_A[16*i+:16];
        assign T_Operand_B_16[16*i+:16] = {16{active_element_b_eff[2*i]}} & i_Operand_B[16*i+:16];
    end

endgenerate

assign T_Operand_A_32 = {32{active_element_a_eff[0]}} & i_Operand_A ;
assign T_Operand_B_32 = {32{active_element_b_eff[0]}} & i_Operand_B ;
assign T_Operand_A    = {32{is_8_bits}} & T_Operand_A_8 | {32{is_16_bits}} & T_Operand_A_16 | {32{is_32_bits}} & T_Operand_A_32 ;
assign T_Operand_B    = {32{is_8_bits}} & T_Operand_B_8 | {32{is_16_bits}} & T_Operand_B_16 | {32{is_32_bits}} & T_Operand_B_32 ;

C1_FPUnpackAll u_FPUnpackAll(
    .i_Compute_Mode        ( i_Compute_Mode        ),
    .i_Compute_Precision   ( i_Compute_Precision   ),
    .i_Is_Widening         ( i_Is_Widening         ),
    .i_Vector_Group_Num    ( i_Vector_Group_Num    ),
    .i_Exception_Handling  ( i_Exception_Handling  ),
    .i_Add_or_Subtract     ( i_Add_or_Subtract     ),
    .i_Operand_A           ( T_Operand_A           ),
    .i_Operand_B           ( T_Operand_B           ),
    .i_Operand_C           ( i_Operand_C           ),
    .i_FMLAL               ( o_FMLAL               ),
    .o_TypeA               ( o_TypeA               ),
    .o_SignA               ( o_SignA               ),
    .o_ExpoA               ( o_ExpoA               ),
    .o_MantA               ( o_MantA               ),
    .o_ValueA              ( T_ValueA              ),
    .o_Precision_Addend    ( o_Precision_Addend    ),
    .o_Type1               ( T_Type1               ),
    .o_Sign1               ( T_Sign1               ),
    .o_Expo1               ( T_Expo1               ),
    .o_Mant1               ( T_Mant1               ),
    .o_Value1              ( T_Value1              ),
    .o_Precision_Operand1  ( T_Precision_Operand1  ),
    .o_Type2               ( T_Type2               ),
    .o_Sign2               ( T_Sign2               ),
    .o_Expo2               ( T_Expo2               ),
    .o_Mant2               ( T_Mant2               ),
    .o_Value2              ( T_Value2              ),
    .o_Precision_Operand2  ( T_Precision_Operand2  ),
    .o_OutSign             ( C1_OutSign_raw             ),
    .o_OutExpo             ( C1_OutExpo_raw             ),
    .o_IsBfloat16          ( o_IsBfloat16          ),
    .o_N                   ( o_N                   )
);



C1_ExceptionHandling u_ExceptionHandling(
    .i_Operand_A           ( T_Operand_A           ),
    .i_Operand_B           ( T_Operand_B           ),
    .i_Operand_C           ( i_Operand_C           ),
    .i_TypeA               ( o_TypeA               ),
    .i_SignA               ( o_SignA               ),
    .i_Precision_Addend    ( o_Precision_Addend    ),
    .i_Type1               ( T_Type1               ),
    .i_Sign1               ( T_Sign1               ),
    .i_Type2               ( T_Type2               ),
    .i_Sign2               ( T_Sign2               ),
    .i_Compute_Mode        ( i_Compute_Mode        ),
    .i_Is_Widening         ( i_Is_Widening         ),
    .i_Vector_Group_Num    ( i_Vector_Group_Num    ),
    .i_Compute_Precision   ( i_Compute_Precision   ),
    .i_Exception_Handling  ( i_Exception_Handling  ),
    .o_Is_Exception        ( C1_Is_Exception_raw        ),
    .o_Result              ( C1_Result_raw              ),
    .o_Keep_Expo_signed    ( o_Keep_Expo_signed    ),
    .o_Internal_Acc        ( o_Internal_Acc        ),
    .o_Widening_SBF        ( o_Widening_SBF        ),
    .FMOP_FP16_Non_Widening ( o_FMOP_FP16_Non_Widening),
    .o_FMLAL               ( o_FMLAL               )
);


assign fp16_nonwiden_outer =
        (i_Compute_Mode == `Outer_Product) &&
        (i_Compute_Precision == `FP16) &&
        (i_Is_Widening == `Operands_Is_Not_Widening);

assign fp16_nonwiden_inactive_default_nan[0] =
        fp16_nonwiden_outer &&
        !fp16_widen_product_active[0] &&
        (C1_Result_raw[31:0] == 32'h00007e00);

assign fp16_nonwiden_inactive_default_nan[1] =
        fp16_nonwiden_outer &&
        !fp16_widen_product_active[1] &&
        (C1_Result_raw[63:32] == 32'h00007e00);

assign fp16_nonwiden_inactive_default_nan[2] =
        fp16_nonwiden_outer &&
        !fp16_widen_product_active[2] &&
        (C1_Result_raw[95:64] == 32'h00007e00);

assign fp16_nonwiden_inactive_default_nan[3] =
        fp16_nonwiden_outer &&
        !fp16_widen_product_active[3] &&
        (C1_Result_raw[127:96] == 32'h00007e00);
assign Product_Active_Effective =
        o_FMOP_FP16_Non_Widening ? i_Product_Active : 4'b1111;
assign C1_Result_raw_lane3_is_fp32_nan =
        (C1_Result_raw[126:119] == 8'hff) &&
        (C1_Result_raw[118:96]  != 23'd0);
assign fp16_bf16_widen_outer =
        (i_Compute_Mode == `Outer_Product) &&
        ((i_Compute_Precision == `FP16) ||
         (i_Compute_Precision == `BF16)) &&
        i_Is_Widening;

assign fp16_widen_outer =
        (i_Compute_Mode == `Outer_Product) &&
        (i_Compute_Precision == `FP16) &&
        i_Is_Widening;

assign fp16_widen_product_active[0] = active_element_a_eff[0] & active_element_b_eff[0];
assign fp16_widen_product_active[1] = active_element_a_eff[0] & active_element_b_eff[2];
assign fp16_widen_product_active[2] = active_element_a_eff[2] & active_element_b_eff[0];
assign fp16_widen_product_active[3] = active_element_a_eff[2] & active_element_b_eff[2];

assign fp16_widen_dot_active =
        fp16_widen_product_active[0] |
        fp16_widen_product_active[3];
assign c1_exception_active_mask =
        fp16_bf16_widen_outer ?
            {(fp16_widen_product_active[3] |
              (fp16_widen_dot_active & C1_Result_raw_lane3_is_fp32_nan)),
             fp16_widen_product_active[2],
             fp16_widen_product_active[1],
             fp16_widen_dot_active} :
            4'b1111;


assign c1_lane_active_mask =
        fp16_bf16_widen_outer ? fp16_widen_product_active :
                                4'b1111;
assign c1_sign_active_mask =
        fp16_bf16_widen_outer ? c1_exception_active_mask :
                                c1_lane_active_mask;
assign C1_Is_Exception_masked =
        C1_Is_Exception_raw & c1_exception_active_mask;
assign C1_Result_masked = {
    ({32{c1_exception_active_mask[3] & ~fp16_nonwiden_inactive_default_nan[3]}} & C1_Result_raw[127:96]),
    ({32{c1_exception_active_mask[2] & ~fp16_nonwiden_inactive_default_nan[2]}} & C1_Result_raw[95:64]),
    ({32{c1_exception_active_mask[1] & ~fp16_nonwiden_inactive_default_nan[1]}} & C1_Result_raw[63:32]),
    ({32{c1_exception_active_mask[0] & ~fp16_nonwiden_inactive_default_nan[0]}} & C1_Result_raw[31:0])
};

assign C1_OutSign_masked = C1_OutSign_raw & c1_sign_active_mask;

assign C1_OutExpo_masked = {
    ({9{c1_lane_active_mask[3]}} & C1_OutExpo_raw[35:27]),
    ({9{c1_lane_active_mask[2]}} & C1_OutExpo_raw[26:18]),
    ({9{c1_lane_active_mask[1]}} & C1_OutExpo_raw[17:9]),
    ({9{c1_lane_active_mask[0]}} & C1_OutExpo_raw[8:0])
};

assign fp32_mul_lane_active = active_element_a_eff[0] & active_element_b_eff[0];

assign o_Is_Exception =
        (is_32_bits && !fp32_mul_lane_active) ? 4'b0000 :
                                                C1_Is_Exception_masked;

assign o_Result =
        (is_32_bits && !fp32_mul_lane_active) ? 128'd0 :
                                                C1_Result_masked;

assign o_OutSign =
        (is_32_bits && !fp32_mul_lane_active) ? 4'b0000 :
                                                C1_OutSign_masked;

assign o_OutExpo =
        (is_32_bits && !fp32_mul_lane_active) ? 36'd0 :
                                                C1_OutExpo_masked;


endmodule
