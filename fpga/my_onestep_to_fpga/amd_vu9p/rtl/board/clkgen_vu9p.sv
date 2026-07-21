// Copyright 2026
//
// AMD VU9P/VCU118 board clock generator for the CoralNPU FPGA bring-up flow.
//
// This file is board RTL, not a simulation model.  It follows the original
// CoralNPU FPGA clock-generator shape, but changes the MMCM setup for the
// VCU118 SYSCLK input.  The original Nexus clock generator assumes a 100 MHz
// differential input clock.  The VCU118 SYSCLK1 clock constrained in vu9p.xdc
// is a 300 MHz differential clock, so the MMCM input period and divider values
// must be different.

`timescale 1ns/1ps
`default_nettype none

// ============================================================
// clkgen_vu9p
// ============================================================
//
// 这个模块只负责“板卡时钟进入 FPGA 后如何变成 SoC 时钟”。
//
// 它不包含 CoralNPU 计算逻辑，也不包含 UART、DDR、JTAG 等功能模块。
// 这些功能后续仍然由 chip_vu9p.sv 例化 coralnpu_soc 来完成。
//
// 输入：
// - clk_p_i / clk_n_i
//   来自 VCU118 板卡 SYSCLK1_300 的 300 MHz 差分时钟。
//
// - rst_ni
//   外部板级低有效复位。VCU118 的 CPU_RESET 是高有效按键，
//   所以后续 chip_vu9p.sv 会先把它取反，再传到这里。
//
// - srst_ni
//   软件或板级逻辑使用的第二路低有效复位。
//   最小系统阶段可以和 rst_ni 接同一个信号，保留这个端口是为了
//   模仿原工程 clkgen_wrapper.sv 的接口形状，方便后续迁移。
//
// 输出：
// - clk_main_o
//   CoralNPU SoC 主时钟。默认 50 MHz，与原工程默认参数一致。
//
// - clk_isp_o
//   ISP 相关逻辑使用的时钟。默认 10 MHz，与原工程默认参数一致。
//
// - clk_spim_o
//   SPI master / flash 路径使用的时钟。默认 100 MHz。
//
// - rst_no
//   给 SoC 使用的低有效复位。只有外部复位释放、同步复位释放、
//   MMCM locked 之后才会变成 1。
//
// - locked_o
//   MMCM 锁定状态。locked_o=1 表示 MMCM 已经稳定产生输出时钟。
module clkgen_vu9p #(
  // ----------------------------------------------------------
  // 参数 ClockFrequencyMhz
  // ----------------------------------------------------------
  //
  // SystemVerilog 语法说明：
  // - parameter int 定义一个可在例化时覆盖的整型参数。
  // - 默认值 50 表示主系统时钟默认生成 50 MHz。
  //
  // 上板含义：
  // CoralNPU 软件中的 clk_table 会把这个频率暴露给软件，
  // uart_init() 会用它计算 UART 波特率 NCO。
  parameter int ClockFrequencyMhz = 50,

  // ISP 时钟频率，默认沿用原工程 10 MHz。
  parameter int IspClockFrequencyMhz = 10,

  // SPI master / flash 时钟频率，默认沿用原工程 100 MHz。
  parameter int SpimClockFrequencyMhz = 100,

  // AddClkBuf=1 时，本模块内部给主时钟加 BUFGCE。
  // 保留该参数是为了贴近原工程 clkgen_xilultrascaleplus.sv 的风格。
  parameter bit AddClkBuf = 1'b1
) (
  // VCU118 SYSCLK1_300 差分时钟输入。
  input  wire clk_p_i,
  input  wire clk_n_i,

  // 两路低有效复位输入。
  input  wire rst_ni,
  input  wire srst_ni,

  // 输出给 SoC 和外设域的时钟。
  output logic clk_main_o,
  output logic clk_isp_o,
  output logic clk_spim_o,

  // 输出给 SoC 使用的低有效复位，以及 MMCM 锁定状态。
  output logic rst_no,
  output logic locked_o
);

  // ----------------------------------------------------------
  // MMCM 频率规划
  // ----------------------------------------------------------
  //
  // VCU118 输入时钟：
  //   SYSCLK1_300 = 300 MHz
  //   周期 = 1 / 300 MHz = 3.333 ns
  //
  // MMCM 内部 VCO 规划：
  //   输入 300 MHz 先经过 DIVCLK_DIVIDE=3，得到 100 MHz PFD 时钟。
  //   再经过 CLKFBOUT_MULT_F=10.000，得到 1000 MHz VCO 时钟。
  //
  // 输出分频：
  //   clk_main_o = 1000 MHz / 20  = 50 MHz
  //   clk_spim_o = 1000 MHz / 10  = 100 MHz
  //   clk_isp_o  = 1000 MHz / 100 = 10 MHz
  //
  // 这里把 VCO 频率写成 localparam，后续如果要调整主频，只要保证
  // VCO 和输出分频仍然落在 VU9P MMCM 的合法范围内即可。
  localparam real VcoFrequencyMhz = 1000.0;
  localparam real MainClkDivide   = VcoFrequencyMhz / ClockFrequencyMhz;
  localparam int  SpimClkDivide   = int'(VcoFrequencyMhz / SpimClockFrequencyMhz);
  localparam int  IspClkDivide    = int'(VcoFrequencyMhz / IspClockFrequencyMhz);

  // ----------------------------------------------------------
  // 内部时钟和状态信号
  // ----------------------------------------------------------
  //
  // 语法说明：
  // - logic 是 SystemVerilog 中常用的单 bit 或多 bit 信号类型。
  // - 这些信号不是 FPGA 管脚，只在模块内部连线。
  logic clk_ibufds_o;
  logic clk_fb_unbuf;
  logic clk_fb_buf;
  logic clk_main_unbuf;
  logic clk_main_buf;
  logic clk_spim_unbuf;
  logic clk_spim_buf;
  logic clk_isp_unbuf;
  logic clk_isp_buf;
  logic locked_mmcm;

  // ----------------------------------------------------------
  // 差分时钟输入缓冲：IBUFDS
  // ----------------------------------------------------------
  //
  // AMD/Xilinx 语法说明：
  // - IBUFDS 是差分输入缓冲原语。
  // - .I 连接差分 P 端，.IB 连接差分 N 端，.O 输出 FPGA 内部单端时钟。
  //
  // 上板含义：
  // XDC 只把 clk_p_i / clk_n_i 绑定到物理管脚；
  // 真正进入 FPGA 时钟网络前，需要先用 IBUFDS 把差分信号转成内部信号。
  IBUFDS #(
    .DIFF_TERM("FALSE"),
    .IBUF_LOW_PWR("FALSE")
  ) i_clk_ibufds (
    .I (clk_p_i),
    .IB(clk_n_i),
    .O (clk_ibufds_o)
  );

  // ----------------------------------------------------------
  // VU9P/UltraScale+ MMCM：MMCME4_ADV
  // ----------------------------------------------------------
  //
  // AMD/Xilinx 语法说明：
  // - MMCME4_ADV 是 UltraScale+ 器件中的高级 MMCM 原语。
  // - #(...) 中是参数覆盖，决定输入周期、VCO 倍频、输出分频等。
  // - named port connection 写法 .PORT(signal) 可以避免端口顺序出错。
  //
  // 为什么不用原工程的 MMCME2_ADV：
  // 原工程 clkgen_xilultrascaleplus.sv 内部写的是 CLKIN1_PERIOD=10.000，
  // 对应 100 MHz 输入；当前 VCU118 SYSCLK 是 300 MHz，周期是 3.333 ns。
  // 因此这里单独做 VU9P 版本，避免错误的时钟约束和 MMCM 配置。
  MMCME4_ADV #(
    .BANDWIDTH("OPTIMIZED"),
    .COMPENSATION("AUTO"),
    .STARTUP_WAIT("FALSE"),
    .DIVCLK_DIVIDE(3),
    .CLKFBOUT_MULT_F(10.000),
    .CLKFBOUT_PHASE(0.000),
    .CLKFBOUT_USE_FINE_PS("FALSE"),
    .CLKOUT0_DIVIDE_F(MainClkDivide),
    .CLKOUT0_PHASE(0.000),
    .CLKOUT0_DUTY_CYCLE(0.500),
    .CLKOUT0_USE_FINE_PS("FALSE"),
    .CLKOUT1_DIVIDE(1),
    .CLKOUT1_PHASE(0.000),
    .CLKOUT1_DUTY_CYCLE(0.500),
    .CLKOUT1_USE_FINE_PS("FALSE"),
    .CLKOUT2_DIVIDE(SpimClkDivide),
    .CLKOUT2_PHASE(0.000),
    .CLKOUT2_DUTY_CYCLE(0.500),
    .CLKOUT2_USE_FINE_PS("FALSE"),
    .CLKOUT3_DIVIDE(1),
    .CLKOUT3_PHASE(0.000),
    .CLKOUT3_DUTY_CYCLE(0.500),
    .CLKOUT3_USE_FINE_PS("FALSE"),
    .CLKOUT4_CASCADE("FALSE"),
    .CLKOUT4_DIVIDE(IspClkDivide),
    .CLKOUT4_PHASE(0.000),
    .CLKOUT4_DUTY_CYCLE(0.500),
    .CLKOUT4_USE_FINE_PS("FALSE"),
    .CLKOUT5_DIVIDE(1),
    .CLKOUT5_PHASE(0.000),
    .CLKOUT5_DUTY_CYCLE(0.500),
    .CLKOUT5_USE_FINE_PS("FALSE"),
    .CLKOUT6_DIVIDE(1),
    .CLKOUT6_PHASE(0.000),
    .CLKOUT6_DUTY_CYCLE(0.500),
    .CLKOUT6_USE_FINE_PS("FALSE"),
    .CLKIN1_PERIOD(3.333),
    .REF_JITTER1(0.010),
    .IS_CLKINSEL_INVERTED(1'b0),
    .IS_PSEN_INVERTED(1'b0),
    .IS_PSINCDEC_INVERTED(1'b0),
    .IS_PWRDWN_INVERTED(1'b0),
    .IS_RST_INVERTED(1'b0)
  ) i_mmcm (
    .CLKFBOUT(clk_fb_unbuf),
    .CLKFBOUTB(),
    .CLKOUT0(clk_main_unbuf),
    .CLKOUT0B(),
    .CLKOUT1(),
    .CLKOUT1B(),
    .CLKOUT2(clk_spim_unbuf),
    .CLKOUT2B(),
    .CLKOUT3(),
    .CLKOUT3B(),
    .CLKOUT4(clk_isp_unbuf),
    .CLKOUT5(),
    .CLKOUT6(),
    .CLKFBSTOPPED(),
    .CLKINSTOPPED(),
    .DO(),
    .DRDY(),
    .LOCKED(locked_mmcm),
    .PSDONE(),
    .CLKFBIN(clk_fb_buf),
    .CLKIN1(clk_ibufds_o),
    .CLKIN2(1'b0),
    .CLKINSEL(1'b1),
    .DADDR(7'h00),
    .DCLK(1'b0),
    .DEN(1'b0),
    .DI(16'h0000),
    .DWE(1'b0),
    .PSCLK(1'b0),
    .PSEN(1'b0),
    .PSINCDEC(1'b0),
    .PWRDWN(1'b0),
    .RST(1'b0)
  );

  // ----------------------------------------------------------
  // 输出时钟缓冲：BUFGCE
  // ----------------------------------------------------------
  //
  // AMD/Xilinx 语法说明：
  // - BUFGCE 是带 clock enable 的全局时钟缓冲。
  // - CE=1 时，输入时钟传到输出；这里不做动态关断，所以 CE 恒为 1。
  //
  // 上板含义：
  // MMCM 的输出还不是最终给全芯片大规模逻辑使用的全局时钟。
  // 通过 BUFGCE 后，Vivado 才能把这些时钟放到全局时钟网络上。
  BUFGCE i_clk_fb_bufgce (
    .I (clk_fb_unbuf),
    .CE(1'b1),
    .O (clk_fb_buf)
  );

  BUFGCE i_clk_spim_bufgce (
    .I (clk_spim_unbuf),
    .CE(1'b1),
    .O (clk_spim_buf)
  );

  BUFGCE i_clk_isp_bufgce (
    .I (clk_isp_unbuf),
    .CE(1'b1),
    .O (clk_isp_buf)
  );

  // 这个 generate 块模仿原工程 AddClkBuf 的写法。
  //
  // 语法说明：
  // - generate/endgenerate 用于在 elaboration 阶段选择硬件结构。
  // - if (AddClkBuf == 1'b1) 不是运行时条件，而是综合前的结构选择。
  generate
    if (AddClkBuf == 1'b1) begin : gen_clk_main_buf
      BUFGCE i_clk_main_bufgce (
        .I (clk_main_unbuf),
        .CE(1'b1),
        .O (clk_main_buf)
      );
    end else begin : gen_no_clk_main_buf
      assign clk_main_buf = clk_main_unbuf;
    end
  endgenerate

  // ----------------------------------------------------------
  // 模块输出
  // ----------------------------------------------------------
  //
  // 语法说明：
  // - assign 是连续赋值语句。
  // - 它适合描述简单连线或组合逻辑。
  //
  // 上板含义：
  // rst_no 只有在外部复位释放、软件复位释放、MMCM locked 后才释放。
  // 后续 chip_vu9p.sv 会把 rst_no 直接接到 coralnpu_soc.rst_ni。
  assign clk_main_o = clk_main_buf;
  assign clk_isp_o  = clk_isp_buf;
  assign clk_spim_o = clk_spim_buf;
  assign rst_no     = locked_mmcm & rst_ni & srst_ni;
  assign locked_o   = locked_mmcm;

endmodule

`default_nettype wire
