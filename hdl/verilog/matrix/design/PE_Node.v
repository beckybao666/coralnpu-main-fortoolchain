// `timescale 1ns/1ps
// `include "/home/zhaoyingjie/SME/SME/rtl/src/Macro_Definition.v"
`include "Macro_Definition.v"

module PE_Node (
    input            clk,
    input            rst_n,
    input            i_flush,
    input            i_compute_valid,

    input            i_ZA_Clear,
    // PE Control Signals
    input            i_Compute_Mode,
    input  [ 2:0]    i_Compute_Precision,
    input            i_Is_Widening,
    input            i_Add_or_Subtract,
    input            i_ZmIsSigned,
    input            i_ZnIsSigned,
    input            i_Num_of_Vector_Group,
    input  [ 1:0]    i_Vector_Group_Num,
    input  [19:0]    i_Exception_Handling,
    
    // Explicit Control Inputs
    input  [31:0]    i_ZA_Base_Address,
    input  [ 3:0]    i_PE_Row_ID,
    input  [ 3:0]    i_Slot_Mask, // Activation Mask from PE_Array
    
    //LDR/STR Data and Control
    input i_compute_or_ldr_mode, // 0:锟斤拷锟斤拷模式 1:Load/Store 模式 (全锟斤拷锟叫伙拷锟脚号ｏ拷锟斤拷锟饺硷拷锟斤拷锟斤拷锟斤拷锟叫局诧拷锟斤拷锟斤拷锟脚猴拷)
    input            i_v_h,
    input  [2:0]     i_tile_type,
    input  [ 3:0]    i_ldr_data_we,
    input  [31:0]    i_ldr_data_0,
    input  [31:0]    i_ldr_data_1,
    input  [31:0]    i_ldr_data_2,
    input  [31:0]    i_ldr_data_3,
    input  [ 3:0]    i_ldr_p_0,
    input  [ 3:0]    i_ldr_p_1,
    input  [ 3:0]    i_ldr_p_2,
    input  [ 3:0]    i_ldr_p_3,

    // Operands
    input  [ 3:0]    i_Active_Element_A,
    input  [ 3:0]    i_Active_Element_B,
    input  [31:0]    i_Operand_A,
    input  [31:0]    i_Operand_B,
    
    // Outputs
    output [31:0]    o_za_val_0,
    output [31:0]    o_za_val_1,
    output [31:0]    o_za_val_2,
    output [31:0]    o_za_val_3,
    output [ 3:0]    o_pe_exception
);
    
    reg [127:0] w_Operand_C;
    
    wire [31:0] w_za_val_0, w_za_val_1, w_za_val_2, w_za_val_3;
    
    wire is_outer = (i_Compute_Mode == `Outer_Product);
    wire is_zah_nw_outer = is_outer && (i_Compute_Precision == `FP16) && (i_Is_Widening == `Operands_Is_Not_Widening);
    wire is_zah_nw_inner = !is_outer && (i_Compute_Precision == `FP16) && (i_Is_Widening == `Operands_Is_Not_Widening);

    // Operand C Construction Logic (Replaces PE_ZA_ReadData_Comb)
    always @(*) begin
        if (is_outer) begin
            if (is_zah_nw_outer) begin
                // Condition 1: ZA.H Non-Widening Outer Product
                // Based on i_Slot_Mask:
                // da=0 -> Mask=0101 (Slot 0,2) -> Read Slot 0 as Low, Slot 2 as High?
                // Logic in ReadData_Comb was:
                // da=0 (read_slot_idx=0) -> {0, val2, val0}
                // da=1 (read_slot_idx=1) -> {0, val3, val1}
                // i_Slot_Mask tells us which are active.
                if (i_Slot_Mask[0]) begin // da=0: rows 0 and 2 hold the ZA.H 2x2 block
                    w_Operand_C = {
                        16'd0, w_za_val_2[31:16],  // A1*B1 addend
                        16'd0, w_za_val_2[15:0],   // A1*B0 addend
                        16'd0, w_za_val_0[31:16],  // A0*B1 addend
                        16'd0, w_za_val_0[15:0]    // A0*B0 addend
                    };
                end else begin // da=1: rows 1 and 3 hold the ZA.H 2x2 block
                    w_Operand_C = {
                        16'd0, w_za_val_3[31:16],  // A1*B1 addend
                        16'd0, w_za_val_3[15:0],   // A1*B0 addend
                        16'd0, w_za_val_1[31:16],  // A0*B1 addend
                        16'd0, w_za_val_1[15:0]    // A0*B0 addend
                    };
                end
            end else begin
                // Condition 2: Generic Outer Product (ZA.S)
                // Select specific row based on active slot
                case(i_Slot_Mask)
                    4'b0001: w_Operand_C = {96'd0, w_za_val_0};
                    4'b0010: w_Operand_C = {96'd0, w_za_val_1};
                    4'b0100: w_Operand_C = {96'd0, w_za_val_2};
                    4'b1000: w_Operand_C = {96'd0, w_za_val_3};
                    default: w_Operand_C = 128'd0;
                endcase
            end
        end else begin
            // Condition 3: Inner Product (Vector Accumulation)
            // Splice rows based on i_Slot_Mask (nreg-dependent placement)
            if (is_zah_nw_inner) begin
                // FP16 non-widening inner product updates one ZA.H row word.
                // PE lane 0 produces the low halfword result, and PE lane 3
                // produces the high halfword result. Present the old low/high
                // halfwords as independent 32-bit FP16 addends to those lanes.
                case(i_Slot_Mask)
                    4'b0001: w_Operand_C = {16'd0, w_za_val_0[31:16], 64'd0, 16'd0, w_za_val_0[15:0]};
                    4'b0010: w_Operand_C = {16'd0, w_za_val_1[31:16], 64'd0, 16'd0, w_za_val_1[15:0]};
                    4'b0100: w_Operand_C = {16'd0, w_za_val_2[31:16], 64'd0, 16'd0, w_za_val_2[15:0]};
                    4'b1000: w_Operand_C = {16'd0, w_za_val_3[31:16], 64'd0, 16'd0, w_za_val_3[15:0]};
                    default: w_Operand_C = 128'd0;
                endcase
            end else begin
                case(i_Slot_Mask)
                    4'b0001: w_Operand_C = {96'd0, w_za_val_0};
                    4'b0010: w_Operand_C = {96'd0, w_za_val_1};
                    4'b0100: w_Operand_C = {96'd0, w_za_val_2};
                    4'b1000: w_Operand_C = {96'd0, w_za_val_3};
                    4'b0011: w_Operand_C = {64'd0, w_za_val_1, w_za_val_0};
                    4'b1100: w_Operand_C = {64'd0, w_za_val_3, w_za_val_2};
                    4'b1111: w_Operand_C = {w_za_val_3, w_za_val_2, w_za_val_1, w_za_val_0};
                    default: w_Operand_C = 128'd0;
                endcase
            end
        end
    end

    //=====================================================================
    // PE Instantiation
    //=====================================================================
    
    wire [127:0] w_PE_Result;
    wire [3:0]   w_PE_Exception;
    
    //---------------------------------------------------------------------
    // Pipeline Delay Logic for ZA Write Control
    //---------------------------------------------------------------------
    // The PE has variable latency:
    // - Integer Ops: 3 cycles
    // - FP Ops: 7 cycles
    // We must delay the Write Enable (Slot Mask) and Control Signals to match.
    
    wire is_int_op_in = (i_Compute_Precision == `INT32) || 
                        (i_Compute_Precision == `INT16) || 
                        (i_Compute_Precision == `INT8);
                        
    wire [3:0] nw_outer_product_active;

    assign nw_outer_product_active[0] = i_Active_Element_A[0] & i_Active_Element_B[0]; // A0 * B0
    assign nw_outer_product_active[1] = i_Active_Element_A[0] & i_Active_Element_B[2]; // A0 * B1
    assign nw_outer_product_active[2] = i_Active_Element_A[2] & i_Active_Element_B[0]; // A1 * B0
    assign nw_outer_product_active[3] = i_Active_Element_A[2] & i_Active_Element_B[2]; // A1 * B1

    wire [139:0] op_signature;
    reg  [139:0] op_signature_q;
    reg          op_signature_valid;
    wire         op_fire;
    wire [ 3:0]  gated_slot_mask;

    assign op_signature = {
        i_ZA_Clear,
        i_Compute_Mode,
        i_Compute_Precision,
        i_Is_Widening,
        i_Add_or_Subtract,
        i_ZmIsSigned,
        i_ZnIsSigned,
        i_Num_of_Vector_Group,
        i_Vector_Group_Num,
        i_Exception_Handling,
        i_ZA_Base_Address,
        i_Slot_Mask,
        i_Active_Element_A,
        i_Active_Element_B,
        i_Operand_A,
        i_Operand_B
    };
    // Only an accepted/in-flight ordinary compute may create a ZA write token.
    // Without this valid qualification, reset/flush release and idle-control
    // transitions can look like new operations to the signature deduplicator.
    assign op_fire = i_compute_valid &&
                     (!op_signature_valid || (op_signature != op_signature_q));
    assign gated_slot_mask = op_fire ? i_Slot_Mask : 4'b0000;

    // Payload to delay: FP16 NW product active(4), Slot_Mask(4), Int_Op(1), Mode(1), Precision(3), Widening(1)
    // Total 14 bits.
    reg [13:0] delay_pipe [0:6]; // 7 stages (Index 0 = Delay 1)
    
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            op_signature_q <= 140'd0;
            op_signature_valid <= 1'b0;
            delay_pipe[0] <= 14'd0;
            delay_pipe[1] <= 14'd0;
            delay_pipe[2] <= 14'd0;
            delay_pipe[3] <= 14'd0;
            delay_pipe[4] <= 14'd0;
            delay_pipe[5] <= 14'd0;
            delay_pipe[6] <= 14'd0;
        end else if (i_flush) begin
            op_signature_q <= 140'd0;
            op_signature_valid <= 1'b0;
            delay_pipe[0] <= 14'd0;
            delay_pipe[1] <= 14'd0;
            delay_pipe[2] <= 14'd0;
            delay_pipe[3] <= 14'd0;
            delay_pipe[4] <= 14'd0;
            delay_pipe[5] <= 14'd0;
            delay_pipe[6] <= 14'd0;
        end else begin
            if (i_compute_valid) begin
                op_signature_q <= op_signature;
                op_signature_valid <= 1'b1;
            end else begin
                op_signature_valid <= 1'b0;
            end
            delay_pipe[0] <= {nw_outer_product_active, gated_slot_mask, is_int_op_in, i_Compute_Mode, i_Compute_Precision, i_Is_Widening};
            delay_pipe[1] <= delay_pipe[0];
            delay_pipe[2] <= delay_pipe[1];
            delay_pipe[3] <= delay_pipe[2];
            delay_pipe[4] <= delay_pipe[3];
            delay_pipe[5] <= delay_pipe[4];
            delay_pipe[6] <= delay_pipe[5];
        end
    end
    
    // Selection Logic matching PE arbitration:
    // If the instruction at Delay 3 (Index 2) was Int, PE outputs it.
    // Else PE outputs instruction at Delay 7 (Index 6).
    wire int_op_at_3 = delay_pipe[2][5];
    
    wire [3:0] w_Slot_Mask_Delayed;
    wire       w_Compute_Mode_Delayed;
    wire [2:0] w_Compute_Precision_Delayed;
    wire       w_Is_Widening_Delayed;
    wire [3:0] w_NW_Product_Active_Delayed;
    
    assign {w_NW_Product_Active_Delayed, w_Slot_Mask_Delayed, w_Compute_Mode_Delayed, w_Compute_Precision_Delayed, w_Is_Widening_Delayed} =
           int_op_at_3 ? {delay_pipe[2][13:10], delay_pipe[2][9:6], delay_pipe[2][4], delay_pipe[2][3:1], delay_pipe[2][0]} :
                         {delay_pipe[6][13:10], delay_pipe[6][9:6], delay_pipe[6][4], delay_pipe[6][3:1], delay_pipe[6][0]};

    PE u_PE (
        .clk                    ( clk                    ),
        .rst_n                  ( rst_n                  ),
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
        .i_Active_Element_A     ( i_Active_Element_A     ),
        .i_Active_Element_B     ( i_Active_Element_B     ),
        .i_Operand_A            ( i_Operand_A            ),
        .i_Operand_B            ( i_Operand_B            ),
        .i_Operand_C            ( w_Operand_C            ),
        .o_Result               ( w_PE_Result            ),
        .o_Is_Exception         ( w_PE_Exception         )
    );

    //=====================================================================
    // ZA Write Logic
    //=====================================================================
    
    reg [31:0] w_comp_data_0, w_comp_data_1, w_comp_data_2, w_comp_data_3;
    
    // Derived delayed control signals for Write Logic
    wire is_outer_delayed = (w_Compute_Mode_Delayed == `Outer_Product);
    wire is_zah_nw_outer_delayed = is_outer_delayed && 
                                   (w_Compute_Precision_Delayed == `FP16) && 
                                   (w_Is_Widening_Delayed == `Operands_Is_Not_Widening);
    wire is_zah_nw_inner_delayed = !is_outer_delayed &&
                                   (w_Compute_Precision_Delayed == `FP16) &&
                                   (w_Is_Widening_Delayed == `Operands_Is_Not_Widening);
    wire is_fp32_slice_delayed = !is_outer_delayed &&
                                 (w_Compute_Precision_Delayed == `FP32);
    
    always @(*) begin
        if(|w_Slot_Mask_Delayed) begin
            if (is_zah_nw_outer_delayed) begin
                if (w_Slot_Mask_Delayed[0]) begin // da=0: write rows 0 and 2
                    w_comp_data_0 = {
                        w_NW_Product_Active_Delayed[1] ? w_PE_Result[47:32] : w_za_val_0[31:16],
                        w_NW_Product_Active_Delayed[0] ? w_PE_Result[15:0]  : w_za_val_0[15:0]
                    };
                    w_comp_data_1 = w_za_val_1;
                    w_comp_data_2 = {
                        w_NW_Product_Active_Delayed[3] ? w_PE_Result[111:96] : w_za_val_2[31:16],
                        w_NW_Product_Active_Delayed[2] ? w_PE_Result[79:64]  : w_za_val_2[15:0]
                    };
                    w_comp_data_3 = w_za_val_3;
                end else begin // da=1: write rows 1 and 3
                    w_comp_data_0 = w_za_val_0;
                    w_comp_data_1 = {
                        w_NW_Product_Active_Delayed[1] ? w_PE_Result[47:32] : w_za_val_1[31:16],
                        w_NW_Product_Active_Delayed[0] ? w_PE_Result[15:0]  : w_za_val_1[15:0]
                    };
                    w_comp_data_2 = w_za_val_2;
                    w_comp_data_3 = {
                        w_NW_Product_Active_Delayed[3] ? w_PE_Result[111:96] : w_za_val_3[31:16],
                        w_NW_Product_Active_Delayed[2] ? w_PE_Result[79:64]  : w_za_val_3[15:0]
                    };
                end
            end else if (is_outer_delayed) begin
                w_comp_data_0 = w_PE_Result[31:0];
                w_comp_data_1 = w_PE_Result[31:0];
                w_comp_data_2 = w_PE_Result[31:0];
                w_comp_data_3 = w_PE_Result[31:0];
            end else if (is_zah_nw_inner_delayed) begin
                // FP16 non-widening inner-product result is one ZA.H row word:
                // low half from PE lane 0, high half from PE lane 3.
                case(w_Slot_Mask_Delayed)
                    4'b0001: begin
                        w_comp_data_0 = {
                            w_NW_Product_Active_Delayed[3] ? w_PE_Result[111:96] : w_za_val_0[31:16],
                            w_NW_Product_Active_Delayed[0] ? w_PE_Result[15:0]   : w_za_val_0[15:0]
                        };
                        w_comp_data_1 = 32'd0;
                        w_comp_data_2 = 32'd0;
                        w_comp_data_3 = 32'd0;
                    end
                    4'b0010: begin
                        w_comp_data_0 = 32'd0;
                        w_comp_data_1 = {
                            w_NW_Product_Active_Delayed[3] ? w_PE_Result[111:96] : w_za_val_1[31:16],
                            w_NW_Product_Active_Delayed[0] ? w_PE_Result[15:0]   : w_za_val_1[15:0]
                        };
                        w_comp_data_2 = 32'd0;
                        w_comp_data_3 = 32'd0;
                    end
                    4'b0100: begin
                        w_comp_data_0 = 32'd0;
                        w_comp_data_1 = 32'd0;
                        w_comp_data_2 = {
                            w_NW_Product_Active_Delayed[3] ? w_PE_Result[111:96] : w_za_val_2[31:16],
                            w_NW_Product_Active_Delayed[0] ? w_PE_Result[15:0]   : w_za_val_2[15:0]
                        };
                        w_comp_data_3 = 32'd0;
                    end
                    4'b1000: begin
                        w_comp_data_0 = 32'd0;
                        w_comp_data_1 = 32'd0;
                        w_comp_data_2 = 32'd0;
                        w_comp_data_3 = {
                            w_NW_Product_Active_Delayed[3] ? w_PE_Result[111:96] : w_za_val_3[31:16],
                            w_NW_Product_Active_Delayed[0] ? w_PE_Result[15:0]   : w_za_val_3[15:0]
                        };
                    end
                    default: begin
                        w_comp_data_0 = 32'd0;
                        w_comp_data_1 = 32'd0;
                        w_comp_data_2 = 32'd0;
                        w_comp_data_3 = 32'd0;
                    end
                endcase
            end else begin
                // Slice Mode: Inverse of read splicing (nreg-dependent mapping)
                case(w_Slot_Mask_Delayed)
                    4'b0001: begin 
                        w_comp_data_0 = w_PE_Result[31:0]; 
                        w_comp_data_1 = 32'd0; 
                        w_comp_data_2 = 32'd0; 
                        w_comp_data_3 = 32'd0; 
                    end
                    4'b0010: begin 
                        w_comp_data_0 = 32'd0; 
                        w_comp_data_1 = is_fp32_slice_delayed ? w_PE_Result[63:32] : w_PE_Result[31:0]; 
                        w_comp_data_2 = 32'd0; 
                        w_comp_data_3 = 32'd0; 
                    end
                    4'b0100: begin 
                        w_comp_data_0 = 32'd0; 
                        w_comp_data_1 = 32'd0; 
                        w_comp_data_2 = is_fp32_slice_delayed ? w_PE_Result[95:64] : w_PE_Result[31:0]; 
                        w_comp_data_3 = 32'd0; 
                    end
                    4'b1000: begin 
                        w_comp_data_0 = 32'd0; 
                        w_comp_data_1 = 32'd0; 
                        w_comp_data_2 = 32'd0; 
                        w_comp_data_3 = is_fp32_slice_delayed ? w_PE_Result[127:96] : w_PE_Result[31:0]; 
                    end
                    4'b0011: begin 
                        w_comp_data_0 = w_PE_Result[31:0]; 
                        w_comp_data_1 = w_PE_Result[63:32]; 
                        w_comp_data_2 = 32'd0; 
                        w_comp_data_3 = 32'd0; 
                    end
                    4'b1100: begin 
                        w_comp_data_0 = 32'd0; 
                        w_comp_data_1 = 32'd0; 
                        w_comp_data_2 = is_fp32_slice_delayed ? w_PE_Result[95:64]  : w_PE_Result[31:0]; 
                        w_comp_data_3 = is_fp32_slice_delayed ? w_PE_Result[127:96] : w_PE_Result[63:32]; 
                    end
                    4'b1111: begin 
                        w_comp_data_0 = w_PE_Result[31:0]; 
                        w_comp_data_1 = w_PE_Result[63:32]; 
                        w_comp_data_2 = w_PE_Result[95:64]; 
                        w_comp_data_3 = w_PE_Result[127:96]; 
                    end
                    default: begin 
                        w_comp_data_0 = 32'd0; 
                        w_comp_data_1 = 32'd0; 
                        w_comp_data_2 = 32'd0; 
                        w_comp_data_3 = 32'd0; 
                    end
                endcase
            end
        end else begin
             // Default mapping (Write Enable will be 0 anyway)
             w_comp_data_0 = w_PE_Result[31:0];
             w_comp_data_1 = w_PE_Result[31:0];
             w_comp_data_2 = w_PE_Result[31:0];
             w_comp_data_3 = w_PE_Result[31:0];
        end
    end

    //=====================================================================
    // PE ZA RegFile Instantiation
    //=====================================================================

    // A synchronous flush must block the old final-stage controls on the
    // same edge that clears the control pipeline.  This keeps both compute
    // and loader side effects from reaching the architectural ZA state.
    wire [3:0] safe_computed_data_we = i_flush ? 4'b0000 : w_Slot_Mask_Delayed;
    wire [3:0] safe_ldr_data_we      = i_flush ? 4'b0000 : i_ldr_data_we;
    wire       safe_ZA_Clear         = i_flush ? 1'b0    : i_ZA_Clear;

    PE_ZA_RegFile u_ZA_Mem (
        .clk               ( clk                  ),
        .rst_n             ( rst_n                ),

        .i_compute_or_ldr_mode( i_compute_or_ldr_mode ), // 0:锟斤拷锟斤拷模式 1:Load/Store 模式 (全锟斤拷锟叫伙拷锟脚号ｏ拷锟斤拷锟饺硷拷锟斤拷锟斤拷锟斤拷锟叫局诧拷锟斤拷锟斤拷锟脚猴拷)
        .i_v_h             ( i_v_h                ),// 0:水平锟斤拷锟斤拷 1:锟斤拷直锟斤拷锟斤拷
        .i_tile_type       ( i_tile_type          ),// 000:ZA.B 001:ZA.H 010:ZA.S 011:ZA.D 100:ZA.Q

        .i_ZA_Clear        ( safe_ZA_Clear         ),
        .i_computed_data_we( safe_computed_data_we ),
        .i_ldr_data_we     ( safe_ldr_data_we      ), 
        .i_computed_data_0 ( w_comp_data_0        ),
        .i_computed_data_1 ( w_comp_data_1        ),
        .i_computed_data_2 ( w_comp_data_2        ),
        .i_computed_data_3 ( w_comp_data_3        ),
        .i_ldr_data_0      ( i_ldr_data_0         ),
        .i_ldr_data_1      ( i_ldr_data_1         ),
        .i_ldr_data_2      ( i_ldr_data_2         ),
        .i_ldr_data_3      ( i_ldr_data_3         ),
        .i_ldr_p_0         (i_ldr_p_0             ),             
        .i_ldr_p_1         (i_ldr_p_1             ),      
        .i_ldr_p_2         (i_ldr_p_2             ),                
        .i_ldr_p_3         (i_ldr_p_3             ),      
        .o_za_val_0        ( w_za_val_0           ),
        .o_za_val_1        ( w_za_val_1           ),
        .o_za_val_2        ( w_za_val_2           ),
        .o_za_val_3        ( w_za_val_3           )
    );
    
    assign o_za_val_0 = w_za_val_0;
    assign o_za_val_1 = w_za_val_1;
    assign o_za_val_2 = w_za_val_2;
    assign o_za_val_3 = w_za_val_3;
    assign o_pe_exception = w_PE_Exception;

endmodule

