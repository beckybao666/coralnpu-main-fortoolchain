# PHINE VU9P OOC 脚本目录结构

本文记录 `phine_vu9p/scripts` 的脚本分层方式，以及当前 OOC 子任务如何在脚本中体现。

## 脚本目录分层

`scripts` 根目录不再直接平铺主要流程脚本，而是按目标阶段分目录管理：

- `scripts/bazel/`
  - 负责 Bazel/Chisel 生成完整 `CoralNPUChiselSubsystem.sv`，并把第三方 RTL vendor 固定落位到 `rtl/vendor`。
  - 主入口：`scripts/bazel/linux_generate_chisel_subsystem.sh`
  - 离线参数：`scripts/bazel/bazel_offline_overrides.args`

- `scripts/software/`
  - 负责构建最小 UART smoke 裸机程序，生成 ROM 初始化文件。
  - 主入口：`scripts/software/build_uart_smoke.sh`

- `scripts/project/`
  - 负责 Vivado 顶层工程创建和 RTL/XDC 收源。
  - 主入口：`scripts/project/create_vivado_project.tcl`
  - 收源脚本：`scripts/project/add_vivado_sources.tcl`

- `scripts/ooc_flow/`
  - 负责维护 OOC 子任务清单。
  - 主入口：`scripts/ooc_flow/ooc_modules.tcl`

- `scripts/ooc_coralnpu_chisel_subsystem/`
  - 当前已经启用的 OOC 子任务。
  - 只收入 `rtl/generated/CoralNPUChiselSubsystem.sv`。
  - 输出 `prj/ooc_coralnpu_chisel_subsystem/dcp/coralnpu_chisel_subsystem.dcp` 和 `prj/ooc_coralnpu_chisel_subsystem/stubs/CoralNPUChiselSubsystem_stub.v`。

- `scripts/ooc_isp_subsystem/`
  - 计划中的 OOC 子任务占位目录。
  - 当前不参与综合和 DCP 链接。

- `scripts/impl/`
  - 负责顶层综合、读取 OOC DCP、opt/place/route、报告和可选 bitstream。
  - 主入口：`scripts/impl/run_vivado_impl.tcl`

- `scripts/program/`
  - 负责 Vivado Hardware Manager 下载。
  - 主入口：`scripts/program/program_phine_vu9p.tcl`

## 当前 OOC 子任务状态

OOC 子任务不只用目录名表达，也写在 `scripts/ooc_flow/ooc_modules.tcl` 中。这个清单是顶层实现脚本读取的依据。

当前清单中有三类状态：

- `enabled`：已经有可执行 OOC 脚本、DCP、stub 和顶层 cell path，顶层实现脚本会强制检查并链接。
- `planned`：计划拆分，但还没有验证完整 source closure、stub 和 cell path，不参与当前实现。
- `top_rtl`：保留在顶层 RTL 综合中，不作为 OOC DCP 处理。

当前只有一个 `enabled` 项：

```text
coralnpu_chisel_subsystem
```

对应顶层 cell path：

```text
i_coralnpu_soc/i_chisel_subsystem
```

当前计划项：

```text
isp_subsystem
```

它先记录在清单和 `scripts/ooc_isp_subsystem/README.md` 中。后续只有确认 ISP 的独立 top、完整收源、stub 接口和顶层实例路径后，才可以把它从 `planned` 改为 `enabled`。

## 顶层实现脚本的执行逻辑

`scripts/impl/run_vivado_impl.tcl` 不再写死单个 DCP。它会：

1. 读取 `scripts/ooc_flow/ooc_modules.tcl`。
2. 找出所有 `status = enabled` 的 OOC 子任务。
3. 检查每个子任务的 DCP 和 stub 是否存在。
4. 用 stub 完成顶层综合。
5. 对每个启用子任务执行 `read_checkpoint -cell <cell> <dcp>`。
6. 继续执行 `opt_design`、`place_design`、`route_design`。

因此，新增 OOC 子任务时不应该直接改散落在各处的路径，而应该先改 `scripts/ooc_flow/ooc_modules.tcl`，再补对应 `scripts/ooc_<module_name>/` 子目录。
