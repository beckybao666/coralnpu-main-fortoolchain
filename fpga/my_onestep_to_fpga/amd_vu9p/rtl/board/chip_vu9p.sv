// ============================================================
// AMD VU9P CoralNPU 板级顶层
// ============================================================
//
// 本文件是 amd_vu9p 上板工程的 FPGA 顶层。
//
// 当前阶段的目标是在 VCU118/VU9P 板级顶层中接入完整 CoralNPU SoC，
// 同时只把最小 UART 打印 case 必须使用的物理管脚引到板卡外部。
//
// 与原工程 chip_nexus.sv 的对应关系：
// - chip_nexus.sv 作为 Nexus 板级顶层，内部先例化 clkgen_wrapper，
//   再例化 coralnpu_soc。
// - chip_vu9p.sv 作为 VU9P/VCU118 板级顶层，也采用同样的层次：
//   先例化 clkgen_vu9p，再例化 coralnpu_soc。
//
// 当前已经完成：
// - 接收 VCU118 SYSCLK1_300 的差分时钟 clk_p_i / clk_n_i。
// - 接收 VCU118 CPU_RESET 高有效按键信号 cpu_reset_i。
// - 例化 clkgen_vu9p，把 300 MHz 差分输入转换成 SoC 需要的内部时钟。
// - 用 clk_main 和 rst_n 驱动心跳 LED。
// - UART 物理管脚整理成原工程 top_pkg::uart_sideband_*_t 接口形状。
// - 完整例化 coralnpu_soc，使 ROM、UART、TL-UL、Chisel 子系统、RVV 和矩阵核
//   都处在真实综合层次中。
//
// 当前没有做：
// - 没有例化仿真模型。
// - 没有例化 testbench、DPI、Verilator wrapper 或行为级外设模型。
// - 没有省略 CoralNPU 内部模块；完整 coralnpu_soc 已经作为整体接入。

`timescale 1ns/1ps
`default_nettype none

