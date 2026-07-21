# PHINE PD-VU9P-LSI SOLO 最小上板约束依据

本文记录当前 `phine_vu9p` 工程中板级顶层和约束文件采用的 PHINE 官方资料依据。当前约束只覆盖最小 UART smoke 上板路径：板载 200 MHz 时钟、用户复位按键、USB-UART 和两个用户 LED。

## 参考资料

参考资料位于本地资料包：

`D:\coralnputmp\vvproducts\PD-VU9P-LSI-Solo\PHINE.2024.02.P3.vu9p\PD-VU9P-LSI-Solo`

本次采用以下文件：

- `Doc\PD-VU9P-SOLO-UG_PHINE.2024.02.P3_2503.pdf`
- `Doc\PD-VU9P-SOLO-快速入门指南_PHINE.2024.02.P3_2503.pdf`
- `Pinlist\PD-VU9P-LSI_PINLIST_20221013.xlsx`
- `Pinlist\CLK\gclk.xdc`
- `Pinlist\IO\IO.xdc`
- `Pinlist\FPGA_VU9P_loc.xdc`
- `IP\Backdoor\FPGA_VU9P.xdc`
- `IP\Backdoor\FPGA_VU9P.v`

用户手册和快速入门指南确认板卡为 PHINE PD-VU9P-LSI SOLO，FPGA 为 AMD/Xilinx Virtex UltraScale+ `XCVU9P-2FLGA2104`。因此工程中的 Vivado part 继续使用 `xcvu9p-flga2104-2L-e`。

## 板级信号映射

| 工程顶层端口 | PHINE 资料中的信号 | 管脚 | 电平标准 | 工程用途 |
| --- | --- | --- | --- | --- |
| `FP_200M_CLK_P` | `FP_200M_CLK_P` | `BC10` | `LVDS` | 200 MHz 差分输入时钟 P 端 |
| `FP_200M_CLK_N` | `FP_200M_CLK_N` | `BD10` | `LVDS` | 200 MHz 差分输入时钟 N 端 |
| `FP_PSW` | `FP_PSW` | `AR20` | `LVCMOS18` | 用户按键复位，按下为低，默认高 |
| `FP_USB_UART_RX` | `FP_USB_UART_RX` | `BD18` | `LVCMOS18` | USB-UART 到 FPGA 的 RX 输入 |
| `FP_USB_UART_TX` | `FP_USB_UART_TX` | `BD20` | `LVCMOS18` | FPGA 到 USB-UART 的 TX 输出 |
| `FP_LED[0]` | `FP_LED[0]` / LED1 | `BE19` | `LVCMOS18` | heartbeat 指示灯，高电平点亮 |
| `FP_LED[1]` | `FP_LED[1]` / LED2 | `BD17` | `LVCMOS18` | MMCM lock 指示灯，高电平点亮 |

`FP_LED[2]` 和 `FP_LED[3]` 在厂商 IO 约束中也作为 LED 出现，但在 pin list 中对应管脚同时涉及 LocalBus reset 信号。当前最小 UART smoke 不使用这两个 LED，避免后续启用 LocalBus/Backdoor 时发生管脚语义冲突。

## 代码落地

`rtl/board/chip_phine_vu9p.sv` 使用 PHINE 官方板级信号名作为顶层端口。`FP_PSW` 在板上按下为低、松开为高，工程内部的 `board_rst_n` 是高有效的复位释放信号，因此直接使用：

```systemverilog
assign board_rst_n = FP_PSW;
```

UART 连接到 SoC 内部 UART1：

```systemverilog
uart_sideband_i[1].cio_rx = FP_USB_UART_RX;
FP_USB_UART_TX = uart_sideband_o[1].cio_tx;
```

`rtl/board/clkgen_phine_vu9p.sv` 按 200 MHz 输入配置 MMCM，当前保持 1000 MHz VCO：

```systemverilog
.DIVCLK_DIVIDE(1),
.CLKFBOUT_MULT_F(5.000),
.CLKIN1_PERIOD(5.000),
```

`constraints/phine_vu9p.xdc` 只写入当前顶层真实使用的最小约束。不要直接把厂商完整 `FPGA_VU9P_loc.xdc` 收入工程，因为完整文件覆盖 GT、FMC、LocalBus 等大量当前顶层没有暴露的接口。
