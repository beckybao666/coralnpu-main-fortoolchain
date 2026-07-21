# AMD VU9P CoralNPU 最小上板运行手册

本文面向第一次把 `amd_vu9p` 目录复制到 Linux 服务器并完成上板的工程师。它不把流程写成命令堆，而是按真实执行顺序说明每一步为什么要做、会消费哪些文件、会生成哪些产物、成功后应该看到什么现象，以及失败时优先检查哪里。

当前阶段的目标是完成最小 UART 打印测试。硬件侧仍然完整例化 CoralNPU SoC 和由 Chisel 生成的 CoralNPU 子系统，矩阵核也随子系统进入综合；软件侧暂时只运行 ROM 中的最小裸机程序，通过 UART1 打印启动信息和心跳信息。这样做的目的，是先证明板级时钟、复位、ROM 初始化、UART、Vivado 综合实现和 JTAG 下载链路可以闭合，再进入矩阵核功能测试和更大规模软件 case。

## 1. 工程执行链路

本目录的上板流程从 `amd_vu9p` 根目录开始。所有脚本都从自身路径推导工程目录，不依赖 Windows 或 Linux 绝对路径。目录复制到 Linux 服务器后，应始终在 `amd_vu9p` 根目录下执行命令。

```mermaid
graph TD
    A["amd_vu9p 目录"] --> B["scripts/linux_generate_chisel_subsystem.sh"]
    B --> C["rtl/generated/CoralNPUChiselSubsystem.sv"]
    B --> D["rtl/vendor/opentitan, ispyocto, common_cells, cvfpu, fpu_div_sqrt_mvp"]
    A --> E["scripts/build_uart_smoke.sh"]
    E --> F["software/uart_smoke/build/uart_smoke.vmem"]
    C --> G["scripts/create_vivado_project.tcl"]
    D --> G
    F --> G
    G --> H["scripts/add_vivado_sources.tcl"]
    H --> I["pro/amd_vu9p_coralnpu.xpr"]
    I --> J["scripts/run_vivado_impl.tcl"]
    J --> K["bitstream/chip_vu9p.bit"]
    K --> L["scripts/program_vu9p.tcl"]
    L --> M["VU9P FPGA 板卡"]
    M --> N["串口输出 alive 信息"]
```

图 1-1 展示了当前工程的文件执行关系。Chisel/Bazel 生成的是硬件子系统和 vendor RTL，RISC-V 裸机工具链生成的是 ROM 初始化文件，Vivado 负责把这些文件收进工程并完成 bitstream，Hardware Manager 最后把 bitstream 下载到板卡。

## 2. 工具链路线与版本

工具链分成三条路线：硬件生成路线、FPGA 实现路线和裸机软件路线。三条路线的产物在 Vivado 收源阶段汇合。

| 工具或组件 | 当前工程使用方式 | 已固定或建议版本 | 主要功能 | 产物或影响 |
|---|---|---:|---|---|
| AMD Vivado | 通过 `create_vivado_project.tcl`、`run_vivado_impl.tcl`、`program_vu9p.tcl` 调用 | 2023.2 | 创建工程、收源、综合、实现、生成 bitstream、下载 FPGA | `pro/`、`reports/`、`checkpoints/`、`bitstream/` |
| FPGA part | `create_vivado_project.tcl` 默认设置 | `xcvu9p-flga2104-2L-e` | 决定 Vivado 目标器件、封装和速度等级 | 影响综合实现、管脚合法性和时序分析 |
| Bazel | 在 `chisel_gen/` 子工作区执行 | 服务器安装版本需记录 | 下载外部仓库、执行 Chisel 生成、管理 vendor 版本 | `rtl/generated/`、`rtl/vendor/` |
| rules_java | Bazel 外部仓库 | 7.12.5 | Java 规则依赖 | Chisel/Bazel 构建依赖 |
| rules_cc | Bazel 外部仓库 | 0.2.9 | C/C++ 规则依赖 | Chisel/Bazel 构建依赖 |
| rules_scala | Bazel 外部仓库 | 6.6.0 | Scala 规则依赖 | Chisel 编译依赖 |
| Scala | `chisel_gen/WORKSPACE` 中设置 | 2.13.12 | 编译 Chisel/Scala 源码 | 生成 `CoralNPUChiselSubsystem.sv` |
| Chisel | Maven 依赖 | 7.0.0-RC1 | 描述 CoralNPU 子系统、矩阵核和 RVV 相关硬件 | 生成 SystemVerilog |
| firtool | Bazel 外部仓库 | 1.114.0 | FIRRTL/MLIR 到 SystemVerilog 转换 | 生成 SystemVerilog |
| RISC-V GNU bare-metal 工具链 | `build_uart_smoke.sh` 调用 | `riscv32-unknown-elf-*`，实际版本需记录 | 编译 ROM 启动文件和最小 UART C 程序 | `uart_smoke.elf`、`.bin`、`.vmem` |
| Python 3 | `make_vmem.py` 调用 | 服务器实际版本需记录 | 把 raw binary 转成 Vivado `$readmemh` 可读格式 | `uart_smoke.vmem` |
| hw_server / Hardware Manager | `program_vu9p.tcl` 调用 | 与 Vivado 版本匹配 | 连接 JTAG target，下载 bitstream | FPGA 配置完成 |
| 串口终端 | Linux `picocom`/`screen` 或 Windows 串口工具 | 115200 8N1 | 观察 ROM 软件打印 | `coralnpu_vu9p_uart_smoke_start` 与 `alive` |

