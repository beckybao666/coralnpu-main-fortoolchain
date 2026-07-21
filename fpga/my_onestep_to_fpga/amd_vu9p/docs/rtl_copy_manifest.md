# VU9P 上板源码复制清单

本文记录当前 `amd_vu9p` 目录内已经整理好的 RTL 与 Chisel 生成输入。该目录只保留上板构建需要的源码和生成规则，不引入 testbench、DPI、Verilator、波形、仿真模型或 Lint 文件。

## 板级 RTL

`rtl/board/` 存放 VU9P/VCU118 板级顶层代码：

- `chip_vu9p.sv`：FPGA 顶层，后续在这里例化完整 `coralnpu_soc`，并连接板卡时钟、复位、串口与 LED。
- `clkgen_vu9p.sv`：VCU118 300 MHz 差分系统时钟到 SoC 内部工作时钟的转换模块。

## SoC 手写 RTL

`rtl/soc/` 存放原工程中可直接综合、且当前上板最小系统需要复用的 SoC RTL：

- `top_pkg.sv`
- `top_racl_pkg.sv`
- `coralnpu_soc.sv`
- `clk_table.sv`
- `autoboot.sv`

没有复制 `chip_nexus.sv`、`chip_verilator.sv`、`clkgen_wrapper.sv`、`clkgen_xilultrascaleplus.sv`，因为它们分别属于旧板卡顶层、仿真顶层或旧时钟封装。

## 本地 IP RTL

`rtl/ip/coralnpu_tlul/` 存放 CoralNPU 自定义 TL-UL 包：

- `coralnpu_tlul_pkg_128.sv`
- `coralnpu_tlul_pkg_32.sv`
- `coralnpu_tlul.core`

`rtl/ip/i2c_master/` 存放 I2C Master 的可综合 RTL：

- `i2c_master_pkg.sv`
- `i2c_master.sv`
- `i2c_master_top.sv`
- `i2c_master.core`

`rtl/ip/ispyocto_wrapper/` 存放本地 ISP wrapper 与 TL-UL/AHB-Lite 适配代码：

- `isp_config.svh`
- `ahb_pkg.sv`
- `axi_pkg.sv`
- `isp_wrapper_reg_pkg.sv`
- `isp_wrapper_reg_top.sv`
- `isp_wrapper.sv`
- `tlul2ahblite.v`
- `ahblite_enc.v`
- `tlul_dec.v`
- `tlul2ahblite.core`
- `ispyocto.core`
- `ispyocto.BUILD`

没有复制 `isp_wrapper_tb.sv`、`cam_signal_generator.sv`、`i2c_master_tb.sv`、`i2c_slave_model.sv`、`.vlt`、`dv/`、`lint/` 等仿真或检查文件。

## Chisel 生成输入

`chisel_gen/` 存放后续在本目录内生成 `CoralNPUChiselSubsystem.sv` 所需的源码和规则。

已复制内容包括：

- `chisel_gen/hdl/chisel/src/`
- `chisel_gen/fpga/ip/coralnpu_chisel_subsystem_default/`
- `chisel_gen/rules/`
- `chisel_gen/lib/`
- `chisel_gen/utils/get_workspace_status.sh`
- `chisel_gen/third_party/llvm-firtool/`
- `chisel_gen/third_party/common_cells/`
- `chisel_gen/third_party/cvfpu/`
- `chisel_gen/third_party/fpu_div_sqrt_mvp/`
- `chisel_gen/third_party/rocket_chip/`
- `chisel_gen/WORKSPACE`
- `chisel_gen/.bazelrc`

其中矩阵核源码位于：

- `chisel_gen/hdl/chisel/src/coralnpu/matrix/MatrixCore.scala`

RVV 相关源码位于：

- `chisel_gen/hdl/chisel/src/coralnpu/rvv/RvvAlu.scala`
- `chisel_gen/hdl/chisel/src/coralnpu/rvv/RvvCore.scala`
- `chisel_gen/hdl/chisel/src/coralnpu/rvv/RvvDecode.scala`
- `chisel_gen/hdl/chisel/src/coralnpu/rvv/RvvInterface.scala`

复制 Chisel 源码时排除了 `*Test*.scala`、`*Spec.scala`、`*Testbench.scala` 和 `TestingUtils.scala`，因为这些属于验证/仿真用途，不参与上板最小系统综合。

当前默认生成入口位于 `chisel_gen/hdl/chisel/src/soc/SoCChiselConfig.scala` 和 `CoralNPUChiselSubsystem.scala`。默认 `CoreTlul` 配置已经打开 `enableRvv`、`enableFloat` 和 `enableMatrix`，因此生成 `CoralNPUChiselSubsystem.sv` 时会把矩阵核纳入真实硬件层次。

`chisel_gen/hdl/verilog/` 中的下列内容不是仿真文件，而是 Chisel blackbox/resource 的可综合实现，Vivado 收源脚本会直接读取：

- `ClockGate.sv`
- `RstSync.sv`
- `Sram.v`
- `Sram_1rw_256x256.v`
- `Sram_1rwm_256x288.v`
- `rvv/inc/`
- `rvv/common/`
- `rvv/design/`
- `matrix/design/`

## 当前仍需由脚本生成或展开的目录

`rtl/generated/` 目前为空。这里后续应放置由 Chisel 生成得到的：

- `CoralNPUChiselSubsystem.sv`

`rtl/vendor/` 目前只保留目录入口，不手工复制外部仓库源码。后续在 Linux 服务器上运行：

```bash
./scripts/linux_generate_chisel_subsystem.sh
```

该脚本会让 Bazel 下载、校验并打补丁外部仓库，然后把上板工程需要消费的源码同步到以下固定目录：

- `rtl/vendor/opentitan/`：lowRISC/OpenTitan RTL 依赖，例如 UART、TL-UL、prim、prim_generic、ROM、寄存器和相关工具模块。
- `rtl/vendor/ispyocto/`：外部 ISPYocto 内部 RTL，例如 `inc/*.vh`、`ispyocto/*.v`、`rams/*.v`。
- `rtl/vendor/common_cells/`：Chisel/RVV/浮点路径可能引用的 common_cells RTL 和 include 文件。
- `rtl/vendor/cvfpu/`：Chisel/RVV/浮点路径可能引用的 FPnew/CVFPU RTL。
- `rtl/vendor/fpu_div_sqrt_mvp/`：Chisel/RVV/浮点除法、开方路径可能引用的外部 RTL。

这些目录不是遗漏的普通本地复制项，而是由 Bazel 管理版本、下载、校验和 patch，再由脚本落位到 `rtl/vendor/` 的外部依赖。Vivado 收源阶段只从 `rtl/vendor/` 消费这些 vendor 源码，不直接从 `chisel_gen/bazel-*/external/` 或 Bazel output_base 收源。
