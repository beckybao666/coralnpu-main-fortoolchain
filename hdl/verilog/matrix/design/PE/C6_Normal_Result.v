
`timescale 1ns/1ps

/*
    Function    : Output normalized floating-point result with exponent adjustment
    Description : Supports FP16, FP32, and BF16 formats; adds normalization shift to biased exponent
*/

module C6_Normal_Result #(
    parameter IN_WIDTH = 48,
    parameter EXP_WIDTH = 8
)(
    input                       i_Sign,                  // Sign bit
    input  [EXP_WIDTH:0]        i_biased_exp_round,         // 
    input  [24:0]               i_int_mant_round,          // Rounded mantissa
    input  [1:0]                i_Data_Width,            // 0 = FP16, 1 = FP32, 2 = BF16
    input                       i_N                 ,
    output [31:0]               o_Normal_Result          // 
);
    assign o_Normal_Result =
    (i_Data_Width == 2'd0) ? {16'd0, i_Sign, i_biased_exp_round[4:0], i_int_mant_round[9:0]} :
    (i_Data_Width == 2'd1) ? {i_Sign, i_biased_exp_round[7:0], i_int_mant_round[22:0]} :
    (i_Data_Width == 2'd2) ? {16'd0, i_Sign, i_biased_exp_round[7:0], i_int_mant_round[6:0]} :
                             32'd0;

endmodule