# PHINE VU9P CoralNPU 上板工程范围说明

本目录用于 PD-VU9P-LSI SOLO 板卡上的 CoralNPU 最小上板工程。FPGA 器件保持为 `xcvu9p-flga2104-2L-e`，板级工程命名、顶层文件、约束文件、脚本输出目录和日志目录均使用 PHINE 工程命名。

## 工程目标

当前阶段的目标不是完成最终时序收敛，而是先完成完整 CoralNPU 子系统的可综合验证，并获得资源占用数据。工程采用 OOC/DCP 分块策略，先分别综合大模块并生成 DCP，再在顶层工程中链接 DCP、约束板级 IO、执行后续实现流程。

最小测试程序使用 UART smoke case。该程序被编译成 `software/uart_smoke/build/uart_smoke.vmem`，再通过顶层 generic `MemInitFile` 传入片上 ROM 初始化路径。

## 目录角色

- `chisel_gen/`：独立 Bazel workspace，用于从 Chisel/Scala 和原始 RTL 生成 `CoralNPUChiselSubsystem.sv`。
- `rtl/generated/`：保存 Bazel 生成后的综合输入 RTL。
- `rtl/vendor/`：保存 Vivado 收源需要的第三方 RTL vendor 文件。
- `rtl/soc/`：保存 SoC wrapper、ROM、autoboot、时钟表等板级集成 RTL。
- `rtl/board/`：保存 PHINE 板级顶层和时钟生成封装。
- `constraints/`：保存 PHINE 板卡约束。当前约束以官方资料中的关键板级接口为准，未确认接口必须保持禁用或保守占位。
- `software/uart_smoke/`：保存最小 UART 打印程序和 VMEM 转换脚本。
- `scripts/bazel/`：保存 Bazel/Chisel 生成脚本。
- `scripts/software/`：保存裸机软件构建脚本。
- `scripts/ooc_coralnpu_chisel_subsystem/`：保存 CoralNPU Chisel 子系统 OOC 综合脚本。
- `scripts/ooc_coralnpu_soc_shell/`：保存 SoC shell OOC 综合脚本。
- `scripts/top_link/`：保存顶层读取 DCP、链接、实现和 bitstream 生成脚本。
- `prj/`：保存长期 Vivado 工程、OOC 工程、DCP、日志和报告。

## 工具链路线

1. Bazel 在 `chisel_gen/` 内运行，解析 Chisel/Scala、Verilog 和外部仓库，生成完整的 `CoralNPUChiselSubsystem.sv`。
2. RISC-V 裸机工具链编译 `software/uart_smoke`，生成 ROM 初始化文件 `uart_smoke.vmem`。
3. Vivado 先对 `CoralNPUChiselSubsystem` 做 OOC 综合，输出子系统 DCP 和 stub。
4. Vivado 再对 SoC shell 做 OOC 综合。该模块负责 ROM、UART、TL-UL wrapper、板级适配逻辑与 Chisel 子系统边界连接。
5. 顶层 PHINE 工程读取前两步 DCP，链接到 `chip_phine_vu9p`，再执行 opt/place/route/bitstream。

## 离线迁移要求

若新服务器没有外网，至少要保证以下内容在工程目录中可用：

- `chisel_gen/bazel-distdir/` 中保存 Bazel 需要下载的归档文件；
- `rtl/vendor/common_cells/`；
- `rtl/vendor/cvfpu/`；
- `rtl/vendor/fpu_div_sqrt_mvp/`；
- `rtl/vendor/opentitan/`；
- `rtl/vendor/ispyocto/`；
- 必要时保留 `chisel_gen/bazel-repository-cache/` 或 `.bazel_output_user_root/`，作为已经展开过的 Bazel 缓存。

脚本默认不依赖工程目录之外的绝对路径。需要使用旧服务器缓存时，应通过环境变量显式指定，不应写死到脚本中。

## 当前边界

本工程已经按 PHINE 命名组织脚本和文档。板级约束已经从占位状态改为 PHINE 方向的约束入口，但最终 IO 管脚、电平标准、复位极性和 UART 连接仍应在拿到完整板卡原理图、XDC 或硬件手册后再次复核。
