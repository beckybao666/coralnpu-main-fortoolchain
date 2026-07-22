###############################################################################
# AMD VU9P / VCU118 最小上板约束文件
###############################################################################
#
# 这个文件约束 rtl/board/chip_vu9p.sv 当前阶段使用到的最小板级端口：
#
#   clk_p_i       : VCU118 300 MHz 差分系统时钟正端
#   clk_n_i       : VCU118 300 MHz 差分系统时钟负端
#   cpu_reset_i   : VCU118 CPU_RESET 按键，高有效
#   uart_rx_i     : FPGA 从 USB-UART 接收数据
#   uart_tx_o     : FPGA 向 USB-UART 发送数据
#   alive_led_o   : 最小心跳 LED 输出
#
# 当前约束目标：
# - 先让 Vivado 能够完成最小顶层的综合、布局布线和 bitstream 生成。
# - 先验证板卡系统时钟、复位、UART 管脚和一个 LED 管脚的约束写法。
# - 暂不约束 DDR、JTAG DMI、QSPI、I2C、PMOD、FMC、PCIe 等复杂接口。
#
# 依据：
# - AMD UG1224 VCU118 Evaluation Board User Guide。
# - 本目录 usaall/xcvu9pflga2104pkg.csv 与 .txt，用于核对 XCVU9P FLGA2104
#   封装中对应 PACKAGE_PIN 是否存在。
#
# 注意：
# - XDC 里的 PACKAGE_PIN 是 FPGA 封装管脚名，不是板卡连接器引脚名。
# - IOSTANDARD 必须和板卡电压、原理图、电平转换器一致，不能随意修改。
# - 本文件不包含任何仿真约束，只服务于 FPGA 上板实现。

###############################################################################
# 1. XDC 基础语法说明
###############################################################################
#
# XDC 本质上是 Vivado 使用的 Tcl 约束脚本。
#
# 常见写法：
#
#   set_property PACKAGE_PIN G31 [get_ports clk_p_i]
#
# 语法解释：
# - set_property:
#   给 Vivado 对象设置属性。
#
# - PACKAGE_PIN:
#   指定顶层端口绑定到 FPGA 封装的哪个物理管脚。
#
# - G31:
#   FPGA 封装管脚名。它来自板卡用户手册或封装管脚文件，不是随便填写的编号。
#
# - [get_ports clk_p_i]:
#   Tcl 方括号表示先执行 get_ports 命令。
#   get_ports clk_p_i 会在当前顶层模块中找到名为 clk_p_i 的端口。
#
# 更紧凑的写法：
#
#   set_property -dict { PACKAGE_PIN G31 IOSTANDARD LVDS } [get_ports clk_p_i]
#
# 语法解释：
# - -dict { ... }:
#   一次设置多个属性。
# - PACKAGE_PIN G31:
#   指定封装管脚。
# - IOSTANDARD LVDS:
#   指定 I/O 电气标准。
#
# 本文件采用 -dict 写法，因为每个板级端口通常同时需要 PACKAGE_PIN 和
# IOSTANDARD 两类信息。

###############################################################################
# 2. VCU118 300 MHz 差分系统时钟
###############################################################################
#
# 板卡依据：
# - VCU118 系统时钟 SYSCLK1_300_P/N 是 300 MHz LVDS 差分时钟。
# - SYSCLK1_300_P 连接到 XCVU9P U1 管脚 G31。
# - SYSCLK1_300_N 连接到 XCVU9P U1 管脚 F31。
# - 对应 FPGA Bank 47 全局时钟输入管脚。
#
# RTL 对应关系：
# - clk_p_i 连接 SYSCLK1_300_P。
# - clk_n_i 连接 SYSCLK1_300_N。
# - rtl/board/clkgen_vu9p.sv 中 IBUFDS 把这对差分输入转换为内部单端 clk。
#
# XDC 语法说明：
# - create_clock 用于告诉 Vivado 这个输入端口是时钟。
# - -name sys_clk_300 给时钟命名，便于 timing report 阅读。
# - -period 3.333 表示时钟周期约 3.333 ns，对应 300 MHz。
# - 差分时钟通常只在 P 端口上 create_clock，N 端口只做管脚和电平约束。
set_property -dict { PACKAGE_PIN G31 IOSTANDARD LVDS } [get_ports clk_p_i]
set_property -dict { PACKAGE_PIN F31 IOSTANDARD LVDS } [get_ports clk_n_i]
create_clock -name sys_clk_300 -period 3.333 [get_ports clk_p_i]