第一次在服务器上运行前，应记录工具版本。这个记录不是形式动作；后续如果 Chisel 生成结果、Vivado 报告或裸机镜像行为发生变化，版本记录是定位差异的第一手证据。

```bash
vivado -version
bazel --version
python3 --version
riscv32-unknown-elf-gcc --version
riscv32-unknown-elf-objcopy --version
riscv32-unknown-elf-objdump --version
```

如果服务器上 RISC-V 工具链不是 `riscv32-unknown-elf-` 前缀，可以用环境变量指定。例如工具链前缀是 `/opt/riscv/bin/riscv32-unknown-elf-`，则运行软件构建前设置：

```bash
export RISCV_PREFIX=/opt/riscv/bin/riscv32-unknown-elf-
```

## 3. FPGA 板卡与当前约束范围

当前工程面向 AMD VCU118/VU9P 类板卡，FPGA 器件默认设置为 `xcvu9p-flga2104-2L-e`。这个型号表示 Virtex UltraScale+ VU9P、FLGA2104 封装、`-2L` 速度/低功耗等级、`e` 温度/器件后缀。脚本同时保留了通过 `FPGA_PART` 覆盖器件型号的能力。如果实际板卡系统控制器或电源配置确认使用 0.72 V VCCINT，对应型号可能需要改为 `xcvu9p-flga2104-2LV-e`。

当前 `constraints/vu9p.xdc` 只约束最小上板测试必须用到的板级接口，不提前绑定 DDR、QSPI、FMC、PCIe 或摄像头等复杂接口。

| 板级资源 | RTL 顶层端口 | 管脚/电气信息 | 当前用途 |
|---|---|---|---|
| 300 MHz 差分系统时钟 | `clk_p_i`、`clk_n_i` | `G31/F31`，`LVDS`，周期 `3.333 ns` | 驱动板级时钟模块，生成 SoC 工作时钟 |
| CPU_RESET 按键 | `cpu_reset_i` | `L19`，`LVCMOS12`，高有效 | 外部复位输入，RTL 内部转换成低有效复位 |
| USB-UART RX/TX | `uart_rx_i`、`uart_tx_o` | `AW25/BB21`，`LVCMOS18` | UART1 串口打印和后续输入通道 |
| 用户 LED0 | `alive_led_o` | `AT32`，`LVCMOS12` | bitstream 下载后观察时钟/复位是否工作 |
| JTAG | Vivado Hardware Manager 管理 | 板卡 JTAG 链路 | 下载 bitstream，不通过 XDC 约束 |

这张表是第一阶段的板卡边界。只要最小 UART 打印还没有稳定，不建议扩展 DDR 或其他外设约束。原因是复杂外设会引入额外 IP、时钟、复位、管脚和时序问题，会掩盖最小上板链路本身的问题。

## 4. 复制工程到 Linux 服务器

将整个 `amd_vu9p` 目录复制到 Linux 服务器。复制的目标目录可以任意选择，但目录内部结构必须保持不变。所有脚本使用相对路径，因此不需要在脚本中修改本机路径。

进入工程根目录：

```bash
cd amd_vu9p
```

