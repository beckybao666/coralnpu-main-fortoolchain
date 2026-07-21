module C1_Mult_ALL (
    // ---------- shared operands ----------
    input  [31:0]  i_operand1,             
    input  [31:0]  i_operand2,    
    
    input  [19:0]      i_Exception_Handling ,         

    // ---------- int controls ----------
    input          i_ZmIsSigned,
    input          i_ZnIsSigned,
    input  [3:0]   i_Active_Element_A,
    input  [3:0]   i_Active_Element_B,
    input          i_Compute_Mode,

    // ---------- fp controls ----------
    input          FMOP_FP16_Non_Widening,

    // ---------- unified mode ----------
    input  [2:0]   i_Mode,                  // covers FP32/FP16/BF16/FP8/INT8/INT16

    output [31:0]  o_AddZA,
    output [63:0]  o_Product,
    output [191:0] o_Mant
);
    wire [3:0] activeA_eff = i_Active_Element_A | {4{~i_Compute_Mode}};
    wire [3:0] activeB_eff = i_Active_Element_B | {4{~i_Compute_Mode}};

    wire mode_in_fp16  = (i_Mode == `FP16);
    // wire [2:0] mode_eff = (mode_in_fp16 & FMOP_FP16_Non_Widening) ? `FP16_4 : i_Mode;
    wire [2:0] mode_eff = (mode_in_fp16) ? `FP16_4 : i_Mode;

    wire is_int8  = (mode_eff == `INT8);
    wire is_int16 = (mode_eff == `INT16);
    wire is_int   = is_int8 | is_int16;

    wire is_fp32  = (mode_eff == `FP32);
    wire is_fp16  = (mode_eff == `FP16);
    wire is_fp164 = (mode_eff == `FP16_4);
    wire is_bf16  = (mode_eff == `BF16);
    wire is_fp8   = (mode_eff == `FP8);
    wire is_fp16_like = is_fp164;
    wire is_fp    = is_fp32 | is_fp16_like | is_bf16 | is_fp8;



    wire [31:0] operand1_int8 = i_operand1 & {
        {8{activeA_eff[3]}},
        {8{activeA_eff[2]}},
        {8{activeA_eff[1]}},
        {8{activeA_eff[0]}}
    };

    wire [31:0] operand2_int8 = i_operand2 & {
        {8{activeB_eff[3]}},
        {8{activeB_eff[2]}},
        {8{activeB_eff[1]}},
        {8{activeB_eff[0]}}
    };

    wire [31:0] operand1_int16 = i_operand1 & {
        {16{activeA_eff[2]}},
        {16{activeA_eff[0]}}
    };

    wire [31:0] operand2_int16 = i_operand2 & {
        {16{activeB_eff[2]}},
        {16{activeB_eff[0]}}
    };

    wire fp_is_8  = is_fp8;
    wire fp_is_16 = is_fp16_like | is_bf16;   // FP16_4 按 16-bit lane mask
    wire fp_is_32 = is_fp32;

    wire [31:0] fp_op1_8;
    wire [31:0] fp_op2_8;
    wire [31:0] fp_op1_16;
    wire [31:0] fp_op2_16;
    wire [31:0] fp_op1_32;
    wire [31:0] fp_op2_32;

    genvar gi;
    generate
        for (gi = 0; gi < 4; gi = gi + 1) begin : GEN_FP8_MASK
            assign fp_op1_8[8*gi +: 8] = {8{activeA_eff[gi]}} & i_operand1[8*gi +: 8];
            assign fp_op2_8[8*gi +: 8] = {8{activeB_eff[gi]}} & i_operand2[8*gi +: 8];
        end

        for (gi = 0; gi < 2; gi = gi + 1) begin : GEN_FP16_BF16_MASK
            assign fp_op1_16[16*gi +: 16] = {16{activeA_eff[2*gi]}} & i_operand1[16*gi +: 16];
            assign fp_op2_16[16*gi +: 16] = {16{activeB_eff[2*gi]}} & i_operand2[16*gi +: 16];
        end
    endgenerate

    assign fp_op1_32 = {32{activeA_eff[0]}} & i_operand1;
    assign fp_op2_32 = {32{activeB_eff[0]}} & i_operand2;

    reg [31:0] fp_operand1_masked;
    reg [31:0] fp_operand2_masked;

    always @(*) begin
        fp_operand1_masked = 32'd0;
        fp_operand2_masked = 32'd0;

        case (1'b1)
            fp_is_32: begin
                fp_operand1_masked = fp_op1_32;
                fp_operand2_masked = fp_op2_32;
            end

            fp_is_16: begin
                fp_operand1_masked = fp_op1_16;
                fp_operand2_masked = fp_op2_16;
            end

            fp_is_8: begin
                fp_operand1_masked = fp_op1_8;
                fp_operand2_masked = fp_op2_8;
            end

            default: begin
            end
        endcase
    end

    wire FPCR_FIZ  = i_Exception_Handling[ 0];
    wire FPCR_AH   = i_Exception_Handling[ 1];
    wire FPCR_FZ16 = i_Exception_Handling[12];
    wire FPCR_FZ   = i_Exception_Handling[17];

    wire ALTFP = (`FEAT_AFP == 1'd1);
    wire FIZ   = ALTFP & FPCR_FIZ;
    wire FZ    = FPCR_FZ & (ALTFP & FPCR_AH);

    wire [31:0] A_m = fp_operand1_masked;
    wire [31:0] B_m = fp_operand2_masked;

    wire zA32 = (A_m[30:23] == 8'd0) & ((A_m[22:0] == 23'd0) | FZ | FIZ);
    wire zB32 = (B_m[30:23] == 8'd0) & ((B_m[22:0] == 23'd0) | FZ | FIZ);

    wire zA16_0 = (A_m[14:10] == 5'd0) & ((A_m[ 9: 0] == 10'd0) | FPCR_FZ16);
    wire zA16_1 = (A_m[30:26] == 5'd0) & ((A_m[25:16] == 10'd0) | FPCR_FZ16);
    wire zB16_0 = (B_m[14:10] == 5'd0) & ((B_m[ 9: 0] == 10'd0) | FPCR_FZ16);
    wire zB16_1 = (B_m[30:26] == 5'd0) & ((B_m[25:16] == 10'd0) | FPCR_FZ16);

    wire zAbf_0 = (A_m[14: 7] == 8'd0) & ((A_m[ 6: 0] == 7'd0) | FPCR_FZ16);
    wire zAbf_1 = (A_m[30:23] == 8'd0) & ((A_m[22:16] == 7'd0) | FPCR_FZ16);
    wire zBbf_0 = (B_m[14: 7] == 8'd0) & ((B_m[ 6: 0] == 7'd0) | FPCR_FZ16);
    wire zBbf_1 = (B_m[30:23] == 8'd0) & ((B_m[22:16] == 7'd0) | FPCR_FZ16);

    wire zA8_0 = (A_m[ 7: 0] == 8'd0);
    wire zA8_1 = (A_m[15: 8] == 8'd0);
    wire zA8_2 = (A_m[23:16] == 8'd0);
    wire zA8_3 = (A_m[31:24] == 8'd0);

    wire zB8_0 = (B_m[ 7: 0] == 8'd0);
    wire zB8_1 = (B_m[15: 8] == 8'd0);
    wire zB8_2 = (B_m[23:16] == 8'd0);
    wire zB8_3 = (B_m[31:24] == 8'd0);

    wire [31:0] fpA =
        is_fp32 ? (zA32 ? 32'd0 : A_m) :
        is_fp16_like ? { (zA16_1 ? 16'd0 : A_m[31:16]),
                         (zA16_0 ? 16'd0 : A_m[15: 0]) } :
        is_bf16 ? { (zAbf_1 ? 16'd0 : A_m[31:16]),
                    (zAbf_0 ? 16'd0 : A_m[15: 0]) } :
        is_fp8  ? { (zA8_3 ? 8'd0 : A_m[31:24]),
                    (zA8_2 ? 8'd0 : A_m[23:16]),
                    (zA8_1 ? 8'd0 : A_m[15: 8]),
                    (zA8_0 ? 8'd0 : A_m[ 7: 0]) } :
        A_m;

    wire [31:0] fpB =
        is_fp32 ? (zB32 ? 32'd0 : B_m) :
        is_fp16_like ? { (zB16_1 ? 16'd0 : B_m[31:16]),
                         (zB16_0 ? 16'd0 : B_m[15: 0]) } :
        is_bf16 ? { (zBbf_1 ? 16'd0 : B_m[31:16]),
                    (zBbf_0 ? 16'd0 : B_m[15: 0]) } :
        is_fp8  ? { (zB8_3 ? 8'd0 : B_m[31:24]),
                    (zB8_2 ? 8'd0 : B_m[23:16]),
                    (zB8_1 ? 8'd0 : B_m[15: 8]),
                    (zB8_0 ? 8'd0 : B_m[ 7: 0]) } :
        B_m;



    wire [31:0] int_iA = is_int16 ? operand1_int16 : operand1_int8;
    wire [31:0] int_iB = is_int16 ? operand2_int16 : operand2_int8;

    wire [7:0]  exp32A  = fpA[30:23];
    wire [7:0]  exp32B  = fpB[30:23];
    wire        hid32A  = (|exp32A) & (~&exp32A);
    wire        hid32B  = (|exp32B) & (~&exp32B);
    wire [23:0] frac32A = {hid32A, fpA[22:0]};
    wire [23:0] frac32B = {hid32B, fpB[22:0]};

    wire [4:0]  exp16A0 = fpA[14:10];
    wire [4:0]  exp16A1 = fpA[30:26];
    wire [4:0]  exp16B0 = fpB[14:10];
    wire [4:0]  exp16B1 = fpB[30:26];

    wire        hid16A0 = (|exp16A0) & (~&exp16A0);
    wire        hid16A1 = (|exp16A1) & (~&exp16A1);
    wire        hid16B0 = (|exp16B0) & (~&exp16B0);
    wire        hid16B1 = (|exp16B1) & (~&exp16B1);

    wire [10:0] frac16A0 = {hid16A0, fpA[ 9: 0]};
    wire [10:0] frac16A1 = {hid16A1, fpA[25:16]};
    wire [10:0] frac16B0 = {hid16B0, fpB[ 9: 0]};
    wire [10:0] frac16B1 = {hid16B1, fpB[25:16]};

    wire [7:0]  expbfA0 = fpA[14:7];
    wire [7:0]  expbfA1 = fpA[30:23];
    wire [7:0]  expbfB0 = fpB[14:7];
    wire [7:0]  expbfB1 = fpB[30:23];

    wire        hidbfA0 = (|expbfA0) & (~&expbfA0);
    wire        hidbfA1 = (|expbfA1) & (~&expbfA1);
    wire        hidbfB0 = (|expbfB0) & (~&expbfB0);
    wire        hidbfB1 = (|expbfB1) & (~&expbfB1);

    wire [7:0]  fracbfA0 = {hidbfA0, fpA[ 6: 0]};
    wire [7:0]  fracbfA1 = {hidbfA1, fpA[22:16]};
    wire [7:0]  fracbfB0 = {hidbfB0, fpB[ 6: 0]};
    wire [7:0]  fracbfB1 = {hidbfB1, fpB[22:16]};

    wire [31:0] packA_fp32 = {8'd0, frac32A};
    wire [31:0] packB_fp32 = {8'd0, frac32B};

    wire [31:0] packA_fp16 = {5'd0, frac16A1, 5'd0, frac16A0};
    wire [31:0] packB_fp16 = {5'd0, frac16B1, 5'd0, frac16B0};

    wire [31:0] packA_bf16 = {8'd0, fracbfA1, 8'd0, fracbfA0};
    wire [31:0] packB_bf16 = {8'd0, fracbfB1, 8'd0, fracbfB0};

    wire [31:0] packA_fp8  = fpA;
    wire [31:0] packB_fp8  = fpB;
    reg [31:0] core_iA;
    reg [31:0] core_iB;

    always @(*) begin
        core_iA = int_iA;
        core_iB = int_iB;
        case (1'b1)
            is_fp32: begin
                core_iA = packA_fp32;
                core_iB = packB_fp32;
            end
            is_fp16_like: begin
                core_iA = packA_fp16;
                core_iB = packB_fp16;
            end
            is_bf16: begin
                core_iA = packA_bf16;
                core_iB = packB_bf16;
            end
            is_fp8: begin
                core_iA = packA_fp8;
                core_iB = packB_fp8;
            end
            default: begin end
        endcase
    end

    wire core_signedA = is_int ? i_ZnIsSigned : 1'b0;
    wire core_signedB = is_int ? i_ZmIsSigned : 1'b0;

    wire [127:0] core_oP;

    C1_Booth_ALL u_mul_core (
        .mode      ( mode_eff     ),
        .i_SignedA ( core_signedA ),
        .i_SignedB ( core_signedB ),
        .i_A       ( core_iA      ),
        .i_B       ( core_iB      ),
        .o_P       ( core_oP      )
    );

    assign o_Product = is_int ? core_oP[63:0] : 64'd0;

    wire [31:0] w0 = core_oP[ 31:  0];
    wire [31:0] w1 = core_oP[ 63: 32];
    wire [31:0] w2 = core_oP[ 95: 64];
    wire [31:0] w3 = core_oP[127: 96];

    wire [23:0] p0_24 = w0[23:0];
    wire [23:0] p1_24 = w1[23:0];
    wire [23:0] p2_24 = w2[23:0];
    wire [23:0] p3_24 = w3[23:0];

    wire [47:0] fp32_prod48 = core_oP[47:0];

    wire [47:0] fp16_m00  = {24'd0, p0_24};
    wire [47:0] fp16_m01  = 48'd0;
    wire [47:0] fp16_m10  = 48'd0;
    wire [47:0] fp16_m11  = {24'd0, p1_24};

    wire [47:0] fp164_m00 = {24'd0, p0_24};
    wire [47:0] fp164_m01 = {24'd0, p1_24};
    wire [47:0] fp164_m10 = {24'd0, p2_24};
    wire [47:0] fp164_m11 = {24'd0, p3_24};

    wire [15:0] bf16_r0   = p0_24[15:0];
    wire [15:0] bf16_r1   = p1_24[15:0];
    wire [47:0] bf16_m00  = {bf16_r0, 32'd0};
    wire [47:0] bf16_m01  = 48'd0;
    wire [47:0] bf16_m10  = 48'd0;
    wire [47:0] bf16_m11  = {bf16_r1, 32'd0};

    wire [47:0] fp8_m00   = {38'd0, w0[9:0]};
    wire [47:0] fp8_m01   = {38'd0, w1[9:0]};
    wire [47:0] fp8_m10   = {38'd0, w2[9:0]};
    wire [47:0] fp8_m11   = {38'd0, w3[9:0]};

    wire [47:0] T_Mant00 =
          ({48{is_fp32 }} & fp32_prod48)
        | ({48{is_fp16 }} & fp16_m00   )
        | ({48{is_fp164}} & fp164_m00  )
        | ({48{is_bf16 }} & bf16_m00   )
        | ({48{is_fp8  }} & fp8_m00    );

    wire [47:0] T_Mant01 =
          ({48{is_fp32 }} & fp32_prod48)
        | ({48{is_fp16 }} & fp16_m01   )
        | ({48{is_fp164}} & fp164_m01  )
        | ({48{is_bf16 }} & bf16_m01   )
        | ({48{is_fp8  }} & fp8_m01    );

    wire [47:0] T_Mant10 =
          ({48{is_fp32 }} & fp32_prod48)
        | ({48{is_fp16 }} & fp16_m10   )
        | ({48{is_fp164}} & fp164_m10  )
        | ({48{is_bf16 }} & bf16_m10   )
        | ({48{is_fp8  }} & fp8_m10    );

    wire [47:0] T_Mant11 =
          ({48{is_fp32 }} & fp32_prod48)
        | ({48{is_fp16 }} & fp16_m11   )
        | ({48{is_fp164}} & fp164_m11  )
        | ({48{is_bf16 }} & bf16_m11   )
        | ({48{is_fp8  }} & fp8_m11    );

    assign o_Mant = is_fp ? {T_Mant11, T_Mant10, T_Mant01, T_Mant00} : 192'd0;

endmodule
