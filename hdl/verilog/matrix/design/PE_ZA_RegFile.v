module PE_ZA_RegFile (
    input               clk,
    input               rst_n,

    input i_compute_or_ldr_mode, // 0:计算模式 1:Load/Store 模式 (全局切换信号，优先级高于所有局部控制信号)
    input               i_v_h,                // 0:水平访问 1:垂直访问
    input  [2:0]        i_tile_type,        // 000:ZA.B 001:ZA.H 010:ZA.S 011:ZA.D 100:ZA.Q

    input               i_ZA_Clear,         // 最高优先级同步清零
    input  [3:0]        i_computed_data_we, // 计算结果写使能(全局优先级低于所有load)
    input  [3:0]        i_ldr_data_we,      // 加载数据写使能
    input  [31:0]       i_computed_data_0,   
    input  [31:0]       i_computed_data_1,  
    input  [31:0]       i_computed_data_2,  
    input  [31:0]       i_computed_data_3,  
    input  [31:0]       i_ldr_data_0,  
    input  [31:0]       i_ldr_data_1,  
    input  [31:0]       i_ldr_data_2,  
    input  [31:0]       i_ldr_data_3,  
    input  [3:0]        i_ldr_p_0,          // 通道0字节掩码: bit3→字节3 bit2→字节2 bit1→字节1 bit0→字节0
    input  [3:0]        i_ldr_p_1,          // 通道1字节掩码
    input  [3:0]        i_ldr_p_2,          // 通道2字节掩码
    input  [3:0]        i_ldr_p_3,          // 通道3字节掩码

    output reg [31:0]   o_za_val_0,       
    output reg [31:0]   o_za_val_1,       
    output reg [31:0]   o_za_val_2,       
    output reg [31:0]   o_za_val_3        
);           

    // ZA寄存器阵列: za_slots[行][列] = 8位字节
    reg  [7:0] za_slots [0:3][0:3];

    // 全局模式判断: 只要有任意load写使能, 进入全局load模式, 禁用所有compute写
    wire global_ldr_mode = i_compute_or_ldr_mode;
    wire global_compute_mode = ~i_compute_or_ldr_mode;

    // 寄存器写入逻辑
    integer i,j;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            // 异步复位清零所有寄存器
            for (i=0; i<4; i=i+1) begin
                for (j=0; j<4; j=j+1) begin
                    za_slots[i][j] <= 8'h0;
                end
            end
        end
        else if (i_ZA_Clear) begin
            // 最高优先级同步清零
            for (i=0; i<4; i=i+1) begin
                for (j=0; j<4; j=j+1) begin
                    za_slots[i][j] <= 8'h0;
                end
            end
        end
        else if (!global_ldr_mode && global_compute_mode) begin
            // 全局计算模式: 仅执行计算写, 完全忽略所有load写
            if (i_computed_data_we[0]) begin
                {za_slots[0][3], za_slots[0][2], za_slots[0][1], za_slots[0][0]} <= i_computed_data_0;
            end
            if (i_computed_data_we[1]) begin
                {za_slots[1][3], za_slots[1][2], za_slots[1][1], za_slots[1][0]} <= i_computed_data_1;
            end
            if (i_computed_data_we[2]) begin
                {za_slots[2][3], za_slots[2][2], za_slots[2][1], za_slots[2][0]} <= i_computed_data_2;
            end
            if (i_computed_data_we[3]) begin
                {za_slots[3][3], za_slots[3][2], za_slots[3][1], za_slots[3][0]} <= i_computed_data_3;
            end
        end
        else begin
            // 全局load模式: 按精度类型分层处理
            if (i_tile_type == 3'b000) begin
                // ============================== ZA.B (8位字节精度) ==============================
                if (i_v_h == 1'b0) begin
                    // 水平模式: 按行写入
                    if (i_ldr_data_we[0]) begin
                        za_slots[0][3] <= i_ldr_p_0[3] ? i_ldr_data_0[31:24] : za_slots[0][3];
                        za_slots[0][2] <= i_ldr_p_0[2] ? i_ldr_data_0[23:16] : za_slots[0][2];
                        za_slots[0][1] <= i_ldr_p_0[1] ? i_ldr_data_0[15:8]  : za_slots[0][1];
                        za_slots[0][0] <= i_ldr_p_0[0] ? i_ldr_data_0[7:0]   : za_slots[0][0];
                    end
                    if (i_ldr_data_we[1]) begin
                        za_slots[1][3] <= i_ldr_p_1[3] ? i_ldr_data_1[31:24] : za_slots[1][3];
                        za_slots[1][2] <= i_ldr_p_1[2] ? i_ldr_data_1[23:16] : za_slots[1][2];
                        za_slots[1][1] <= i_ldr_p_1[1] ? i_ldr_data_1[15:8]  : za_slots[1][1];
                        za_slots[1][0] <= i_ldr_p_1[0] ? i_ldr_data_1[7:0]   : za_slots[1][0];
                    end
                    if (i_ldr_data_we[2]) begin
                        za_slots[2][3] <= i_ldr_p_2[3] ? i_ldr_data_2[31:24] : za_slots[2][3];
                        za_slots[2][2] <= i_ldr_p_2[2] ? i_ldr_data_2[23:16] : za_slots[2][2];
                        za_slots[2][1] <= i_ldr_p_2[1] ? i_ldr_data_2[15:8]  : za_slots[2][1];
                        za_slots[2][0] <= i_ldr_p_2[0] ? i_ldr_data_2[7:0]   : za_slots[2][0];
                    end
                    if (i_ldr_data_we[3]) begin
                        za_slots[3][3] <= i_ldr_p_3[3] ? i_ldr_data_3[31:24] : za_slots[3][3];
                        za_slots[3][2] <= i_ldr_p_3[2] ? i_ldr_data_3[23:16] : za_slots[3][2];
                        za_slots[3][1] <= i_ldr_p_3[1] ? i_ldr_data_3[15:8]  : za_slots[3][1];
                        za_slots[3][0] <= i_ldr_p_3[0] ? i_ldr_data_3[7:0]   : za_slots[3][0];
                    end
                end
                else begin
                    // 垂直模式: 按列写入
                    if (i_ldr_data_we[0]) begin
                        za_slots[3][0] <= i_ldr_p_0[3] ? i_ldr_data_0[31:24] : za_slots[3][0];
                        za_slots[2][0] <= i_ldr_p_0[2] ? i_ldr_data_0[23:16] : za_slots[2][0];
                        za_slots[1][0] <= i_ldr_p_0[1] ? i_ldr_data_0[15:8]  : za_slots[1][0];
                        za_slots[0][0] <= i_ldr_p_0[0] ? i_ldr_data_0[7:0]   : za_slots[0][0];
                    end
                    if (i_ldr_data_we[1]) begin
                        za_slots[3][1] <= i_ldr_p_1[3] ? i_ldr_data_1[31:24] : za_slots[3][1];
                        za_slots[2][1] <= i_ldr_p_1[2] ? i_ldr_data_1[23:16] : za_slots[2][1];
                        za_slots[1][1] <= i_ldr_p_1[1] ? i_ldr_data_1[15:8]  : za_slots[1][1];
                        za_slots[0][1] <= i_ldr_p_1[0] ? i_ldr_data_1[7:0]   : za_slots[0][1];
                    end
                    if (i_ldr_data_we[2]) begin
                        za_slots[3][2] <= i_ldr_p_2[3] ? i_ldr_data_2[31:24] : za_slots[3][2];
                        za_slots[2][2] <= i_ldr_p_2[2] ? i_ldr_data_2[23:16] : za_slots[2][2];
                        za_slots[1][2] <= i_ldr_p_2[1] ? i_ldr_data_2[15:8]  : za_slots[1][2];
                        za_slots[0][2] <= i_ldr_p_2[0] ? i_ldr_data_2[7:0]   : za_slots[0][2];
                    end
                    if (i_ldr_data_we[3]) begin
                        za_slots[3][3] <= i_ldr_p_3[3] ? i_ldr_data_3[31:24] : za_slots[3][3];
                        za_slots[2][3] <= i_ldr_p_3[2] ? i_ldr_data_3[23:16] : za_slots[2][3];
                        za_slots[1][3] <= i_ldr_p_3[1] ? i_ldr_data_3[15:8]  : za_slots[1][3];
                        za_slots[0][3] <= i_ldr_p_3[0] ? i_ldr_data_3[7:0]   : za_slots[0][3];
                    end
                end
            end
            else if (i_tile_type == 3'b001) begin
                // ============================== ZA.H (16位半精度) ==============================
                if (i_v_h == 1'b0) begin
                    // 水平模式: 按行写入(与ZA.B水平模式相同)
                    if (i_ldr_data_we[0]) begin
                        za_slots[0][3] <= i_ldr_p_0[3] ? i_ldr_data_0[31:24] : za_slots[0][3];
                        za_slots[0][2] <= i_ldr_p_0[2] ? i_ldr_data_0[23:16] : za_slots[0][2];
                        za_slots[0][1] <= i_ldr_p_0[1] ? i_ldr_data_0[15:8]  : za_slots[0][1];
                        za_slots[0][0] <= i_ldr_p_0[0] ? i_ldr_data_0[7:0]   : za_slots[0][0];
                    end
                    if (i_ldr_data_we[1]) begin
                        za_slots[1][3] <= i_ldr_p_1[3] ? i_ldr_data_1[31:24] : za_slots[1][3];
                        za_slots[1][2] <= i_ldr_p_1[2] ? i_ldr_data_1[23:16] : za_slots[1][2];
                        za_slots[1][1] <= i_ldr_p_1[1] ? i_ldr_data_1[15:8]  : za_slots[1][1];
                        za_slots[1][0] <= i_ldr_p_1[0] ? i_ldr_data_1[7:0]   : za_slots[1][0];
                    end
                    if (i_ldr_data_we[2]) begin
                        za_slots[2][3] <= i_ldr_p_2[3] ? i_ldr_data_2[31:24] : za_slots[2][3];
                        za_slots[2][2] <= i_ldr_p_2[2] ? i_ldr_data_2[23:16] : za_slots[2][2];
                        za_slots[2][1] <= i_ldr_p_2[1] ? i_ldr_data_2[15:8]  : za_slots[2][1];
                        za_slots[2][0] <= i_ldr_p_2[0] ? i_ldr_data_2[7:0]   : za_slots[2][0];
                    end
                    if (i_ldr_data_we[3]) begin
                        za_slots[3][3] <= i_ldr_p_3[3] ? i_ldr_data_3[31:24] : za_slots[3][3];
                        za_slots[3][2] <= i_ldr_p_3[2] ? i_ldr_data_3[23:16] : za_slots[3][2];
                        za_slots[3][1] <= i_ldr_p_3[1] ? i_ldr_data_3[15:8]  : za_slots[3][1];
                        za_slots[3][0] <= i_ldr_p_3[0] ? i_ldr_data_3[7:0]   : za_slots[3][0];
                    end
                end
                else begin
                    // 垂直模式: 特殊交错映射(完全保留原设计)
                    if (i_ldr_data_we[0]) begin
                        za_slots[2][1] <= i_ldr_p_0[3] ? i_ldr_data_0[31:24] : za_slots[2][1];
                        za_slots[2][0] <= i_ldr_p_0[2] ? i_ldr_data_0[23:16] : za_slots[2][0];
                        za_slots[0][1] <= i_ldr_p_0[1] ? i_ldr_data_0[15:8]  : za_slots[0][1];
                        za_slots[0][0] <= i_ldr_p_0[0] ? i_ldr_data_0[7:0]   : za_slots[0][0];
                    end
                    if (i_ldr_data_we[1]) begin
                        za_slots[3][1] <= i_ldr_p_1[3] ? i_ldr_data_1[31:24] : za_slots[3][1];
                        za_slots[3][0] <= i_ldr_p_1[2] ? i_ldr_data_1[23:16] : za_slots[3][0];
                        za_slots[1][1] <= i_ldr_p_1[1] ? i_ldr_data_1[15:8]  : za_slots[1][1];
                        za_slots[1][0] <= i_ldr_p_1[0] ? i_ldr_data_1[7:0]   : za_slots[1][0];
                    end
                    if (i_ldr_data_we[2]) begin
                        za_slots[2][3] <= i_ldr_p_2[3] ? i_ldr_data_2[31:24] : za_slots[2][3];
                        za_slots[2][2] <= i_ldr_p_2[2] ? i_ldr_data_2[23:16] : za_slots[2][2];
                        za_slots[0][3] <= i_ldr_p_2[1] ? i_ldr_data_2[15:8]  : za_slots[0][3];
                        za_slots[0][2] <= i_ldr_p_2[0] ? i_ldr_data_2[7:0]   : za_slots[0][2];
                    end
                    if (i_ldr_data_we[3]) begin
                        za_slots[3][3] <= i_ldr_p_3[3] ? i_ldr_data_3[31:24] : za_slots[3][3];
                        za_slots[3][2] <= i_ldr_p_3[2] ? i_ldr_data_3[23:16] : za_slots[3][2];
                        za_slots[1][3] <= i_ldr_p_3[1] ? i_ldr_data_3[15:8]  : za_slots[1][3];
                        za_slots[1][2] <= i_ldr_p_3[0] ? i_ldr_data_3[7:0]   : za_slots[1][2];
                    end
                end
            end
            else begin
                // ============================== ZA.S/ZA.D/ZA.Q (32/64/128位) ==============================
                // 水平/垂直模式映射相同, 均按行写入(无需判断i_v)
                if (i_ldr_data_we[0]) begin
                    za_slots[0][3] <= i_ldr_p_0[3] ? i_ldr_data_0[31:24] : za_slots[0][3];
                    za_slots[0][2] <= i_ldr_p_0[2] ? i_ldr_data_0[23:16] : za_slots[0][2];
                    za_slots[0][1] <= i_ldr_p_0[1] ? i_ldr_data_0[15:8]  : za_slots[0][1];
                    za_slots[0][0] <= i_ldr_p_0[0] ? i_ldr_data_0[7:0]   : za_slots[0][0];
                end
                if (i_ldr_data_we[1]) begin
                    za_slots[1][3] <= i_ldr_p_1[3] ? i_ldr_data_1[31:24] : za_slots[1][3];
                    za_slots[1][2] <= i_ldr_p_1[2] ? i_ldr_data_1[23:16] : za_slots[1][2];
                    za_slots[1][1] <= i_ldr_p_1[1] ? i_ldr_data_1[15:8]  : za_slots[1][1];
                    za_slots[1][0] <= i_ldr_p_1[0] ? i_ldr_data_1[7:0]   : za_slots[1][0];
                end
                if (i_ldr_data_we[2]) begin
                    za_slots[2][3] <= i_ldr_p_2[3] ? i_ldr_data_2[31:24] : za_slots[2][3];
                    za_slots[2][2] <= i_ldr_p_2[2] ? i_ldr_data_2[23:16] : za_slots[2][2];
                    za_slots[2][1] <= i_ldr_p_2[1] ? i_ldr_data_2[15:8]  : za_slots[2][1];
                    za_slots[2][0] <= i_ldr_p_2[0] ? i_ldr_data_2[7:0]   : za_slots[2][0];
                end
                if (i_ldr_data_we[3]) begin
                    za_slots[3][3] <= i_ldr_p_3[3] ? i_ldr_data_3[31:24] : za_slots[3][3];
                    za_slots[3][2] <= i_ldr_p_3[2] ? i_ldr_data_3[23:16] : za_slots[3][2];
                    za_slots[3][1] <= i_ldr_p_3[1] ? i_ldr_data_3[15:8]  : za_slots[3][1];
                    za_slots[3][0] <= i_ldr_p_3[0] ? i_ldr_data_3[7:0]   : za_slots[3][0];
                end
            end
        end
    end

    // 寄存器读出逻辑
    always @(*) begin
        if (global_compute_mode || i_v_h == 1'b0 ) begin
            // 水平读出: 按行输出
            o_za_val_0 = {za_slots[0][3], za_slots[0][2], za_slots[0][1], za_slots[0][0]};
            o_za_val_1 = {za_slots[1][3], za_slots[1][2], za_slots[1][1], za_slots[1][0]};
            o_za_val_2 = {za_slots[2][3], za_slots[2][2], za_slots[2][1], za_slots[2][0]};
            o_za_val_3 = {za_slots[3][3], za_slots[3][2], za_slots[3][1], za_slots[3][0]};
        end
        else begin
            // 垂直读出: 按列输出
            case (i_tile_type)
                3'b000: begin // ZA.B 字节精度列输出
                    o_za_val_0 = {za_slots[3][0], za_slots[2][0], za_slots[1][0], za_slots[0][0]};
                    o_za_val_1 = {za_slots[3][1], za_slots[2][1], za_slots[1][1], za_slots[0][1]};
                    o_za_val_2 = {za_slots[3][2], za_slots[2][2], za_slots[1][2], za_slots[0][2]};
                    o_za_val_3 = {za_slots[3][3], za_slots[2][3], za_slots[1][3], za_slots[0][3]};
                end
                3'b001: begin // ZA.H 半精度列输出
                    o_za_val_0 = {za_slots[2][1], za_slots[2][0], za_slots[0][1], za_slots[0][0]};
                    o_za_val_1 = {za_slots[3][1], za_slots[3][0], za_slots[1][1], za_slots[1][0]};
                    o_za_val_2 = {za_slots[2][3], za_slots[2][2], za_slots[0][3], za_slots[0][2]};
                    o_za_val_3 = {za_slots[3][3], za_slots[3][2], za_slots[1][3], za_slots[1][2]};
                end
                default: begin // ZA.S/ZA.D/ZA.Q 与水平读出相同
                    o_za_val_0 = {za_slots[0][3], za_slots[0][2], za_slots[0][1], za_slots[0][0]};
                    o_za_val_1 = {za_slots[1][3], za_slots[1][2], za_slots[1][1], za_slots[1][0]};
                    o_za_val_2 = {za_slots[2][3], za_slots[2][2], za_slots[2][1], za_slots[2][0]};
                    o_za_val_3 = {za_slots[3][3], za_slots[3][2], za_slots[3][1], za_slots[3][0]};
                end
            endcase
        end
    end

endmodule