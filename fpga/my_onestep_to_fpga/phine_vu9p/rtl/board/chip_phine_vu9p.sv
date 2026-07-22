// Copyright 2026
//
// PHINE PD-VU9P-LSI SOLO board top for the CoralNPU FPGA bring-up flow.
// The board-facing port names follow the PHINE PD-VU9P-LSI SOLO user manual
// and pin list.  The SoC and generated CoralNPU subsystem are fully
// instantiated; only unused board peripherals are tied off locally.

`timescale 1ns/1ps
`default_nettype none

module chip_phine_vu9p #(
  parameter        MemInitFile          = "",
  parameter int    ClockFrequencyMhz    = 50,
  parameter int    IspClockFrequencyMhz = 10,
  parameter int    SpimClockFrequencyMhz = 100,
  parameter int    BootAddr             = 32'h1000_0000,
  parameter int    EnableAutoboot       = 0,
  parameter int    ItcmSizeKBytes       = 8,
  parameter int    DtcmSizeKBytes       = 32,
  parameter int    HeartbeatCounterWidth = 26
) (
  input  wire        FP_200M_CLK_P,
  input  wire        FP_200M_CLK_N,
  input  wire        FP_PSW,
  input  wire        FP_USB_UART_RX,
  output logic       FP_USB_UART_TX,
  output logic [1:0] FP_LED
);

  logic board_rst_n;
  // PHINE FP_PSW is active-low when pressed and normally held high, so it can
  // directly drive the active-high reset-release signal used by this wrapper.
  assign board_rst_n = FP_PSW;

  logic clk_main;
  logic clk_isp;
  logic clk_spim;
  logic rst_n;
  logic clk_locked;

  top_pkg::uart_sideband_i_t [1:0] uart_sideband_i;
  top_pkg::uart_sideband_o_t [1:0] uart_sideband_o;

  logic soc_spi_clk;
  logic soc_spi_csb;
  logic soc_spi_mosi;
  logic soc_spi_miso;

  logic soc_spim_sclk;
  logic soc_spim_csb;
  logic soc_spim_mosi;
  logic soc_spim_miso;

  logic soc_spim_flash_sclk;
  logic soc_spim_flash_csb;
  logic soc_spim_flash_mosi;
  logic soc_spim_flash_miso;
  logic soc_spim_flash_rst_n;

  logic [7:0] soc_gpio_o;
  logic [7:0] soc_gpio_en;
  logic [7:0] soc_gpio_i;

  logic soc_scl_i;
  logic soc_scl_o;
  logic soc_scl_en;
  logic soc_sda_i;
  logic soc_sda_o;
  logic soc_sda_en;

  logic [7:0] soc_isp_dvp_d;
  logic soc_isp_dvp_pclk;
  logic soc_isp_dvp_hsync;
  logic soc_isp_dvp_vsync;
  logic soc_cam_int;
  logic soc_cam_trig;

  logic soc_io_halted;
  logic soc_io_fault;

  logic [31:0] soc_boot_addr;
  prim_mubi_pkg::mubi4_t soc_scanmode;

  logic soc_dm_req_valid;
  logic [31:0] soc_dm_req_bits_address;
  logic [31:0] soc_dm_req_bits_data;
  logic [1:0] soc_dm_req_bits_op;
  logic soc_dm_req_ready;
  logic soc_dm_rsp_ready;
  logic soc_dm_rsp_valid;
  logic [31:0] soc_dm_rsp_bits_data;
  logic [1:0] soc_dm_rsp_bits_op;

  logic soc_ddr_clk;
  logic soc_ddr_rst;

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

  clkgen_phine_vu9p #(
    .ClockFrequencyMhz(ClockFrequencyMhz),
    .IspClockFrequencyMhz(IspClockFrequencyMhz),
    .SpimClockFrequencyMhz(SpimClockFrequencyMhz)
  ) i_clkgen_phine_vu9p (
    .clk_p_i   (FP_200M_CLK_P),
    .clk_n_i   (FP_200M_CLK_N),
    .rst_ni    (board_rst_n),
    .srst_ni   (board_rst_n),
    .clk_main_o(clk_main),
    .clk_isp_o (clk_isp),
    .clk_spim_o(clk_spim),
    .rst_no    (rst_n),
    .locked_o  (clk_locked)
  );

  assign soc_ddr_clk = clk_main;
  assign soc_ddr_rst = ~rst_n;
  assign soc_boot_addr = BootAddr;
  assign soc_scanmode = prim_mubi_pkg::MuBi4False;

  always_comb begin
    soc_spi_clk  = 1'b0;
    soc_spi_csb  = 1'b1;
    soc_spi_mosi = 1'b0;

    soc_spim_miso       = 1'b1;
    soc_spim_flash_miso = 1'b1;

    soc_gpio_i = 8'h00;

    soc_scl_i = 1'b1;
    soc_sda_i = 1'b1;

    soc_isp_dvp_d     = 8'h00;
    soc_isp_dvp_pclk  = 1'b0;
    soc_isp_dvp_hsync = 1'b0;
    soc_isp_dvp_vsync = 1'b0;
    soc_cam_int       = 1'b0;

    soc_dm_req_valid        = 1'b0;
    soc_dm_req_bits_address = 32'h0000_0000;
    soc_dm_req_bits_data    = 32'h0000_0000;
    soc_dm_req_bits_op      = 2'b00;
    soc_dm_rsp_ready        = 1'b1;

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

  always_comb begin
    uart_sideband_i = '0;
    uart_sideband_i[0].cio_rx = 1'b1;
    uart_sideband_i[1].cio_rx = FP_USB_UART_RX;
  end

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

  logic [HeartbeatCounterWidth-1:0] heartbeat_counter_q;

  always_ff @(posedge clk_main or negedge rst_n) begin
    if (!rst_n) begin
      heartbeat_counter_q <= '0;
    end else begin
      heartbeat_counter_q <= heartbeat_counter_q + 1'b1;
    end
  end

  always_comb begin
    FP_LED[0] = clk_locked & heartbeat_counter_q[HeartbeatCounterWidth-1];
    FP_LED[1] = clk_locked;
    FP_USB_UART_TX = uart_sideband_o[1].cio_tx;
  end

endmodule

`default_nettype wire