确认关键入口文件存在：

```bash
test -f scripts/linux_generate_chisel_subsystem.sh
test -f scripts/build_uart_smoke.sh
test -f scripts/create_vivado_project.tcl
test -f scripts/add_vivado_sources.tcl
test -f scripts/run_vivado_impl.tcl
test -f scripts/program_vu9p.tcl
test -f constraints/vu9p.xdc
test -f rtl/board/chip_vu9p.sv
```

这些检查的目的，是确认复制过程没有漏掉脚本、约束和顶层文件。如果这里失败，不要继续运行 Vivado；先修复目录复制。

## 5. 生成 Chisel 子系统和 vendor RTL

第一条构建路线是硬件生成路线。它在 `chisel_gen/` 子工作区内运行 Bazel。脚本会让 Bazel 下载并校验外部依赖，然后把 Vivado 真正需要消费的 vendor RTL 固定同步到 `rtl/vendor/`，再生成 `CoralNPUChiselSubsystem.sv`。

执行命令：

```bash
bash scripts/linux_generate_chisel_subsystem.sh
```

这一步的目的不是启动 Vivado，而是把 Vivado 无法直接从 Scala 读取的硬件生成成 SystemVerilog。当前 CoralNPU 子系统、RVV 路径和矩阵核源码都在 `chisel_gen/hdl/chisel/src/` 中，最终由 Bazel/Chisel/firtool 生成到一个 SystemVerilog 子系统文件。当前默认子系统配置中，`enableRvv`、`enableFloat` 和 `enableMatrix` 都被打开，因此矩阵核不是旁路文件，而是随 `CoreTlul` 进入生成后的综合层次。

成功后应出现以下文件或目录：

```bash
test -f rtl/generated/CoralNPUChiselSubsystem.sv
test -f chisel_gen/utils/get_workspace_status.sh
test -d rtl/vendor/opentitan
test -d rtl/vendor/ispyocto
test -d rtl/vendor/common_cells
test -d rtl/vendor/cvfpu
test -d rtl/vendor/fpu_div_sqrt_mvp
```

这些 vendor 目录必须位于 `rtl/vendor/` 下。Vivado 收源脚本不会从 `chisel_gen/bazel-*` 或 Bazel output base 直接收源，因为那些路径是机器相关的临时展开目录，不适合作为可移植上板工程接口。

如果这一步失败，优先看三类问题：

| 现象 | 可能原因 | 处理方式 |
|---|---|---|
| 找不到 `bazel` | 服务器未安装 Bazel 或 PATH 未配置 | 安装 Bazel，并重新执行 `bazel --version` |
| 外部仓库下载失败 | 服务器网络或代理配置问题 | 先解决网络访问，再重新运行脚本 |
| 找不到 vendor 内容 | Bazel 同步不完整或外部仓库结构变化 | 查看脚本打印的 Bazel 源目录和目标目录，确认外部仓库是否展开完整 |

## 6. 生成最小 UART ROM 软件

第二条构建路线是裸机软件路线。当前软件不是操作系统程序，也不是仿真测试程序，而是一个放入片上 ROM 的最小 RISC-V 程序。它从 `0x10000000` 启动，初始化栈、`.data` 和 `.bss` 后，通过 UART1 打印启动信息。

执行命令：

```bash
bash scripts/build_uart_smoke.sh
```

脚本会读取 `software/uart_smoke/` 下的四类输入：

| 输入文件 | 作用 |
|---|---|
| `crt0.S` | 设置 `sp`，搬运 `.data`，清零 `.bss`，跳转 `main` |
| `linker.ld` | 规定 ROM 起始地址 `0x10000000`、DTCM 起始地址 `0x00010000` |
| `main.c` | 初始化 UART1，打印启动信息、DTCM 检查值和周期性 `alive` |
| `make_vmem.py` | 把 raw binary 转成 8192 行 32-bit ROM 初始化数据 |

成功后应出现以下产物：

```bash
test -f software/uart_smoke/build/uart_smoke.elf
test -f software/uart_smoke/build/uart_smoke.bin
test -f software/uart_smoke/build/uart_smoke.vmem
test -f software/uart_smoke/build/uart_smoke.map
test -f software/uart_smoke/build/uart_smoke.dis
```

