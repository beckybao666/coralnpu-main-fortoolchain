`timescale 1ns / 1ps

// LSU remap。
// 将矩阵 ZA 访存和 SCore DBus 的 256-bit beat 边界做转换：
// - SME LDR/LD1 load：连续接收 256-bit beat，直到 i_mem_last，拼成 2048-bit 后写 ZA。
// - SME STR/ST1 store：先读 ZA 得到 2048-bit，再按 beat 拆成 256-bit 写 DBus。
// 正常 ZA load/store 只向 ROB 发送 done，不写 ZRF；异常才走 writeback 异常通道。
// 端口/信号说明：
// - i_lsu_*：来自 matrix_lsu_rs 的已发射访存 uop，地址已经由本地 MSRF[Rn]+MSRF[Rm] 形成。
// - o_mem_*：发往 SCore DBus/LSU 的 256-bit 请求通道，store 使用 o_mem_wstrb 谓词掩码。
// - i_mem_*：外部 LSU 返回通道；i_mem_last 是 load 多拍结束的真实边界，不能用内部计数替代。
// - o_za_*：访问共享 PE_ZA_Array 的 loader/router 侧口，load 写 ZA，store 读 ZA。
// - o_wb_*：仅用于异常回填 ROB；正常 LD1/ST1/LDR/STR 完成走 o_done_*。
module matrix_backend_lsu_remap (
    input  wire         clk,              // 全局时钟。
    input  wire         rst_n,            // 低有效异步复位。
    input  wire         i_flush,          // 精确异常 flush，状态机回到空闲。

    input  wire         i_lsu_valid,      // LSU RS 队头访存 uop 有效。
    input  wire [71:0]  i_lsu_uop,        // LD1/ST1/LDR/STR 的 72-bit uop。
    input  wire [3:0]   i_lsu_rob_idx,    // 当前访存 uop 的 ROB idx。
    input  wire [31:0]  i_lsu_addr,       // 已锁存的物理基地址。
    output wire         o_lsu_ready,      // remap 可接收 LSU RS 队头。
    input  wire [2047:0] i_store_data_z,  // 保留输入；实际 store 数据从 ZA 读出。
    input  wire [63:0]  i_p_mask,         // PRF/Pg 谓词掩码，展开为 store byte strobe。

    output reg          o_mem_req,        // 对外 DBus/LSU 请求有效。
    output reg          o_mem_we,         // 0=load 请求，1=store 请求。
    output reg  [31:0]  o_mem_addr,       // 当前 256-bit beat 地址。
    output reg  [255:0] o_mem_wdata,      // 当前 store beat 数据。
    output reg  [31:0]  o_mem_wstrb,      // 当前 store beat byte strobe。
    output reg          o_mem_last,       // 当前 store 请求是否为最后一拍。
    input  wire         i_mem_gnt,        // 外部 LSU 接收请求。
    input  wire         i_mem_valid,      // 外部 LSU 返回 load beat 有效。
    input  wire [255:0] i_mem_rdata,      // 外部 LSU 返回 load beat 数据。
    // 多拍 load 返回结束标志，必须由外部 LSU/DBus 桥真实驱动。
    input  wire         i_mem_last,
    input  wire         i_mem_fault_valid,// 外部 LSU 报告访存异常。
    input  wire [31:0]  i_mem_fault_cause,// 外部 LSU 异常 cause。

    output reg          o_za_valid,       // 请求共享 ZA loader/router 侧口。
    output reg          o_za_write,       // 1=load 写 ZA，0=store 读 ZA。
    output reg  [71:0]  o_za_uop,         // 访问 ZA 时使用的原访存 uop。
    output reg  [2047:0] o_za_wdata,      // load 拼接后的 2048-bit ZA 写数据。
    output reg  [63:0]  o_za_p_mask,      // 传给 ZA loader 的谓词掩码。
    input  wire         i_za_ready,       // PE_ZA_Array 侧口可接受。
    input  wire [2047:0] i_za_rdata,      // store 读出的 2048-bit ZA 数据。

    output reg          o_wb_we,          // 异常回填 ROB 有效。
    output reg  [63:0]  o_wb_we_byte,     // 异常时为 0，正常路径不用。
    output reg  [4:0]   o_wb_waddr,       // 异常回填携带的目的字段。
    output reg  [2047:0] o_wb_wdata,      // 异常路径数据占位。
    output reg  [3:0]   o_wb_rob_idx,     // 异常回填的 ROB idx。
    output reg          o_wb_exception,   // 异常标志。
    output reg  [31:0]  o_wb_cause,       // 异常 cause。
    output reg  [4:0]   o_wb_fflags,      // 访存无浮点 fflags，固定 0。
    input  wire         i_lsu_hold,       // arb 反压，等待 ZA mode guard 或写回冲突结束。
    input  wire         i_wb_ack,         // arb 接收异常回填。

    input  wire         i_done_ready,     // backend 可接收正常 done。
    output reg          o_done_valid,     // 正常 ZA load/store 完成，标记 ROB done。
    output reg  [3:0]   o_done_rob_idx,   // 正常 done 对应 ROB idx。
    output wire         o_busy            // remap 状态机非空闲。
);

    localparam UOP_RD_LSB         = 48;
    localparam UOP_LOAD_FLAG_BIT  = 37;
    localparam UOP_VECTOR_NUM_LSB = 35;
    localparam UOP_FUNCT_LSB      = 64;

    // 状态说明：
    // S_ZA_READ   : store 前读 ZA。
    // S_MEM_REQ   : 发起当前 256-bit beat 的 DBus 请求。
    // S_WAIT_RDATA: load 等待 DBus 返回。
    // S_ZA_WRITE  : load 所有 beat 拼接完成后写 ZA。
    // S_DONE      : 正常 ZA 访存标记 ROB 完成。
    typedef enum logic [2:0] {
        S_IDLE,
        S_ZA_READ,
        S_MEM_REQ,
        S_WAIT_RDATA,
        S_ZA_WRITE,
        S_WRITEBACK,
        S_DONE
    } state_t;

    state_t state, next_state;

    reg [71:0]   uop_reg;          // 当前正在执行的访存 uop。
    reg [3:0]    rob_idx_reg;      // 当前访存 uop 对应 ROB idx。
    reg [31:0]   base_addr_reg;    // 当前访存的起始物理地址。
    reg [2047:0] transfer_buf;     // load 拼接缓冲或 store 从 ZA 读出的完整窗口。
    reg [63:0]   p_mask_reg;       // 当前访存使用的谓词掩码。
    reg [2:0]    beat_idx;         // 当前 256-bit beat 序号，最多 0~7。
    reg [3:0]    beat_limit;       // 当前 uop 理论 beat 上限，store 使用，load 以 i_mem_last 结束。
    reg          is_load_reg;      // 当前 uop 是否为 load。
    reg          fault_pending;    // 已捕获但尚未回填 ROB 的访存异常。
    reg [31:0]   fault_cause_reg;  // 已捕获的访存异常 cause。

    wire       incoming_load  = i_lsu_uop[UOP_LOAD_FLAG_BIT];

    wire       last_beat = (beat_limit == 4'd0) || ({1'b0, beat_idx} == (beat_limit - 4'd1));
    // load 完成条件以 i_mem_last 为准，避免内部 beat 计数和外部 LSU 实际返回脱节。
    wire       read_done_beat = i_mem_last;

    assign o_lsu_ready = (state == S_IDLE) && !i_flush;
    assign o_busy = (state != S_IDLE) && !i_flush;

    // vector_num 全工程统一：
    // 00=无效/不发 beat，01=1V=512-bit=2 beat，
    // 10=2V=1024-bit=4 beat，11=4V=2048-bit=8 beat。
    logic [3:0] incoming_beat_limit;        // 新入队 LSU uop 对应的 256-bit beat 数上限。
    logic [255:0] current_beat_data;        // 当前 beat_idx 从 2048-bit ZA 窗口中选出的 256-bit 数据。
    logic [2:0] current_mem_tile_type;      // 当前 SME LD1/ST1/LDR/STR 的 ZA 元素类型。
    logic [31:0] current_predicate_wstrb;   // 当前 store beat 的 byte write strobe。

    always_comb begin
        case (i_lsu_uop[UOP_VECTOR_NUM_LSB +: 2])
            2'b00:   incoming_beat_limit = 4'd0; // 无效/无向量
            2'b01:   incoming_beat_limit = 4'd2; // 1V = 512-bit = 2 beat
            2'b10:   incoming_beat_limit = 4'd4; // 2V = 1024-bit = 4 beat
            2'b11:   incoming_beat_limit = 4'd8; // 4V = 2048-bit = 8 beat
            default: incoming_beat_limit = 4'd0;
        endcase
    end

    always_comb begin
        case (beat_idx)
            3'd0:    current_beat_data = transfer_buf[255:0];
            3'd1:    current_beat_data = transfer_buf[511:256];
            3'd2:    current_beat_data = transfer_buf[767:512];
            3'd3:    current_beat_data = transfer_buf[1023:768];
            3'd4:    current_beat_data = transfer_buf[1279:1024];
            3'd5:    current_beat_data = transfer_buf[1535:1280];
            3'd6:    current_beat_data = transfer_buf[1791:1536];
            3'd7:    current_beat_data = transfer_buf[2047:1792];
            default: current_beat_data = 256'd0;
        endcase
    end

    always_comb begin
        case (uop_reg[UOP_FUNCT_LSB +: 7])
            7'h01, 7'h06, 7'h07, 7'h0C: current_mem_tile_type = 3'b000; // SME LD1B/LDR/ST1B/STR
            7'h03, 7'h09:               current_mem_tile_type = 3'b001; // SME LD1H/ST1H
            7'h05, 7'h0B:               current_mem_tile_type = 3'b010; // SME LD1W/ST1W
            7'h02, 7'h08:               current_mem_tile_type = 3'b011; // SME LD1D/ST1D
            7'h04, 7'h0A:               current_mem_tile_type = 3'b100; // SME LD1Q/ST1Q
            default:                    current_mem_tile_type = 3'b000;
        endcase
    end

    // 根据谓词寄存器和元素宽度生成当前 256-bit store beat 的 byte write strobe。
    always_comb begin
        current_predicate_wstrb = 32'd0;
        for (int lane = 0; lane < 32; lane++) begin
            logic [5:0] byte_idx;
            logic [5:0] pred_idx;
            byte_idx = {beat_idx[0], 5'd0} + lane[4:0];
            case (current_mem_tile_type)
                3'b000: pred_idx = byte_idx;                    // ZA.B / byte stream
                3'b001: pred_idx = {byte_idx[5:1], 1'b0};       // ZA.H
                3'b010: pred_idx = {byte_idx[5:2], 2'b00};      // ZA.S
                3'b011: pred_idx = {byte_idx[5:3], 3'b000};     // ZA.D
                3'b100: pred_idx = {byte_idx[5:4], 4'b0000};    // ZA.Q
                default: pred_idx = byte_idx;
            endcase
            current_predicate_wstrb[lane] = p_mask_reg[pred_idx];
        end
    end

    always @(*) begin
        next_state = state;

        o_mem_req     = 1'b0;
        o_mem_we      = 1'b0;
        o_mem_addr    = base_addr_reg + {24'd0, beat_idx, 5'd0};
        o_mem_wdata   = current_beat_data;
        o_mem_last    = last_beat;
        if (is_load_reg) begin
            o_mem_wstrb = 32'hFFFF_FFFF;
        end else begin
            o_mem_wstrb = current_predicate_wstrb;
        end

        o_za_valid    = 1'b0;
        o_za_write    = 1'b0;
        o_za_uop      = uop_reg;
        o_za_wdata    = transfer_buf;
        o_za_p_mask   = p_mask_reg;

        o_wb_we       = 1'b0;
        o_wb_we_byte  = fault_pending ? 64'd0 : 64'hFFFF_FFFF_FFFF_FFFF;
        o_wb_waddr    = uop_reg[UOP_RD_LSB +: 5];
        o_wb_wdata    = transfer_buf;
        o_wb_rob_idx  = rob_idx_reg;
        o_wb_exception = fault_pending;
        o_wb_cause     = fault_pending ? fault_cause_reg : 32'd0;
        o_wb_fflags    = 5'd0;

        o_done_valid  = 1'b0;
        o_done_rob_idx = rob_idx_reg;

        if (i_flush) begin
            next_state = S_IDLE;
        end else begin
        case (state)
            S_IDLE: begin
                if (i_lsu_valid) begin
                    if (!incoming_load) begin
                        next_state = S_ZA_READ;
                    end else begin
                        next_state = S_MEM_REQ;
                    end
                end
            end

            S_ZA_READ: begin
                // SME STR/ST1: 先通过共享 PE_ZA_Array 读 ZA。arb 的 lsu_hold 会挡住 mode 翻转保护期。
                o_za_valid = 1'b1;
                o_za_write = 1'b0;
                if (!i_lsu_hold && i_za_ready) begin
                    next_state = S_MEM_REQ;
                end
            end

            S_MEM_REQ: begin
                o_mem_req = 1'b1;
                o_mem_we  = !is_load_reg;
                if (i_mem_fault_valid) begin
                    next_state = S_WRITEBACK;
                end else if (i_mem_gnt) begin
                    if (is_load_reg) begin
                        next_state = S_WAIT_RDATA;
                    end else if (last_beat) begin
                        next_state = S_DONE;
                    end else begin
                        next_state = S_MEM_REQ;
                    end
                end
            end

            S_WAIT_RDATA: begin
                if (i_mem_fault_valid) begin
                    next_state = S_WRITEBACK;
                end else if (i_mem_valid) begin
                    if (read_done_beat) begin
                        next_state = S_ZA_WRITE;
                    end else begin
                        next_state = S_MEM_REQ;
                    end
                end
            end

            S_ZA_WRITE: begin
                // SME LDR/LD1: 所有返回 beat 已经收齐，整块写回 ZA。
                o_za_valid = 1'b1;
                o_za_write = 1'b1;
                if (!i_lsu_hold && i_za_ready) begin
                    next_state = S_DONE;
                end
            end

            S_WRITEBACK: begin
                o_wb_we = 1'b1;
                if (!i_lsu_hold && i_wb_ack) begin
                    next_state = S_IDLE;
                end
            end

            S_DONE: begin
                // 正常 ZA load/store 不产生 ZRF 写回，只通知 ROB 当前 uop 完成。
                o_done_valid = 1'b1;
                if (i_done_ready) begin
                    next_state = S_IDLE;
                end
            end

            default: begin
                next_state = S_IDLE;
            end
        endcase
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state             <= S_IDLE;
            uop_reg           <= 72'd0;
            rob_idx_reg       <= 4'd0;
            base_addr_reg     <= 32'd0;
            transfer_buf      <= 2048'd0;
            p_mask_reg        <= 64'd0;
            beat_idx          <= 3'd0;
            beat_limit        <= 4'd2;
            is_load_reg       <= 1'b0;
            fault_pending     <= 1'b0;
            fault_cause_reg   <= 32'd0;
        end else if (i_flush) begin
            state             <= S_IDLE;
            uop_reg           <= 72'd0;
            rob_idx_reg       <= 4'd0;
            base_addr_reg     <= 32'd0;
            transfer_buf      <= 2048'd0;
            p_mask_reg        <= 64'd0;
            beat_idx          <= 3'd0;
            beat_limit        <= 4'd2;
            is_load_reg       <= 1'b0;
            fault_pending     <= 1'b0;
            fault_cause_reg   <= 32'd0;
        end else begin
            state <= next_state;

            if (state == S_IDLE && i_lsu_valid) begin
                uop_reg           <= i_lsu_uop;
                rob_idx_reg       <= i_lsu_rob_idx;
                base_addr_reg     <= i_lsu_addr;
                transfer_buf      <= 2048'd0;
                p_mask_reg        <= i_p_mask;
                beat_idx          <= 3'd0;
                beat_limit        <= incoming_beat_limit;
                is_load_reg       <= incoming_load;
                fault_pending     <= 1'b0;
                fault_cause_reg   <= 32'd0;
            end

            if (state == S_ZA_READ && !i_lsu_hold && i_za_ready) begin
                transfer_buf <= i_za_rdata;
            end

            if (((state == S_MEM_REQ) || (state == S_WAIT_RDATA)) && i_mem_fault_valid) begin
                fault_pending   <= 1'b1;
                fault_cause_reg <= i_mem_fault_cause;
            end

            if (state == S_MEM_REQ && i_mem_gnt && !i_mem_fault_valid && !is_load_reg && !last_beat) begin
                beat_idx <= beat_idx + 3'd1;
            end

            if (state == S_WAIT_RDATA && i_mem_valid && !i_mem_fault_valid) begin
                case (beat_idx)
                    3'd0: transfer_buf[255:0]      <= i_mem_rdata;
                    3'd1: transfer_buf[511:256]    <= i_mem_rdata;
                    3'd2: transfer_buf[767:512]    <= i_mem_rdata;
                    3'd3: transfer_buf[1023:768]   <= i_mem_rdata;
                    3'd4: transfer_buf[1279:1024]  <= i_mem_rdata;
                    3'd5: transfer_buf[1535:1280]  <= i_mem_rdata;
                    3'd6: transfer_buf[1791:1536]  <= i_mem_rdata;
                    3'd7: transfer_buf[2047:1792]  <= i_mem_rdata;
                    default: transfer_buf[255:0]   <= i_mem_rdata;
                endcase

                if (!read_done_beat) begin
                    beat_idx <= beat_idx + 3'd1;
                end
            end

            if (state == S_DONE && i_done_ready) begin
                beat_idx <= 3'd0;
            end

            if (state == S_WRITEBACK && !i_lsu_hold && i_wb_ack) begin
                fault_pending   <= 1'b0;
                fault_cause_reg <= 32'd0;
                beat_idx        <= 3'd0;
            end
        end
    end

endmodule
