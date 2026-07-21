module ZA_Array_Ldr (
    input  wire                 clk,
    input  wire                 rst_n,

    input  wire [2:0]           i_tile_type, // 精度模式: 000:B, 001:H, 010:S, 011:D, 100:Q
    input  wire                 i_v_h,               // 0:水平访问(行), 1:垂直访问(列)

    input  wire                 i_wr_en,               // 写使能
    input  wire                 i_rd_en,               // 读使能

    input  wire [3:0]           i_da,                // 矩阵分块后的tile选择
    input  wire [5:0]           i_base_addr,         // 基地址
    input  wire [5:0]           i_bias_addr,         // 地址偏移
    input  wire [63:0]          i_p,                 // 掩码
    input  wire [1:0]           i_vector_num,        // 向量数量 (00:0个, 01:1个, 10:2个, 11:4个)

    input  wire [2047:0]        i_LDR_VECTOR,        // 输入的四个512bit的向量
    output reg  [2047:0]        o_LDR_VECTOR,         // 读出的四个512bit的向量

    // ---作为路由引擎暴露对外的三维网络接口 ---
    output reg  [ 3:0]          o_sub_za_en         [0:15][0:15],
    output reg  [31:0]          o_sub_za_slice_data [0:15][0:15][0:3],
    output reg  [ 3:0]          o_sub_za_slice_p    [0:15][0:15][0:3],
    input  wire [31:0]          i_sub_za_slice_read_data [0:15][0:15][0:3]
    // ------------------------------------------------
);

    // ==============================================================================
    // 1. 向量有效性与地址计算
    // ==============================================================================
    wire [3:0] vector_valid;
    assign vector_valid[0] = (i_vector_num != 2'b00);
    assign vector_valid[1] = (i_vector_num == 2'b10) || (i_vector_num == 2'b11);
    assign vector_valid[2] = (i_vector_num == 2'b11);
    assign vector_valid[3] = (i_vector_num == 2'b11);

    wire [6:0] raw_addr [0:3];
    assign raw_addr[0] = i_base_addr;
    assign raw_addr[1] = i_base_addr + i_bias_addr;
    assign raw_addr[2] = i_base_addr + i_bias_addr * 2;
    assign raw_addr[3] = i_base_addr + i_bias_addr * 3;

    reg [5:0] vector_addr [0:3];
    always @(*) begin
        int v;
        for(v=0; v<4; v=v+1) begin
            case(i_tile_type)
                3'b000: vector_addr[v] = raw_addr[v][5:0];               // ZA.B (0~63)
                3'b001: vector_addr[v] = {1'b0, raw_addr[v][4:0]};       // ZA.H (0~31)
                3'b010: vector_addr[v] = {2'b0, raw_addr[v][3:0]};       // ZA.S (0~15)
                3'b011: vector_addr[v] = {3'b0, raw_addr[v][2:0]};       // ZA.D (0~7)
                3'b100: vector_addr[v] = {4'b0, raw_addr[v][1:0]};       // ZA.Q (0~3)
                default: vector_addr[v] = raw_addr[v][5:0];
            endcase
        end
    end

    // ==============================================================================
    // 2. 空间匹配逻辑 (za_match) 生成
    // ==============================================================================
    // za_match[i][j][k] 表示第 i 行, 第 j 列的 PE 中, 第 k 个 slice 是否被命中
    reg [3:0] za_match [0:15][0:15];
    reg [3:0] slice_idx;

    always @(*) begin
        // 初始化清零
        int r,c,v;
        for(r=0; r<16; r=r+1) begin
            for(c=0; c<16; c=c+1) begin
                za_match[r][c] = 4'b0000;
            end
        end

        // 遍历所有有效的 Vector，叠加命中区域
        for(v=0; v<4; v=v+1) begin
            if (vector_valid[v]) begin
                case(i_tile_type)
                    3'b000: begin // ZA.B
                        for(r=0; r<16; r=r+1) begin
                            for(c=0; c<16; c=c+1) begin
                                if ( (!i_v_h && r == vector_addr[v] / 4) || (i_v_h && c == vector_addr[v] / 4) ) begin
                                    slice_idx = vector_addr[v] % 4;
                                    za_match[r][c][slice_idx[1:0]] = 1'b1;
                                end
                            end
                        end
                    end
                    3'b001: begin // ZA.H
                        for(r=0; r<16; r=r+1) begin
                            for(c=0; c<16; c=c+1) begin
                                if ( (!i_v_h && r == vector_addr[v] / 2) || (i_v_h && c == vector_addr[v] / 2) ) begin
                                    slice_idx = (vector_addr[v] % 2) * 2 + i_da[0];
                                    za_match[r][c][slice_idx[1:0]] = 1'b1;
                                end
                            end
                        end
                    end
                    3'b010: begin // ZA.S
                        for(r=0; r<16; r=r+1) begin
                            for(c=0; c<16; c=c+1) begin
                                if ( (!i_v_h && r == vector_addr[v]) || (i_v_h && c == vector_addr[v]) ) begin
                                    slice_idx = i_da[1:0];
                                    za_match[r][c][slice_idx[1:0]] = 1'b1;
                                end
                            end
                        end
                    end
                    3'b011: begin // ZA.D (i_da == 2,3,6,7 即 i_da[1]==1; i_da == 4,5,6,7 即 i_da[2]==1)
                        for(r=0; r<16; r=r+1) begin
                            for(c=0; c<16; c=c+1) begin
                                if (i_v_h == 1'b0) begin
                                    if ((r == vector_addr[v] + 8 * i_da[1]) && (i_da[2] ? (c > 7) : (c <= 7))) begin
                                        slice_idx = i_da[0] * 2;
                                        za_match[r][c][slice_idx[1:0]]   = 1'b1;
                                        za_match[r][c][slice_idx[1:0]+1] = 1'b1;
                                    end
                                end else begin
                                    if ((c == vector_addr[v] + 8 * i_da[2]) && (i_da[1] ? (r > 7) : (r <= 7))) begin
                                        slice_idx = i_da[0] * 2;
                                        za_match[r][c][slice_idx[1:0]]   = 1'b1;
                                        za_match[r][c][slice_idx[1:0]+1] = 1'b1;
                                    end
                                end
                            end
                        end
                    end
                    3'b100: begin // ZA.Q (i_da/4 即 i_da[3:2]; i_da%4 即 i_da[1:0])
                        for(r=0; r<16; r=r+1) begin
                            for(c=0; c<16; c=c+1) begin
                                if (i_v_h == 1'b0) begin
                                    if ((r == vector_addr[v] + 4 * i_da[1:0]) && (c / 4 == i_da[3:2])) begin
                                        za_match[r][c] = 4'b1111;
                                    end
                                end else begin
                                    if ((c == vector_addr[v] + 4 * i_da[3:2]) && (r / 4 == i_da[1:0])) begin
                                        za_match[r][c] = 4'b1111;
                                    end
                                end
                            end
                        end
                    end
                endcase
            end
        end
    end

    // ==============================================================================
    // 3. 写入数据分发网络 (将 2048bit 流式分发到 3D 矩阵)
    // ==============================================================================
    // 生成最终给底层 PE 的写使能：结合 i_wr_en 与空间映射
    always @(*) begin
    int en_r, en_c;
        for(en_r=0; en_r<16; en_r=en_r+1) begin
            for(en_c=0; en_c<16; en_c=en_c+1) begin
                o_sub_za_en[en_r][en_c] = i_wr_en ? za_match[en_r][en_c] : 4'b0000;
            end
        end
    end
    
    reg [3:0] decoded_slice_p [0:15]; // 新增：用于存放预先解码好的 16 个切片掩码
    wire use_mask = (i_vector_num != 2'b00);

    always @(*) begin
        int r,c,k,m,idx_w;
        // 初始化赋值
        for(r=0; r<16; r=r+1) begin
            for(c=0; c<16; c=c+1) begin
                for(k=0; k<4; k=k+1) begin
                    o_sub_za_slice_data[r][c][k] = 32'b0;
                    o_sub_za_slice_p[r][c][k]    = 4'b0000;
                end
            end
        end
    // ================= 新增：SVE/SME 谓词元素掩码预解码 =================
        // 将 64bit 的 i_p 解码为 16 个 32-bit slice (每个 slice 4个字节) 的字节使能
        for(m=0; m<16; m=m+1) begin
            if (!use_mask) begin
                decoded_slice_p[m] = 4'b1111;
            end else begin
                case(i_tile_type)
                    // ZA.B: esize=8, 每字节1个位。切片 m 的 4 个字节直接对应 4 个连续位。
                    3'b000: decoded_slice_p[m] = i_p[m*4 +: 4]; 
                    // ZA.H: esize=16, 每半字共用偶数位。切片内有2个元素，分别取 +2 和 +0 位置。
                    3'b001: decoded_slice_p[m] = {i_p[m*4+2], i_p[m*4+2], i_p[m*4], i_p[m*4]}; 
                    // ZA.S: esize=32, 每字共用最低位 (0,4,8..)。切片内1个元素，4字节同1位。
                    3'b010: decoded_slice_p[m] = {4{i_p[m*4]}}; 
                    // ZA.D: esize=64, 每双字(跨2个切片)共用最低位 (0,8,16..)。计算基准位即可。
                    3'b011: decoded_slice_p[m] = {4{i_p[(m/2)*8]}}; 
                    // ZA.Q: esize=128, 每四字(跨4个切片)共用最低位 (0,16,32..)。
                    3'b100: decoded_slice_p[m] = {4{i_p[(m/4)*16]}}; 
                    default: decoded_slice_p[m] = 4'b1111;
                endcase
            end
        end
        // ===================================================================
        idx_w = 0;
        // 严格遵循所要求的嵌套顺序组合，以实现 i_LDR_VECTOR 正确的分片截取
        case(i_tile_type)
            3'b000, 3'b001: begin // ZA.B, ZA.H
                if (i_v_h == 1'b0) begin // 顺序: i -> k -> j
                    for(r=0; r<16; r=r+1)
                        for(k=0; k<4; k=k+1)
                            for(c=0; c<16; c=c+1)
                                if (za_match[r][c][k]) begin
                                    o_sub_za_slice_data[r][c][k] = i_LDR_VECTOR[32*idx_w +: 32];
                                    o_sub_za_slice_p[r][c][k]    = decoded_slice_p[idx_w[3:0]];
                                    idx_w = idx_w + 1;
                                end
                end else begin // 顺序: j -> k -> i
                    for(c=0; c<16; c=c+1)
                        for(k=0; k<4; k=k+1)
                            for(r=0; r<16; r=r+1)
                                if (za_match[r][c][k]) begin
                                    o_sub_za_slice_data[r][c][k] = i_LDR_VECTOR[32*idx_w +: 32];
                                    o_sub_za_slice_p[r][c][k]    = decoded_slice_p[idx_w[3:0]];
                                    idx_w = idx_w + 1;
                                end
                end
            end
            default: begin // ZA.S, ZA.D, ZA.Q
                if (i_v_h == 1'b0) begin // 顺序: i -> j -> k
                    for(r=0; r<16; r=r+1)
                        for(c=0; c<16; c=c+1)
                            for(k=0; k<4; k=k+1)
                                if (za_match[r][c][k]) begin
                                    o_sub_za_slice_data[r][c][k] = i_LDR_VECTOR[32*idx_w +: 32];
                                    o_sub_za_slice_p[r][c][k]    = decoded_slice_p[idx_w[3:0]];
                                    idx_w = idx_w + 1;
                                end
                end else begin // 顺序: j -> i -> k
                    for(c=0; c<16; c=c+1)
                        for(r=0; r<16; r=r+1)
                            for(k=0; k<4; k=k+1)
                                if (za_match[r][c][k]) begin
                                    o_sub_za_slice_data[r][c][k] = i_LDR_VECTOR[32*idx_w +: 32];
                                    o_sub_za_slice_p[r][c][k]    = decoded_slice_p[idx_w[3:0]];
                                    idx_w = idx_w + 1;
                                end
                end
            end
        endcase
    end

    // ==============================================================================
    // 4. 读取数据汇总网络
    // ==============================================================================

    always @(*) begin
        int r,k,c,idx_r;
        o_LDR_VECTOR = 2048'b0;
        idx_r = 0;
        if (i_rd_en) begin
            case(i_tile_type)
                3'b000, 3'b001: begin 
                    if (i_v_h == 1'b0) begin 
                        for(r=0; r<16; r=r+1)
                            for(k=0; k<4; k=k+1)
                                for(c=0; c<16; c=c+1)
                                    if (za_match[r][c][k]) begin
                                        o_LDR_VECTOR[32*idx_r +: 32] = i_sub_za_slice_read_data[r][c][k];
                                        idx_r = idx_r + 1;
                                    end
                    end else begin 
                        for(c=0; c<16; c=c+1)
                            for(k=0; k<4; k=k+1)
                                for(r=0; r<16; r=r+1)
                                    if (za_match[r][c][k]) begin
                                        o_LDR_VECTOR[32*idx_r +: 32] = i_sub_za_slice_read_data[r][c][k];
                                        idx_r = idx_r + 1;
                                    end
                    end
                end
                default: begin 
                    if (i_v_h == 1'b0) begin 
                        for(r=0; r<16; r=r+1)
                            for(c=0; c<16; c=c+1)
                                for(k=0; k<4; k=k+1)
                                    if (za_match[r][c][k]) begin
                                        o_LDR_VECTOR[32*idx_r +: 32] = i_sub_za_slice_read_data[r][c][k];
                                        idx_r = idx_r + 1;
                                    end
                    end else begin 
                        for(c=0; c<16; c=c+1)
                            for(r=0; r<16; r=r+1)
                                for(k=0; k<4; k=k+1)
                                    if (za_match[r][c][k]) begin
                                        o_LDR_VECTOR[32*idx_r +: 32] = i_sub_za_slice_read_data[r][c][k];
                                        idx_r = idx_r + 1;
                                    end
                    end
                end
            endcase
        end
    end

endmodule