`uart_smoke.vmem` 是 Vivado 综合时真正写入片上 ROM 的文件。`add_vivado_sources.tcl` 会把它作为 `MemInitFile` generic 传给 `chip_vu9p`，再由 `chip_vu9p.sv` 传入 `coralnpu_soc.sv` 中的 `prim_rom_adv`。

可以用以下命令粗略检查启动地址和 ROM 镜像：

```bash
riscv32-unknown-elf-objdump -h software/uart_smoke/build/uart_smoke.elf
head -n 8 software/uart_smoke/build/uart_smoke.vmem
```

预期 `.init`、`.text`、`.rodata` 的运行地址位于 `0x10000000` 附近，`uart_smoke.vmem` 第一行是 `@00000000`，后面是一行一个 32-bit 十六进制机器字。

## 7. 创建 Vivado 工程

第三条路线是 FPGA 实现路线。创建工程前必须已经完成第 5 节和第 6 节，否则收源脚本会因为缺少 `CoralNPUChiselSubsystem.sv`、`rtl/vendor/` 或 `uart_smoke.vmem` 而停止。

执行命令：

```bash
vivado -mode batch -source scripts/create_vivado_project.tcl
```

这一步只创建或打开 Vivado project，并调用 `add_vivado_sources.tcl` 完成收源。工程会固定创建在：

```text
pro/amd_vu9p_coralnpu.xpr
```

这一步的目的，是在正式综合前确认 Vivado 能找到全部 RTL、vendor、generated RTL、XDC 和 ROM 初始化文件。它完成后，Vivado 工程中顶层应为 `chip_vu9p`。

收源脚本会按以下逻辑组织文件：

| 收源类别 | 目录或文件 | 作用 |
|---|---|---|
| OpenTitan vendor | `rtl/vendor/opentitan` | 提供 `prim`、`prim_generic`、`tlul`、`uart` 等可综合 RTL |
| ISPYocto vendor | `rtl/vendor/ispyocto` | 提供 ISPYocto 内部 RTL 和 RAM 文件 |
| Chisel resource RTL | `chisel_gen/hdl/verilog/`、`rtl/vendor/common_cells`、`rtl/vendor/cvfpu`、`rtl/vendor/fpu_div_sqrt_mvp` | 提供 `ClockGate`、`RstSync`、SRAM、RVV、矩阵核和 FPNew/CVFPU blackbox 实现 |
| 本地 IP | `rtl/ip/` | 提供 TL-UL 包、I2C、ISP wrapper 等本地可综合代码 |
| SoC RTL | `rtl/soc/` | 提供 `coralnpu_soc`、ROM/UART/clock table/autoboot 连接 |
| Chisel 生成子系统 | `rtl/generated/CoralNPUChiselSubsystem.sv` | 完整 CoralNPU 子系统和矩阵核进入 FPGA 综合的入口 |
| 板级顶层 | `rtl/board/chip_vu9p.sv`、`clkgen_vu9p.sv` | 连接板级端口、时钟复位、UART 和完整 SoC |
| XDC | `constraints/vu9p.xdc` | 约束 VCU118/VU9P 最小上板管脚 |
| ROM 软件 | `software/uart_smoke/build/uart_smoke.vmem` | 初始化片上 ROM，驱动 UART 打印 |

## 8. 综合、实现和 bitstream 生成

工程创建成功后，执行完整综合实现脚本：

```bash
VIVADO_JOBS=8 RESET_RUNS=1 WRITE_BIN=1 vivado -mode batch -source scripts/run_vivado_impl.tcl
```

这一步会调用 `create_vivado_project.tcl`，因此不要求你手动先打开 `.xpr`。脚本会依次启动 `synth_1` 和 `impl_1`，实现阶段执行到 `write_bitstream`。

环境变量含义如下：

| 环境变量 | 默认值 | 作用 |
|---|---:|---|
| `VIVADO_JOBS` | `8` | Vivado 并行任务数 |
| `RESET_RUNS` | `0` | 是否先清理已有 `synth_1/impl_1` 结果 |
| `WRITE_BIN` | `1` | 是否把 `.bit` 转成 `.bin` |

成功后应出现以下目录和文件：

```bash
test -f bitstream/chip_vu9p.bit
test -f bitstream/chip_vu9p.bin
test -f reports/post_synth_utilization.rpt
test -f reports/post_impl_timing_summary.rpt
test -f reports/post_impl_drc.rpt
test -f checkpoints/post_synth.dcp
test -f checkpoints/post_impl.dcp
```

