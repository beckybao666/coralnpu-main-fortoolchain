# PHINE VU9P CoralNPU 上板运行手册

本文记录从源码目录复制到 Linux 服务器后，生成 RTL、构建 UART smoke 程序、运行 OOC 综合和顶层实现的推荐顺序。所有命令默认在 `phine_vu9p` 根目录执行。

## 1. 检查目录完整性

先确认工程目录中包含必要入口：

```bash
for p in \
  chisel_gen/WORKSPACE \
  chisel_gen/rules/chisel_repos_minimal.bzl \
  scripts/bazel/linux_generate_chisel_subsystem.sh \
  scripts/software/build_uart_smoke.sh \
  rtl/board/chip_phine_vu9p.sv \
  rtl/board/clkgen_phine_vu9p.sv \
  rtl/soc/coralnpu_soc.sv \
  constraints/phine_vu9p.xdc
do
  [ -e "$p" ] && echo "OK:   $p" || echo "MISS: $p"
done
```

如果服务器没有外网，还要确认离线归档或 vendor 目录已经带过去：

```bash
for p in \
  chisel_gen/bazel-distdir \
  rtl/vendor/common_cells \
  rtl/vendor/cvfpu \
  rtl/vendor/fpu_div_sqrt_mvp \
  rtl/vendor/opentitan \
  rtl/vendor/ispyocto
do
  [ -e "$p" ] && echo "OK:   $p" || echo "MISS: $p"
done
```

## 2. 生成完整 CoralNPU 子系统 RTL

联网服务器可以直接运行：

```bash
bash scripts/bazel/linux_generate_chisel_subsystem.sh
```

无外网服务器应优先使用工程内 `chisel_gen/bazel-distdir` 和 `chisel_gen/bazel-repository-cache`。如果外部仓库已经在 Bazel output base 中展开过，可以用 nofetch 模式：

```bash
BAZEL_FETCH_MODE=nofetch bash scripts/bazel/linux_generate_chisel_subsystem.sh
```

脚本完成后应看到：

```bash
ls -lh rtl/generated/CoralNPUChiselSubsystem.sv
grep -nE "module (CoralNPUChiselSubsystem|RvvCore|MatrixCoreTop|MatrixFrontEnd)" \
  rtl/generated/CoralNPUChiselSubsystem.sv | head
```

这一步生成的是完整 Chisel 子系统综合输入文件，其中包含 scalar、RVV、矩阵核、TL-UL/AXI 边界和相关 blackbox 展开资源。

## 3. 构建 UART smoke 程序

如果 `riscv32-unknown-elf-*` 工具链已经在 `PATH` 中：

```bash
bash scripts/software/build_uart_smoke.sh
```

如果工具链来自 Bazel 缓存或其他固定路径：

```bash
RISCV_PREFIX=/path/to/riscv32-unknown-elf- \
  bash scripts/software/build_uart_smoke.sh
```

完成后检查 VMEM：

```bash
ls -lh software/uart_smoke/build/uart_smoke.vmem
head -n 8 software/uart_smoke/build/uart_smoke.vmem
```

`uart_smoke.vmem` 会作为 `chip_phine_vu9p` 的 `MemInitFile` generic 传入 ROM 初始化路径。

## 4. 运行 CoralNPU 子系统 OOC 综合

子系统 OOC 只收入 `rtl/generated/CoralNPUChiselSubsystem.sv`，不收入板级顶层、SoC shell、XDC 或 UART VMEM：

```bash
source /opt/Xilinx/Vivado/2023.1/settings64.sh
vivado -mode batch -nolog -nojournal \
  -source scripts/ooc_coralnpu_chisel_subsystem/run_ooc_synth.tcl
```

输出目录在：

```text
prj/ooc_coralnpu_chisel_subsystem/
```

重点产物是 DCP、stub、utilization report 和 synthesis log。

## 5. 运行 SoC shell OOC 综合

SoC shell OOC 负责 ROM、UART、TL-UL wrapper、板级 SoC 边界以及 Chisel 子系统 stub 连接：

```bash
vivado -mode batch -nolog -nojournal \
  -source scripts/ooc_coralnpu_soc_shell/run_ooc_synth.tcl
```

输出目录在：

```text
prj/ooc_coralnpu_soc_shell/
```

如果这里报端口不匹配，优先检查 `CoralNPUChiselSubsystem.sv` 是否为最新生成版本，以及子系统 stub 是否来自同一次 OOC 输出。

## 6. 顶层链接和实现

顶层流程读取各 OOC DCP，链接到 `chip_phine_vu9p`，再执行 opt/place/route/bitstream：

```bash
vivado -mode batch -nolog -nojournal \
  -source scripts/top_link/run_top_impl.tcl
```

顶层工程、日志和报告放在：

```text
prj/top_link/
```

如果只是检查资源占用，可以先停在 synthesis 或 opt 后报告；如果要生成 bitstream，则必须确认 PHINE 板级 XDC 已经与实物板卡一致。

## 7. 同步注意事项

以下内容属于源代码或脚本，修改后必须同步到 Linux 服务器：

- `chisel_gen/` 中的 Bazel workspace、Scala/Chisel、Verilog、rules 和 utils；
- `rtl/board/`、`rtl/soc/`、`rtl/vendor/`；
- `constraints/`；
- `scripts/`；
- `software/uart_smoke/`；
- `docs/`。

以下内容属于生成物，可以在 Linux 服务器重新生成：

- `rtl/generated/CoralNPUChiselSubsystem.sv`；
- `software/uart_smoke/build/`；
- `prj/`；
- `.bazel_output_user_root/`；
- Vivado `.Xil`、`.jou`、`.log` 临时文件。