###############################################################################
# 3. VCU118 CPU_RESET 高有效复位
###############################################################################
#
# 板卡依据：
# - VCU118 CPU_RESET pushbutton 是 active-High。
# - CPU_RESET 连接到 XCVU9P U1 管脚 L19。
# - I/O 标准是 LVCMOS12。
# - 板卡器件是 SW5。
#
# RTL 对应关系：
# - chip_vu9p.sv 顶层端口使用 cpu_reset_i。
# - cpu_reset_i = 1 表示按键按下、外部复位有效。
# - RTL 内部使用 assign rst_n = ~cpu_reset_i，把高有效板级复位转换成低有效内部复位。
#
# 为什么不把这个端口叫 rst_ni：
# - rst_ni 按命名习惯表示低有效输入。
# - VCU118 文档明确 CPU_RESET 是高有效。
# - 直接把高有效按键绑定到 rst_ni 会让复位极性反掉，导致设计不能按预期运行。
set_property -dict { PACKAGE_PIN L19 IOSTANDARD LVCMOS12 } [get_ports cpu_reset_i]

###############################################################################
# 4. VCU118 USB-UART 最小串口
###############################################################################
#
# 板卡依据：
# - VCU118 使用 Silicon Labs CP2105GM dual USB-to-UART bridge。
# - 标准 COM 口连接到 FPGA。
# - 官方表格说明信号名是从 CP2105GM 角度命名的：
#   USB_UART_TX 是 CP2105GM 的 TXD，方向是 CP2105GM -> FPGA。
#   USB_UART_RX 是 CP2105GM 的 RXD，方向是 FPGA -> CP2105GM。
#
# 管脚对应：
# - FPGA 管脚 AW25：功能 RX，板级网名 USB_UART_TX，I/O 标准 LVCMOS18。
# - FPGA 管脚 BB21：功能 TX，板级网名 USB_UART_RX，I/O 标准 LVCMOS18。
#
# RTL 对应关系：
# - uart_rx_i 是 FPGA 的 UART 接收输入，所以绑定到 AW25。
# - uart_tx_o 是 FPGA 的 UART 发送输出，所以绑定到 BB21。
#
# 上板调试意义：
# - 当前 chip_vu9p.sv 还没有真正发送字符，uart_tx_o 只保持空闲高电平。
# - 后续接入最小 UART 发送逻辑或 CoralNPU SoC UART 后，串口打印会从这个管脚输出。
set_property -dict { PACKAGE_PIN AW25 IOSTANDARD LVCMOS18 } [get_ports uart_rx_i]
set_property -dict { PACKAGE_PIN BB21 IOSTANDARD LVCMOS18 } [get_ports uart_tx_o]

###############################################################################
# 5. VCU118 最小心跳 LED
###############################################################################
#
# 板卡依据：
# - VCU118 GPIO_LED[7:0] 是用户 LED。
# - GPIO_LED_0 是 active-High，连接到 XCVU9P U1 管脚 AT32。
# - I/O 标准是 LVCMOS12。
# - 对应板上 LED 器件 DS7。
#
# RTL 对应关系：
# - alive_led_o 连接到 GPIO_LED_0。
# - chip_vu9p.sv 中 alive_led_o 由计数器最高位驱动。
#
# 上板调试意义：
# - 如果 bitstream 下载成功、系统时钟正常、复位释放，LED 会随计数器慢速翻转。
# - 如果 LED 不亮或不翻转，优先检查时钟约束、复位极性、LED 管脚和 bitstream 下载状态。
set_property -dict { PACKAGE_PIN AT32 IOSTANDARD LVCMOS12 } [get_ports alive_led_o]

###############################################################################
# 6. 早期工程检查说明
###############################################################################
#
# 当前 vu9p.xdc 只覆盖最小上板空壳需要的管脚。
# 后续接入 CoralNPU SoC 时，需要继续补充：
#
# - DDR4 MIG 相关管脚和时钟约束。
# - JTAG DMI 调试接口约束，前提是继续使用原 CoralNPU JTAG DMI 访问路径。
# - 外部 SPI/QSPI/Flash 约束，前提是软件镜像或启动流程需要板上非易失存储。
# - I2C、GPIO、PMOD、FMC、摄像头或其他外设约束，前提是对应功能进入上板测试目标。
#
# 约束扩展原则：
# - 每增加一个 RTL 顶层端口，必须同步增加或确认对应 XDC。
# - 每增加一个 XDC 管脚，必须能追溯到板卡手册、原理图或官方约束文件。
# - 不为“以后可能会用”的接口提前绑定管脚，避免无意义的约束风险。