综合实现完成不等于可以无条件上板。至少应检查以下报告：

| 报告 | 重点检查 | 目的 |
|---|---|---|
| `reports/post_synth_utilization.rpt` | LUT、FF、BRAM、DSP 是否异常膨胀 | 判断完整 CoralNPU 子系统是否导致资源超限 |
| `reports/post_impl_timing_summary.rpt` | WNS/TNS、未约束路径、时钟摘要 | 判断 50 MHz SoC 时钟及派生路径是否闭合 |
| `reports/post_impl_drc.rpt` | Error 级 DRC | 避免带明显实现错误下载 |
| `reports/post_impl_io.rpt` | 顶层端口是否都被正确约束 | 确认 XDC 与 `chip_vu9p.sv` 端口匹配 |

如果 `MemInitFile` 找不到，Vivado 综合应直接报错。这是预期行为，因为空 ROM 会让下载成功但 CPU 没有有效程序可执行，调试成本更高。

## 9. JTAG 链路检查和 FPGA 下载

板卡上电、JTAG 线连接、Vivado 能访问 hw_server 后，先做不下载的链路检查：

```bash
SKIP_PROGRAM=1 vivado -mode batch -source scripts/program_vu9p.tcl
```

这一步的目的，是确认 Hardware Manager 能连接到 `localhost:3121` 的 hw_server，能打开 JTAG target，并能扫描到匹配 `*xcvu9p*` 的器件。它不会改写 FPGA 配置。

如果 JTAG 连接在远程机器上，使用：

```bash
HW_SERVER_URL=192.168.1.20:3121 SKIP_PROGRAM=1 vivado -mode batch -source scripts/program_vu9p.tcl
```

链路检查通过后下载 bitstream：

```bash
vivado -mode batch -source scripts/program_vu9p.tcl
```

默认下载文件是：

```text
bitstream/chip_vu9p.bit
```

如果后续要下载其他 bitstream，可以指定：

```bash
BIT_FILE=bitstream/chip_vu9p.bit vivado -mode batch -source scripts/program_vu9p.tcl
```

下载成功后，`alive_led_o` 对应的 LED 应在复位释放后随计数器变化。LED 只能证明 bitstream、时钟和复位有基本活动，最终功能判断仍以 UART 打印为准。

## 10. 串口观察

当前最小软件使用 UART1，串口参数固定为：

```text
115200 baud, 8 data bits, no parity, 1 stop bit, no flow control
```

Linux 下可以使用 `picocom` 或 `screen`。串口设备名根据服务器识别情况可能是 `/dev/ttyUSB0`、`/dev/ttyUSB1` 或其他编号。

```bash
picocom -b 115200 /dev/ttyUSB0
```

或：

```bash
screen /dev/ttyUSB0 115200
```

复位释放并下载成功后，预期可以看到类似输出：

```text
coralnpu_vu9p_uart_smoke_start
boot_addr=0x10000000
uart1_base=0x40010000
dtcm_base=0x00010000
dtcm_check=0x...
alive=0x00000000
alive=0x00000001
alive=0x00000002
```

这些字符串的意义如下：

| 输出 | 说明 |
|---|---|
| `coralnpu_vu9p_uart_smoke_start` | CPU 已从 ROM 程序进入 `main` |
| `boot_addr=0x10000000` | 启动地址与 `BootAddr`、链接脚本、ROM 映射一致 |
| `uart1_base=0x40010000` | 软件正在访问 CoralNPU SoC 的 UART1 地址 |
| `dtcm_base=0x00010000` | `.data/.bss/stack` 使用 DTCM 区域 |
| `dtcm_check=...` | DTCM 可写全局数据路径至少能完成一次读写 |
| `alive=...` | CPU 没有停机，UART 发送路径持续工作 |

如果 LED 翻转但串口没有输出，优先检查 UART 管脚方向、串口号、波特率和复位释放状态。如果串口有乱码，优先检查 SoC 时钟频率是否仍为软件假设的 50 MHz，因为当前 UART NCO 是按 50 MHz 计算的。

## 11. 常见失败定位顺序

上板失败时不要同时改多个文件。按以下顺序定位，每次只收缩一个问题面。

