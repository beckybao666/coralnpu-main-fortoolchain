// Copyright 2026
//
// PHINE PD-VU9P-LSI SOLO board clock generator.
// The board provides a 200 MHz differential oscillator on FP_200M_CLK_P/N.

`timescale 1ns/1ps
`default_nettype none

module clkgen_phine_vu9p #(
  parameter int ClockFrequencyMhz     = 50,
  parameter int IspClockFrequencyMhz  = 10,
  parameter int SpimClockFrequencyMhz = 100,
  parameter bit AddClkBuf             = 1'b1
) (
  input  wire  clk_p_i,
  input  wire  clk_n_i,
  input  wire  rst_ni,
  input  wire  srst_ni,
  output logic clk_main_o,
  output logic clk_isp_o,
  output logic clk_spim_o,
  output logic rst_no,
  output logic locked_o
);

  localparam real VcoFrequencyMhz = 1000.0;
  localparam real MainClkDivide   = VcoFrequencyMhz / ClockFrequencyMhz;
  localparam int  SpimClkDivide   = int'(VcoFrequencyMhz / SpimClockFrequencyMhz);
  localparam int  IspClkDivide    = int'(VcoFrequencyMhz / IspClockFrequencyMhz);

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

  IBUFDS #(
    .DIFF_TERM("FALSE"),
    .IBUF_LOW_PWR("FALSE")
  ) i_clk_ibufds (
    .I (clk_p_i),
    .IB(clk_n_i),
    .O (clk_ibufds_o)
  );

  MMCME4_ADV #(
    .BANDWIDTH("OPTIMIZED"),
    .COMPENSATION("AUTO"),
    .STARTUP_WAIT("FALSE"),
    .DIVCLK_DIVIDE(1),
    .CLKFBOUT_MULT_F(5.000),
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
    .CLKIN1_PERIOD(5.000),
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

  generate
    if (AddClkBuf) begin : gen_clk_main_buf
      BUFGCE i_clk_main_bufgce (
        .I (clk_main_unbuf),
        .CE(1'b1),
        .O (clk_main_buf)
      );
    end else begin : gen_no_clk_main_buf
      assign clk_main_buf = clk_main_unbuf;
    end
  endgenerate

  assign clk_main_o = clk_main_buf;
  assign clk_isp_o  = clk_isp_buf;
  assign clk_spim_o = clk_spim_buf;
  assign rst_no     = locked_mmcm & rst_ni & srst_ni;
  assign locked_o   = locked_mmcm;

endmodule

`default_nettype wire
