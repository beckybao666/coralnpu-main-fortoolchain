# PHINE VU9P RTL 与第三方依赖清单

本文记录 `phine_vu9p` 目录中与综合上板有关的 RTL、Chisel 输入和第三方 vendor 依赖。它用于迁移到新服务器前确认工程是否完整，也用于后续新增 OOC 分块时判断哪些文件应该进入 Vivado。

## 板级 RTL

`rtl/board/` 只保存 PHINE 板级入口：

- `chip_phine_vu9p.sv`：板级顶层。它例化 `clkgen_phine_vu9p` 和完整 `coralnpu_soc`，并把板级时钟、复位、UART 和调试输出接入 SoC。
- `clkgen_phine_vu9p.sv`：板级时钟封装。当前实现以可综合和流程验证为优先，后续应根据 PHINE 输入时钟资料替换为最终 MMCM/BUFG 方案。

这两个文件用于顶层链接和上板实现。真实上板前，必须根据 PHINE 板卡资料复核端口语义、复位极性、时钟频率、电平标准和管脚约束。

## SoC 手写 RTL

`rtl/soc/` 保存顶层 SoC wrapper 和上板需要的辅助逻辑：

- `coralnpu_soc.sv`
- `top_pkg.sv`
- `top_racl_pkg.sv`
- `clk_table.sv`
- `autoboot.sv`

`coralnpu_soc.sv` 内部完整例化 OpenTitan 风格 ROM、UART、I2C、ISP wrapper、TL-UL 互连以及 Chisel 生成的 `CoralNPUChiselSubsystem`。矩阵核不在板级顶层单独例化，而是在 Chisel 子系统内部随 CoralNPU 计算路径进入综合。

## 本地 IP RTL

`rtl/ip/` 保存 SoC 需要的本地可综合 IP：

- `rtl/ip/coralnpu_tlul/`：CoralNPU 使用的 TL-UL package 和接口定义。
- `rtl/ip/i2c_master/`：I2C master 可综合 RTL。
- `rtl/ip/ispyocto_wrapper/`：ISP wrapper、寄存器顶层、TL-UL 到 AHB-Lite 适配和相关 package。

该目录不应包含 testbench、行为模型、DPI、lint 或仿真波形脚本。

## Chisel 生成输入

`chisel_gen/` 是复制到新服务器后重新生成 `CoralNPUChiselSubsystem.sv` 的工作区。关键内容包括：

- `chisel_gen/WORKSPACE`
- `chisel_gen/.bazelrc`
- `chisel_gen/rules/`
- `chisel_gen/lib/`
- `chisel_gen/utils/get_workspace_status.sh`
- `chisel_gen/hdl/chisel/src/`
- `chisel_gen/hdl/verilog/`
- `chisel_gen/fpga/ip/coralnpu_chisel_subsystem_default/`
- `chisel_gen/third_party/llvm-firtool/`
- `chisel_gen/bazel-distdir/`

矩阵核源码位于：

- `chisel_gen/hdl/chisel/src/coralnpu/matrix/`
- `chisel_gen/hdl/verilog/matrix/design/`

RVV 和浮点相关源码位于：

- `chisel_gen/hdl/chisel/src/coralnpu/rvv/`
- `chisel_gen/hdl/chisel/src/coralnpu/float/`
- `chisel_gen/hdl/verilog/rvv/`

`chisel_gen/hdl/verilog/ClockGate.sv`、`RstSync.sv`、`Sram.v`、RVV RTL、matrix RTL 和部分 blackbox resource 不是仿真冗余文件。它们会被 Bazel/Chisel 作为资源打包进生成流程，必须保留。

## 第三方 vendor RTL

Vivado 最终只从 `rtl/vendor/` 消费第三方 RTL。当前工程需要以下 vendor 目录：

- `rtl/vendor/opentitan/`
- `rtl/vendor/ispyocto/`
- `rtl/vendor/common_cells/`
- `rtl/vendor/cvfpu/`
- `rtl/vendor/fpu_div_sqrt_mvp/`
- `rtl/vendor/RVVI/`，如果当前 Chisel 配置仍引用 RVVI resource。

这些目录可以由 `scripts/bazel/linux_generate_chisel_subsystem.sh` 在 Linux 服务器上同步生成，也可以在离线服务器上从已验证的缓存或压缩包恢复。恢复后的目录结构必须与 Vivado 和 Bazel 预期一致。

特别注意 `cvfpu`：原工程引用的 CVFPU 版本需要包含 TH/C910 divsqrt 相关文件，例如：

- `src/fpnew_divsqrt_th_64_multi.sv`
- `vendor/openc910/C910_RTL_FACTORY/gen_rtl/vfdsu/rtl/ct_vfdsu_ctrl.v`
- `vendor/openc910/C910_RTL_FACTORY/gen_rtl/vfdsu/rtl/ct_vfdsu_top.v`

如果离线 vendor 中缺少这些文件，Bazel/Chisel 生成可能在中后段报 `BlackBoxNotFoundException`，Vivado 也可能因为 CVFPU 接口版本不匹配而综合失败。

## 可重新生成的产物

以下文件不是迁移到新服务器前必须存在的源文件，可以重新生成：

- `rtl/generated/CoralNPUChiselSubsystem.sv`
- `software/uart_smoke/build/uart_smoke.vmem`
- `prj/ooc_coralnpu_chisel_subsystem/dcp/coralnpu_chisel_subsystem.dcp`
- `prj/ooc_coralnpu_soc_shell/dcp/coralnpu_soc_shell.dcp`
- `prj/top_link/` 下的 Vivado 工程、日志、报告和 bitstream

在新服务器上，推荐按运行手册顺序重新生成这些产物，而不是依赖旧机器上的绝对路径和缓存目录。

## 迁移前检查原则

迁移到新服务器前，应确认：

1. `chisel_gen/bazel-distdir/` 中包含无外网环境必须本地提供的 Bazel 下载归档。
2. `scripts/bazel/bazel_offline_overrides.args` 不包含必须依赖旧服务器私有路径才能运行的关键 vendor 指向。
3. `rtl/vendor/` 中的第三方 RTL 已经完整，或者新服务器具备联网能力或完整 Bazel distdir，能够重新生成它们。
4. `scripts/project/create_vivado_project.tcl`、`scripts/project/add_vivado_sources.tcl`、`scripts/impl/run_vivado_impl.tcl` 都使用相对路径推导工程根目录。
5. 不把 `prj/`、`.bazel_output_user_root/`、`chisel_gen/bazel-*` 当成源文件同步依据。
