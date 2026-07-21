// `timescale 1ns/1ps
// `include "/home/zhaoyingjie/SME/SME/rtl/src/Macro_Definition.v"
`include "hdl/verilog/matrix/design/PE/Macro_Definition.v"

module PE_Array_Control (
    input  [ 1:0] i_ZA_da,
    input  [ 3:0] i_PE_Row_ID,
    input         i_Compute_Mode,
    input  [31:0] i_ZA_Base_Address,
    input  [ 2:0] i_Slice_Offset,
    input         i_Num_of_Vector_Group,
    input  [ 1:0] i_Vector_Group_Num,
    input  [ 2:0] i_Compute_Precision,
    input         i_Is_Widening,
    output [ 3:0] o_Slot_Mask,
    output [ 1:0] o_Group_Idx
);

    wire [1:0] da_idx   = i_ZA_da;
    // wire [5:0] pe_row_x4 = {i_PE_Row_ID, 2'b00}; // Unused in optimized logic
    
    reg [5:0] vec_index;
    reg [5:0] vec_base; // Aligned vector index
    
    wire is_slice_mode = (i_Compute_Mode == `Inner_Product);
    wire [31:0] base_plus_offset = i_ZA_Base_Address + {29'b0, i_Slice_Offset};

    // Calculate Vector Index (Base + Offset) % vstride
    // Implements Power-of-2 Modulo logic
    always @(*) begin
        if (is_slice_mode) begin
            case(i_Num_of_Vector_Group)
                `Two_Vector_Group:  vec_index = base_plus_offset[5:0] & 6'd31; // % 32
                `Four_Vector_Group: vec_index = base_plus_offset[5:0] & 6'd15; // % 16
                default:            vec_index = base_plus_offset[5:0];
            endcase
        end else begin
            vec_index = i_ZA_Base_Address[5:0];
        end
    end

    // Alignment Logic (vec = vec - (vec % 2))
    // Forces even alignment for multi-vector groups
    always @(*) begin
        if (is_slice_mode && (i_Vector_Group_Num != `Single_Vector_Group)) begin
            vec_base = {vec_index[5:1], 1'b0}; 
        end else begin
            vec_base = vec_index;
        end
    end
    
    reg row_match;
    reg [3:0] slot_mask;
    
    // Calculate row_match (Slice Mode) - UPDATED for SME Stride Logic
    // Uses low-order bits for modulo comparison instead of high-order bits
    always @(*) begin
        if (is_slice_mode) begin
            case(i_Num_of_Vector_Group) 
                // Stride = 8 (Total 16 / 2 groups). Match if Row % 8 == Addr % 8
                `Two_Vector_Group:    row_match = (i_PE_Row_ID[2:0] == vec_base[2:0]); 
                
                // Stride = 4 (Total 16 / 4 groups). Match if Row % 4 == Addr % 4
                `Four_Vector_Group:   row_match = (i_PE_Row_ID[1:0] == vec_base[1:0]); 
                
                // Default / Single Group: Exact match typically required
                default:              row_match = (i_PE_Row_ID == vec_base[3:0]);
            endcase
        end else begin
            row_match = 1'b0; // Not used in Tile Mode
        end
    end
    
    // Calculate slot_mask (Slice Mode & Tile Mode)
    always @(*) begin
        if (is_slice_mode) begin
            if (row_match) begin
                case(i_Vector_Group_Num) // way_mode
                    `Single_Vector_Group: slot_mask = (4'b0001 << vec_base[1:0]); // 1-way
                    `Double_Vector_Group: slot_mask = (vec_base[1]) ? 4'b1100 : 4'b0011; // 2-way
                    `Quad_Vector_Group:   slot_mask = 4'b1111; // 4-way
                    default:              slot_mask = 4'b0000;
                endcase
            end else begin
                slot_mask = 4'b0000;
            end
        end else begin
            // Tile Mode (Outer Product)
            if ((i_Compute_Precision == `FP16) && (i_Is_Widening == `Operands_Is_Not_Widening)) begin
                // ZA.H Packed Mode
                if (da_idx[0] == 0) slot_mask = 4'b0101; // Slot 0 & 2
                else                slot_mask = 4'b1010; // Slot 1 & 3
            end else begin
                // ZA.S Standard Mode
                slot_mask = (4'b0001 << da_idx);
            end
        end
    end

    assign o_Slot_Mask = slot_mask;

    // Group Index: identifies which vector register pair (r) this row uses
    // nreg=2 -> 2 groups of 8 rows each -> group_idx = Row[3]
    // nreg=4 -> 4 groups of 4 rows each -> group_idx = Row[3:2]
    reg [1:0] group_idx;
    always @(*) begin
        if (is_slice_mode) begin
            case(i_Num_of_Vector_Group)
                `Two_Vector_Group:  group_idx = {1'b0, i_PE_Row_ID[3]};
                `Four_Vector_Group: group_idx = i_PE_Row_ID[3:2];
                default:            group_idx = 2'd0;
            endcase
        end else begin
            group_idx = 2'd0;
        end
    end

    assign o_Group_Idx = group_idx;

endmodule