| 阶段 | 失败现象 | 优先检查 |
|---|---|---|
| Chisel/vendor 生成 | 找不到 `CoralNPUChiselSubsystem.sv` | `scripts/linux_generate_chisel_subsystem.sh` 是否完整执行，Bazel 是否能下载外部仓库 |
| UART 软件生成 | 找不到 `uart_smoke.vmem` | RISC-V GCC 是否在 PATH，`RISCV_PREFIX` 是否正确 |
| Vivado 收源 | 报缺少 OpenTitan/ISPYocto 文件 | `rtl/vendor/` 是否由 Bazel 脚本同步完成 |
| Vivado 收源 | 报缺少 ROM 初始化文件 | 是否先执行了 `bash scripts/build_uart_smoke.sh` |
| 综合 | 找不到模块或 package | `add_vivado_sources.tcl` 收源顺序是否包含新增文件 |
| 实现 | 管脚或 I/O DRC 错误 | `constraints/vu9p.xdc` 与 `chip_vu9p.sv` 顶层端口是否一致 |
| 下载 | 找不到 JTAG target | 板卡上电、JTAG 线、hw_server 地址、`HW_TARGET_FILTER` |
| 下载 | 找不到 VU9P device | JTAG 链中器件名是否匹配 `HW_DEVICE_FILTER=*xcvu9p*` |
| 串口 | 无输出 | 串口号、UART 管脚方向、复位、ROM 是否真的初始化 |
| 串口 | 乱码 | SoC 工作时钟与 UART NCO 是否匹配 |

这个顺序的原则是从文件生成到 Vivado 工程，再到硬件连接，最后到软件现象。不要在 Vivado 还没有收源成功时修改 UART 软件，也不要在 JTAG 链路还没有扫描到器件时修改 RTL。

## 12. 第一阶段完成标准

当以下条件全部满足时，当前最小上板阶段可以认为完成：

```bash
test -f rtl/generated/CoralNPUChiselSubsystem.sv
test -d rtl/vendor/opentitan
test -d rtl/vendor/ispyocto
test -d rtl/vendor/common_cells
test -d rtl/vendor/cvfpu
test -d rtl/vendor/fpu_div_sqrt_mvp
grep -q "MatrixCoreTop" rtl/generated/CoralNPUChiselSubsystem.sv
test -f software/uart_smoke/build/uart_smoke.vmem
test -f pro/amd_vu9p_coralnpu.xpr
test -f bitstream/chip_vu9p.bit
test -f reports/post_impl_timing_summary.rpt
```

板卡现象上，还应满足：

- bitstream 可以通过 JTAG 下载到目标 VU9P 器件；
- 复位释放后 LED 有活动；
- 串口能打印 `coralnpu_vu9p_uart_smoke_start`；
- 串口能持续打印递增的 `alive`。

这些现象只证明最小上板链路成立，不证明矩阵核功能已经被软件测试覆盖。矩阵核已经随 CoralNPU 子系统进入综合，但后续还需要专门的软件 case 通过指令、寄存器或内存访问路径触发矩阵核计算，并设计可观测的结果检查方式。

## 13. 下一阶段进入矩阵核测试的接口点

最小 UART 程序稳定后，下一阶段不应直接扩大到完整神经网络。更稳妥的顺序是：

1. 保留当前 `chip_vu9p.sv`、`coralnpu_soc.sv`、`CoralNPUChiselSubsystem.sv` 的完整例化路径。
2. 在 `software/` 下新增矩阵核 smoke test 目录，不覆盖 `uart_smoke`。
3. 复用 `crt0.S`、`linker.ld` 和 `make_vmem.py` 的 ROM 生成方法。
4. 让新软件先打印矩阵核测试开始标志，再触发最小规模矩阵操作。
5. 每个测试都通过 UART 打印输入、期望输出、实际输出和 pass/fail。
6. 使用 `MEM_INIT_FILE` 环境变量切换新的 `.vmem`，不修改 RTL。

切换 ROM 镜像的方式如下：

```bash
MEM_INIT_FILE=software/matrix_smoke/build/matrix_smoke.vmem vivado -mode batch -source scripts/run_vivado_impl.tcl
```

这样做的好处是板级工程、收源脚本和下载脚本保持稳定，变化只集中在软件 case 和 ROM 初始化文件上。第一阶段 UART smoke test 也能一直作为回归基线保留。