module chip_vu9p #(
  // ROM 初始化文件。后续 Vivado 工程脚本会通过 generic/property 传入实际 vmem。
  parameter MemInitFile = "",

  // ----------------------------------------------------------
  // CoralNPU 主时钟频率
  // ----------------------------------------------------------
  //
  // SystemVerilog 语法说明：
  // - parameter int 定义整型参数。
  // - 这个参数会传给 clkgen_vu9p，决定 clk_main 的目标频率。
  //
  // 上板含义：
  // 原工程默认主频是 50 MHz；软件中的 clk_table 会把该频率提供给
  // uart_init()，用于计算 115200 波特率需要的 UART NCO。
  parameter int ClockFrequencyMhz = 50,

  // ISP 时钟频率，后续传给完整 coralnpu_soc 的 ISP 时钟域。
  parameter int IspClockFrequencyMhz = 10,

  // SPI master / flash 时钟频率，后续传给完整 coralnpu_soc 的 SPIM 路径。
  parameter int SpimClockFrequencyMhz = 100,

  // CoralNPU CPU 复位后取指地址。
  //
  // 原工程 ROM 启动模式使用 0x1000_0000。当前最小 UART 打印 case 计划
  // 也走 ROM / MemInitFile 路径，因此默认值先固定为 0x1000_0000。
  parameter int BootAddr = 32'h1000_0000,

  // 是否启用原工程 autoboot 模块。最小 UART 打印 case 先保持关闭，
  // 由 ROM 初始化内容决定 CPU 复位后的软件执行路径。
  parameter int EnableAutoboot = 0,

  // Chisel 子系统内部 ITCM/DTCM 容量。这里保持原工程默认配置。
  parameter int ItcmSizeKBytes = 8,
  parameter int DtcmSizeKBytes = 32,

  // 心跳计数器位宽。
  //
  // 50 MHz 时钟下，第 25 bit 大约每 0.67 秒翻转一次，适合肉眼观察。
  parameter int HeartbeatCounterWidth = 26
) (
  // ----------------------------------------------------------
  // VCU118 系统差分时钟输入
  // ----------------------------------------------------------
  //
  // clk_p_i / clk_n_i 在 XDC 中绑定到 VCU118 SYSCLK1_300_P/N。
  // 这里不再直接例化 IBUFDS，而是交给 clkgen_vu9p 内部处理。
  input  wire  clk_p_i,
  input  wire  clk_n_i,

  // ----------------------------------------------------------
  // VCU118 CPU_RESET 高有效复位输入
  // ----------------------------------------------------------
  //
  // VCU118 的 CPU_RESET 按键是 active-High。
  // 本工程内部沿用原 CoralNPU 工程常见的 rst_ni / rst_n 低有效风格，
  // 因此在顶层先把 cpu_reset_i 取反为 board_rst_n。
  input  wire  cpu_reset_i,

  // ----------------------------------------------------------
  // 最小 UART 接口
  // ----------------------------------------------------------
  //
  // 当前 UART 已经整理成原工程的 sideband 结构，并直接接到
  // coralnpu_soc 的 uart_sideband_i / uart_sideband_o 端口。
  input  wire  uart_rx_i,
  output logic uart_tx_o,

  // ----------------------------------------------------------
  // 板级观察 LED
  // ----------------------------------------------------------
  //
  // alive_led_o 用于确认：
  // 1. 板卡 300 MHz 差分时钟已经进入 FPGA。
  // 2. clkgen_vu9p 的 MMCM 已经 locked。
  // 3. clk_main 和 rst_n 已经能驱动普通时序逻辑。
  output logic alive_led_o
);

  // ----------------------------------------------------------
  // 板级复位极性转换
  // ----------------------------------------------------------
  //
  // 语法说明：
  // - assign 是连续赋值。
  // - ~ 是按位取反运算符。
  //
  // 上板含义：
  // cpu_reset_i = 1 表示 VCU118 CPU_RESET 按键按下。
  // board_rst_n = 0 表示板级逻辑处于复位。
  logic board_rst_n;
  assign board_rst_n = ~cpu_reset_i;

  // ----------------------------------------------------------
  // clkgen_vu9p 输出的内部时钟与复位
  // ----------------------------------------------------------
  //
  // clk_main 是 coralnpu_soc 的主时钟。
  // clk_isp 和 clk_spim 分别接入 SoC 的 ISP 与 SPI master/flash 时钟端口。
  // rst_n 是 clkgen_vu9p 输出的低有效复位，只有 MMCM locked 后才释放。
  logic clk_main;
  logic clk_isp;
  logic clk_spim;
  logic rst_n;
  logic clk_locked;

  // ----------------------------------------------------------
  // UART sideband 信号
  // ----------------------------------------------------------
  //
  // 原工程不是在板级顶层直接例化 UART IP，而是在 coralnpu_soc 内部例化
  // uart0 / uart1，然后通过 top_pkg::uart_sideband_i_t 和
  // top_pkg::uart_sideband_o_t 把 UART RX/TX 信号拉到板级顶层。
  //
  // 这里使用同样的类型和信号名，使端口连接和原 chip_nexus.sv 的风格一致。
  //
  // 通道约定：
  // - UART0 暂时保持空闲，不接物理管脚。
  // - UART1 接 VCU118 USB-UART 物理管脚。
  //
  // 选择 UART1 的原因：
  // 原工程软件 fpga/sw/uart.c 默认使用 UART1_BASE = 0x40010000。
  top_pkg::uart_sideband_i_t [1:0] uart_sideband_i;
  top_pkg::uart_sideband_o_t [1:0] uart_sideband_o;

  // ----------------------------------------------------------
  // coralnpu_soc 板级边界信号
  // ----------------------------------------------------------
  //
  // 本段定义完整 SoC 例化所需的板级边界信号。
  //
  // 这样写的目的：
  // 1. coralnpu_soc 例化语句可以按端口分组逐项连接，不在例化时临时发明信号名。
  // 2. 当前最小系统只有时钟、复位、UART、LED 接到物理管脚，其他外设
  //    都先停在板级内部，不引出未约束 FPGA 管脚。
  // 3. 所有未接外部器件的输入先给安全空闲值，避免悬空。

  // SPI slave 边界。当前没有外部 SPI host，所以片选保持无效高电平。
  logic soc_spi_clk;
  logic soc_spi_csb;
  logic soc_spi_mosi;
  logic soc_spi_miso;

  // SPI master 边界。当前没有外部 SPI 从设备，所以 MISO 保持空闲高电平。
  logic soc_spim_sclk;
  logic soc_spim_csb;
  logic soc_spim_mosi;
  logic soc_spim_miso;

  // SPI flash 边界。当前不接真实 flash，后续如需从 flash 启动再补管脚。
  logic soc_spim_flash_sclk;
  logic soc_spim_flash_csb;
  logic soc_spim_flash_mosi;
  logic soc_spim_flash_miso;
  logic soc_spim_flash_rst_n;

  // GPIO 边界。当前不接板级 GPIO 管脚，输入保持 0。
  logic [7:0] soc_gpio_o;
  logic [7:0] soc_gpio_en;
  logic [7:0] soc_gpio_i;

  // I2C 边界。I2C 空闲总线为高电平，这里模拟板级上拉后的空闲输入。
  logic soc_scl_i;
  logic soc_scl_o;
  logic soc_scl_en;
  logic soc_sda_i;
  logic soc_sda_o;
  logic soc_sda_en;

  // ISP / camera 边界。当前最小 UART case 不接摄像头，输入保持无效。
  logic [7:0] soc_isp_dvp_d;
  logic soc_isp_dvp_pclk;
  logic soc_isp_dvp_hsync;
  logic soc_isp_dvp_vsync;
  logic soc_cam_int;
  logic soc_cam_trig;

  // SoC 状态输出。后续可接到 LED、ILA 或调试寄存器观察。
  logic soc_io_halted;
  logic soc_io_fault;

  // CPU 复位后取指地址，接到 coralnpu_soc.boot_addr_i。
  logic [31:0] soc_boot_addr;

  // OpenTitan/CoralNPU 内部使用的 scanmode MuBi 信号。上板正常工作时关闭扫描模式。
  prim_mubi_pkg::mubi4_t soc_scanmode;

  // DMI / debug 边界。当前不接 JTAG DMI，采用无请求、响应可接收的空闲状态。
  logic soc_dm_req_valid;
  logic [31:0] soc_dm_req_bits_address;
  logic [31:0] soc_dm_req_bits_data;
  logic [1:0] soc_dm_req_bits_op;
  logic soc_dm_req_ready;
  logic soc_dm_rsp_ready;
  logic soc_dm_rsp_valid;
  logic [31:0] soc_dm_rsp_bits_data;
  logic [1:0] soc_dm_rsp_bits_op;

  // DDR 时钟/复位边界。真实 DDR4 MIG 后续单独接入；当前先给 SoC 一个
  // 与主时钟同步的占位 DDR 时钟域，DDR AXI 响应保持空闲。
  logic soc_ddr_clk;
  logic soc_ddr_rst;

  // DDR control AXI 边界。
  logic        ddr_ctrl_axi_aw_valid;
  logic        ddr_ctrl_axi_aw_ready;
  logic [31:0] ddr_ctrl_axi_aw_bits_addr;
  logic [2:0]  ddr_ctrl_axi_aw_bits_prot;
  logic [5:0]  ddr_ctrl_axi_aw_bits_id;
  logic [7:0]  ddr_ctrl_axi_aw_bits_len;
  logic [2:0]  ddr_ctrl_axi_aw_bits_size;
  logic [1:0]  ddr_ctrl_axi_aw_bits_burst;
  logic        ddr_ctrl_axi_aw_bits_lock;
  logic [3:0]  ddr_ctrl_axi_aw_bits_cache;
  logic [3:0]  ddr_ctrl_axi_aw_bits_qos;
  logic [3:0]  ddr_ctrl_axi_aw_bits_region;
  logic        ddr_ctrl_axi_w_valid;
  logic        ddr_ctrl_axi_w_ready;
  logic [31:0] ddr_ctrl_axi_w_bits_data;
  logic        ddr_ctrl_axi_w_bits_last;
  logic [3:0]  ddr_ctrl_axi_w_bits_strb;
  logic        ddr_ctrl_axi_b_valid;
  logic        ddr_ctrl_axi_b_ready;
  logic [5:0]  ddr_ctrl_axi_b_bits_id;
  logic [1:0]  ddr_ctrl_axi_b_bits_resp;
  logic        ddr_ctrl_axi_ar_valid;
  logic        ddr_ctrl_axi_ar_ready;
  logic [31:0] ddr_ctrl_axi_ar_bits_addr;
  logic [2:0]  ddr_ctrl_axi_ar_bits_prot;
  logic [5:0]  ddr_ctrl_axi_ar_bits_id;
  logic [7:0]  ddr_ctrl_axi_ar_bits_len;
  logic [2:0]  ddr_ctrl_axi_ar_bits_size;
  logic [1:0]  ddr_ctrl_axi_ar_bits_burst;
  logic        ddr_ctrl_axi_ar_bits_lock;
  logic [3:0]  ddr_ctrl_axi_ar_bits_cache;
  logic [3:0]  ddr_ctrl_axi_ar_bits_qos;
  logic [3:0]  ddr_ctrl_axi_ar_bits_region;
  logic        ddr_ctrl_axi_r_valid;
  logic        ddr_ctrl_axi_r_ready;
  logic [31:0] ddr_ctrl_axi_r_bits_data;
  logic [5:0]  ddr_ctrl_axi_r_bits_id;
  logic [1:0]  ddr_ctrl_axi_r_bits_resp;
  logic        ddr_ctrl_axi_r_bits_last;

  // DDR memory AXI 边界。
  logic         ddr_mem_axi_aw_valid;
  logic         ddr_mem_axi_aw_ready;
  logic [31:0]  ddr_mem_axi_aw_bits_addr;
  logic [2:0]   ddr_mem_axi_aw_bits_prot;
  logic [0:0]   ddr_mem_axi_aw_bits_id;
  logic [7:0]   ddr_mem_axi_aw_bits_len;
  logic [2:0]   ddr_mem_axi_aw_bits_size;
  logic [1:0]   ddr_mem_axi_aw_bits_burst;
  logic         ddr_mem_axi_aw_bits_lock;
  logic [3:0]   ddr_mem_axi_aw_bits_cache;
  logic [3:0]   ddr_mem_axi_aw_bits_qos;
  logic [3:0]   ddr_mem_axi_aw_bits_region;
  logic         ddr_mem_axi_w_valid;
  logic         ddr_mem_axi_w_ready;
  logic [255:0] ddr_mem_axi_w_bits_data;
  logic         ddr_mem_axi_w_bits_last;
  logic [31:0]  ddr_mem_axi_w_bits_strb;
  logic         ddr_mem_axi_b_valid;
  logic         ddr_mem_axi_b_ready;
  logic [0:0]   ddr_mem_axi_b_bits_id;
  logic [1:0]   ddr_mem_axi_b_bits_resp;
  logic         ddr_mem_axi_ar_valid;
  logic         ddr_mem_axi_ar_ready;
  logic [31:0]  ddr_mem_axi_ar_bits_addr;
  logic [2:0]   ddr_mem_axi_ar_bits_prot;
  logic [0:0]   ddr_mem_axi_ar_bits_id;
  logic [7:0]   ddr_mem_axi_ar_bits_len;
  logic [2:0]   ddr_mem_axi_ar_bits_size;
  logic [1:0]   ddr_mem_axi_ar_bits_burst;
  logic         ddr_mem_axi_ar_bits_lock;
  logic [3:0]   ddr_mem_axi_ar_bits_cache;
  logic [3:0]   ddr_mem_axi_ar_bits_qos;
  logic [3:0]   ddr_mem_axi_ar_bits_region;
  logic         ddr_mem_axi_r_valid;
  logic         ddr_mem_axi_r_ready;
  logic [255:0] ddr_mem_axi_r_bits_data;
  logic [0:0]   ddr_mem_axi_r_bits_id;
  logic [1:0]   ddr_mem_axi_r_bits_resp;
  logic         ddr_mem_axi_r_bits_last;

  // ----------------------------------------------------------
  // VU9P 专用时钟生成模块
  // ----------------------------------------------------------
  //
  // 例化语法说明：
  // - 模块名后面的 #(...) 是参数覆盖。
  // - 实例名 i_clkgen_vu9p 是本模块内部给这个硬件实例起的名字。
  // - .port(signal) 是命名端口连接，避免按端口顺序连接导致接错线。
  //
  // 上板含义：
  // 这里复用原工程“顶层先接时钟生成模块”的风格，但内部 MMCM 参数已经
  // 针对 VCU118 300 MHz SYSCLK 重写，不能再使用原 100 MHz 假设的版本。
  clkgen_vu9p #(
    .ClockFrequencyMhz(ClockFrequencyMhz),
    .IspClockFrequencyMhz(IspClockFrequencyMhz),
    .SpimClockFrequencyMhz(SpimClockFrequencyMhz)
  ) i_clkgen_vu9p (
    .clk_p_i   (clk_p_i),
    .clk_n_i   (clk_n_i),
    .rst_ni    (board_rst_n),
    .srst_ni   (board_rst_n),
    .clk_main_o(clk_main),
    .clk_isp_o (clk_isp),
    .clk_spim_o(clk_spim),
    .rst_no    (rst_n),
    .locked_o  (clk_locked)
  );

  // ----------------------------------------------------------
  // 未接外设的 SoC 输入侧安全空闲值
  // ----------------------------------------------------------
  //
  // 这里只给 coralnpu_soc 的输入侧或外部响应侧信号赋值。
  // coralnpu_soc 的输出信号不在这里赋值，避免与 SoC 实例形成多驱动。
  //
  // 这些 tie-off 不是仿真模型，也不模拟任何外部器件行为；它们只是板级
  // 最小系统在未接外设时的电气/协议空闲值。
  assign soc_ddr_clk = clk_main;
  assign soc_ddr_rst = ~rst_n;
  assign soc_boot_addr = BootAddr;
  assign soc_scanmode = prim_mubi_pkg::MuBi4False;

  always_comb begin
    // SPI slave 未接外部 host：时钟和 MOSI 为 0，片选无效为 1。
    soc_spi_clk  = 1'b0;
    soc_spi_csb  = 1'b1;
    soc_spi_mosi = 1'b0;

    // SPI master / flash 未接外部器件：MISO 使用空闲高电平。
    soc_spim_miso       = 1'b1;
    soc_spim_flash_miso = 1'b1;

    // GPIO 未接物理管脚：输入固定为 0。
    soc_gpio_i = 8'h00;

    // I2C 未接物理管脚：SCL/SDA 输入保持空闲高电平。
    soc_scl_i = 1'b1;
    soc_sda_i = 1'b1;

    // ISP/camera 未接传感器：数据、同步和中断输入保持无效。
    soc_isp_dvp_d     = 8'h00;
    soc_isp_dvp_pclk  = 1'b0;
    soc_isp_dvp_hsync = 1'b0;
    soc_isp_dvp_vsync = 1'b0;
    soc_cam_int       = 1'b0;

    // DMI/JTAG 当前未接：没有 debug 请求；响应通道保持可接收。
    soc_dm_req_valid        = 1'b0;
    soc_dm_req_bits_address = 32'h0000_0000;
    soc_dm_req_bits_data    = 32'h0000_0000;
    soc_dm_req_bits_op      = 2'b00;
    soc_dm_rsp_ready        = 1'b1;

    // DDR control AXI 当前未接真实 MIG：ready/valid 均保持 0。
    // 如果最小 UART 程序访问 DDR，将会停在这里；这是预期的安全失败方式。
    ddr_ctrl_axi_aw_ready    = 1'b0;
    ddr_ctrl_axi_w_ready     = 1'b0;
    ddr_ctrl_axi_b_valid     = 1'b0;
    ddr_ctrl_axi_b_bits_id   = 6'h00;
    ddr_ctrl_axi_b_bits_resp = 2'b00;
    ddr_ctrl_axi_ar_ready    = 1'b0;
    ddr_ctrl_axi_r_valid     = 1'b0;
    ddr_ctrl_axi_r_bits_data = 32'h0000_0000;
    ddr_ctrl_axi_r_bits_id   = 6'h00;
    ddr_ctrl_axi_r_bits_resp = 2'b00;
    ddr_ctrl_axi_r_bits_last = 1'b0;

    // DDR memory AXI 当前未接真实 MIG：ready/valid 均保持 0。
    ddr_mem_axi_aw_ready    = 1'b0;
    ddr_mem_axi_w_ready     = 1'b0;
    ddr_mem_axi_b_valid     = 1'b0;
    ddr_mem_axi_b_bits_id   = 1'b0;
    ddr_mem_axi_b_bits_resp = 2'b00;
    ddr_mem_axi_ar_ready    = 1'b0;
    ddr_mem_axi_r_valid     = 1'b0;
    ddr_mem_axi_r_bits_data = 256'h0;
    ddr_mem_axi_r_bits_id   = 1'b0;
    ddr_mem_axi_r_bits_resp = 2'b00;
    ddr_mem_axi_r_bits_last = 1'b0;
  end

  // ----------------------------------------------------------
  // UART RX 进入 SoC 的方向：板级管脚 -> sideband_i
  // ----------------------------------------------------------
  //
  // 语法说明：
  // - always_comb 描述组合逻辑。
  // - '0 表示把整个结构体或向量清零。
  // - uart_sideband_i[1].cio_rx 表示选择 UART1 的 RX 字段。
  //
  // 上板含义：
  // 当前只把 VCU118 的 USB-UART RX 管脚接到 UART1。
  // UART0 没有接物理串口，因此保持 UART 空闲电平 1。
  always_comb begin
    uart_sideband_i = '0;
    uart_sideband_i[0].cio_rx = 1'b1;
    uart_sideband_i[1].cio_rx = uart_rx_i;
  end

  // ----------------------------------------------------------
  // 完整 CoralNPU SoC
  // ----------------------------------------------------------
  //
  // 这一级是上板最小系统的核心：板级顶层不单独例化 UART、矩阵核或 RVV，
  // 而是完整例化 coralnpu_soc。coralnpu_soc 内部再例化 ROM、UART、I2C、
  // ISP wrapper、TL-UL 互连以及 Chisel 生成的 CoralNPUChiselSubsystem。
  //
  // 当前没有接到板卡外部的外设不会被替换成仿真模型；它们只通过上面的
  // 安全空闲值停住。这样综合层次里仍然保留完整 SoC，同时最小 UART case
  // 不依赖 DDR、SPI flash、摄像头或 JTAG DMI。
  coralnpu_soc #(
    .MemInitFile          (MemInitFile),
    .ClockFrequencyMhz   (ClockFrequencyMhz),
    .IspClockFrequencyMhz(IspClockFrequencyMhz),
    .SpimClockFrequencyMhz(SpimClockFrequencyMhz),
    .EnableAutoboot      (EnableAutoboot),
    .ItcmSizeKBytes      (ItcmSizeKBytes),
    .DtcmSizeKBytes      (DtcmSizeKBytes)
  ) i_coralnpu_soc (
    .clk_i       (clk_main),
    .clk_isp_i   (clk_isp),
    .rst_ni      (rst_n),

    .spi_clk_i   (soc_spi_clk),
    .spi_csb_i   (soc_spi_csb),
    .spi_mosi_i  (soc_spi_mosi),
    .spi_miso_o  (soc_spi_miso),

    .spim_sclk_o (soc_spim_sclk),
    .spim_csb_o  (soc_spim_csb),
    .spim_mosi_o (soc_spim_mosi),
    .spim_miso_i (soc_spim_miso),
    .spim_clk_i  (clk_spim),

    .boot_addr_i          (soc_boot_addr),
    .spim_flash_sclk_o    (soc_spim_flash_sclk),
    .spim_flash_csb_o     (soc_spim_flash_csb),
    .spim_flash_mosi_o    (soc_spim_flash_mosi),
    .spim_flash_miso_i    (soc_spim_flash_miso),
    .spim_flash_clk_i     (clk_spim),
    .spim_flash_rst_no    (soc_spim_flash_rst_n),

    .gpio_o     (soc_gpio_o),
    .gpio_en_o  (soc_gpio_en),
    .gpio_i     (soc_gpio_i),

    .ISP_DVP_D0    (soc_isp_dvp_d[0]),
    .ISP_DVP_D1    (soc_isp_dvp_d[1]),
    .ISP_DVP_D2    (soc_isp_dvp_d[2]),
    .ISP_DVP_D3    (soc_isp_dvp_d[3]),
    .ISP_DVP_D4    (soc_isp_dvp_d[4]),
    .ISP_DVP_D5    (soc_isp_dvp_d[5]),
    .ISP_DVP_D6    (soc_isp_dvp_d[6]),
    .ISP_DVP_D7    (soc_isp_dvp_d[7]),
    .ISP_DVP_PCLK  (soc_isp_dvp_pclk),
    .ISP_DVP_HSYNC (soc_isp_dvp_hsync),
    .ISP_DVP_VSYNC (soc_isp_dvp_vsync),
    .CAM_INT       (soc_cam_int),
    .CAM_TRIG      (soc_cam_trig),

    .scanmode_i       (soc_scanmode),
    .uart_sideband_i  (uart_sideband_i),
    .uart_sideband_o  (uart_sideband_o),

    .scl_i    (soc_scl_i),
    .scl_o    (soc_scl_o),
    .scl_en_o (soc_scl_en),
    .sda_i    (soc_sda_i),
    .sda_o    (soc_sda_o),
    .sda_en_o (soc_sda_en),

    .io_halted (soc_io_halted),
    .io_fault  (soc_io_fault),

    .ddr_clk_i (soc_ddr_clk),
    .ddr_rst   (soc_ddr_rst),

    .io_ddr_ctrl_axi_aw_valid      (ddr_ctrl_axi_aw_valid),
    .io_ddr_ctrl_axi_aw_ready      (ddr_ctrl_axi_aw_ready),
    .io_ddr_ctrl_axi_aw_bits_addr  (ddr_ctrl_axi_aw_bits_addr),
    .io_ddr_ctrl_axi_aw_bits_prot  (ddr_ctrl_axi_aw_bits_prot),
    .io_ddr_ctrl_axi_aw_bits_id    (ddr_ctrl_axi_aw_bits_id),
    .io_ddr_ctrl_axi_aw_bits_len   (ddr_ctrl_axi_aw_bits_len),
    .io_ddr_ctrl_axi_aw_bits_size  (ddr_ctrl_axi_aw_bits_size),
    .io_ddr_ctrl_axi_aw_bits_burst (ddr_ctrl_axi_aw_bits_burst),
    .io_ddr_ctrl_axi_aw_bits_lock  (ddr_ctrl_axi_aw_bits_lock),
    .io_ddr_ctrl_axi_aw_bits_cache (ddr_ctrl_axi_aw_bits_cache),
    .io_ddr_ctrl_axi_aw_bits_qos   (ddr_ctrl_axi_aw_bits_qos),
    .io_ddr_ctrl_axi_aw_bits_region(ddr_ctrl_axi_aw_bits_region),
    .io_ddr_ctrl_axi_w_valid       (ddr_ctrl_axi_w_valid),
    .io_ddr_ctrl_axi_w_ready       (ddr_ctrl_axi_w_ready),
    .io_ddr_ctrl_axi_w_bits_data   (ddr_ctrl_axi_w_bits_data),
    .io_ddr_ctrl_axi_w_bits_last   (ddr_ctrl_axi_w_bits_last),
    .io_ddr_ctrl_axi_w_bits_strb   (ddr_ctrl_axi_w_bits_strb),
    .io_ddr_ctrl_axi_b_valid       (ddr_ctrl_axi_b_valid),
    .io_ddr_ctrl_axi_b_ready       (ddr_ctrl_axi_b_ready),
    .io_ddr_ctrl_axi_b_bits_id     (ddr_ctrl_axi_b_bits_id),
    .io_ddr_ctrl_axi_b_bits_resp   (ddr_ctrl_axi_b_bits_resp),
    .io_ddr_ctrl_axi_ar_valid      (ddr_ctrl_axi_ar_valid),
    .io_ddr_ctrl_axi_ar_ready      (ddr_ctrl_axi_ar_ready),
    .io_ddr_ctrl_axi_ar_bits_addr  (ddr_ctrl_axi_ar_bits_addr),
    .io_ddr_ctrl_axi_ar_bits_prot  (ddr_ctrl_axi_ar_bits_prot),
    .io_ddr_ctrl_axi_ar_bits_id    (ddr_ctrl_axi_ar_bits_id),
    .io_ddr_ctrl_axi_ar_bits_len   (ddr_ctrl_axi_ar_bits_len),
    .io_ddr_ctrl_axi_ar_bits_size  (ddr_ctrl_axi_ar_bits_size),
    .io_ddr_ctrl_axi_ar_bits_burst (ddr_ctrl_axi_ar_bits_burst),
    .io_ddr_ctrl_axi_ar_bits_lock  (ddr_ctrl_axi_ar_bits_lock),
    .io_ddr_ctrl_axi_ar_bits_cache (ddr_ctrl_axi_ar_bits_cache),
    .io_ddr_ctrl_axi_ar_bits_qos   (ddr_ctrl_axi_ar_bits_qos),
    .io_ddr_ctrl_axi_ar_bits_region(ddr_ctrl_axi_ar_bits_region),
    .io_ddr_ctrl_axi_r_valid       (ddr_ctrl_axi_r_valid),
    .io_ddr_ctrl_axi_r_ready       (ddr_ctrl_axi_r_ready),
    .io_ddr_ctrl_axi_r_bits_data   (ddr_ctrl_axi_r_bits_data),
    .io_ddr_ctrl_axi_r_bits_id     (ddr_ctrl_axi_r_bits_id),
    .io_ddr_ctrl_axi_r_bits_resp   (ddr_ctrl_axi_r_bits_resp),
    .io_ddr_ctrl_axi_r_bits_last   (ddr_ctrl_axi_r_bits_last),

    .io_ddr_mem_axi_aw_valid      (ddr_mem_axi_aw_valid),
    .io_ddr_mem_axi_aw_ready      (ddr_mem_axi_aw_ready),
    .io_ddr_mem_axi_aw_bits_addr  (ddr_mem_axi_aw_bits_addr),
    .io_ddr_mem_axi_aw_bits_prot  (ddr_mem_axi_aw_bits_prot),
    .io_ddr_mem_axi_aw_bits_id    (ddr_mem_axi_aw_bits_id),
    .io_ddr_mem_axi_aw_bits_len   (ddr_mem_axi_aw_bits_len),
    .io_ddr_mem_axi_aw_bits_size  (ddr_mem_axi_aw_bits_size),
    .io_ddr_mem_axi_aw_bits_burst (ddr_mem_axi_aw_bits_burst),
    .io_ddr_mem_axi_aw_bits_lock  (ddr_mem_axi_aw_bits_lock),
    .io_ddr_mem_axi_aw_bits_cache (ddr_mem_axi_aw_bits_cache),
    .io_ddr_mem_axi_aw_bits_qos   (ddr_mem_axi_aw_bits_qos),
    .io_ddr_mem_axi_aw_bits_region(ddr_mem_axi_aw_bits_region),
    .io_ddr_mem_axi_w_valid       (ddr_mem_axi_w_valid),
    .io_ddr_mem_axi_w_ready       (ddr_mem_axi_w_ready),
    .io_ddr_mem_axi_w_bits_data   (ddr_mem_axi_w_bits_data),
    .io_ddr_mem_axi_w_bits_last   (ddr_mem_axi_w_bits_last),
    .io_ddr_mem_axi_w_bits_strb   (ddr_mem_axi_w_bits_strb),
    .io_ddr_mem_axi_b_valid       (ddr_mem_axi_b_valid),
    .io_ddr_mem_axi_b_ready       (ddr_mem_axi_b_ready),
    .io_ddr_mem_axi_b_bits_id     (ddr_mem_axi_b_bits_id),
    .io_ddr_mem_axi_b_bits_resp   (ddr_mem_axi_b_bits_resp),
    .io_ddr_mem_axi_ar_valid      (ddr_mem_axi_ar_valid),
    .io_ddr_mem_axi_ar_ready      (ddr_mem_axi_ar_ready),
    .io_ddr_mem_axi_ar_bits_addr  (ddr_mem_axi_ar_bits_addr),
    .io_ddr_mem_axi_ar_bits_prot  (ddr_mem_axi_ar_bits_prot),
    .io_ddr_mem_axi_ar_bits_id    (ddr_mem_axi_ar_bits_id),
    .io_ddr_mem_axi_ar_bits_len   (ddr_mem_axi_ar_bits_len),
    .io_ddr_mem_axi_ar_bits_size  (ddr_mem_axi_ar_bits_size),
    .io_ddr_mem_axi_ar_bits_burst (ddr_mem_axi_ar_bits_burst),
    .io_ddr_mem_axi_ar_bits_lock  (ddr_mem_axi_ar_bits_lock),
    .io_ddr_mem_axi_ar_bits_cache (ddr_mem_axi_ar_bits_cache),
    .io_ddr_mem_axi_ar_bits_qos   (ddr_mem_axi_ar_bits_qos),
    .io_ddr_mem_axi_ar_bits_region(ddr_mem_axi_ar_bits_region),
    .io_ddr_mem_axi_r_valid       (ddr_mem_axi_r_valid),
    .io_ddr_mem_axi_r_ready       (ddr_mem_axi_r_ready),
    .io_ddr_mem_axi_r_bits_data   (ddr_mem_axi_r_bits_data),
    .io_ddr_mem_axi_r_bits_id     (ddr_mem_axi_r_bits_id),
    .io_ddr_mem_axi_r_bits_resp   (ddr_mem_axi_r_bits_resp),
    .io_ddr_mem_axi_r_bits_last   (ddr_mem_axi_r_bits_last),

    .io_dm_req_valid        (soc_dm_req_valid),
    .io_dm_req_ready        (soc_dm_req_ready),
    .io_dm_req_bits_address (soc_dm_req_bits_address),
    .io_dm_req_bits_data    (soc_dm_req_bits_data),
    .io_dm_req_bits_op      (soc_dm_req_bits_op),
    .io_dm_rsp_ready        (soc_dm_rsp_ready),
    .io_dm_rsp_valid        (soc_dm_rsp_valid),
    .io_dm_rsp_bits_data    (soc_dm_rsp_bits_data),
    .io_dm_rsp_bits_op      (soc_dm_rsp_bits_op)
  );

  // ----------------------------------------------------------
  // 心跳计数器
  // ----------------------------------------------------------
  //
  // 语法说明：
  // - logic [N-1:0] 定义 N bit 宽的向量。
  // - always_ff 用于描述触发器时序逻辑。
  // - posedge clk_main 表示在 clk_main 上升沿更新寄存器。
  // - negedge rst_n 表示 rst_n 下降沿异步复位。
  // - <= 是非阻塞赋值，时序逻辑中优先使用这种赋值方式。
  //
  // 上板含义：
  // 如果 LED 能稳定闪烁，说明 clkgen_vu9p 的主时钟和复位链路已经工作。
  logic [HeartbeatCounterWidth-1:0] heartbeat_counter_q;

  always_ff @(posedge clk_main or negedge rst_n) begin
    if (!rst_n) begin
      heartbeat_counter_q <= '0;
    end else begin
      heartbeat_counter_q <= heartbeat_counter_q + 1'b1;
    end
  end

  // ----------------------------------------------------------
  // LED 输出
  // ----------------------------------------------------------
  //
  // clk_locked 直接参与 LED 输出不是功能必须项，但它让 LED 的含义更明确：
  // 只有 MMCM locked 后，LED 才可能随计数器翻转。
  always_comb begin
    alive_led_o = clk_locked & heartbeat_counter_q[HeartbeatCounterWidth-1];
  end

  // ----------------------------------------------------------
  // UART TX 输出
  // ----------------------------------------------------------
  //
  // UART 协议中，发送线空闲状态为高电平。这里不再临时驱动 TX，
  // 而是直接把 coralnpu_soc 内部 UART1 的 TX 接到 VCU118 USB-UART 管脚。
  always_comb begin
    uart_tx_o = uart_sideband_o[1].cio_tx;
  end

endmodule

`default_nettype wire
