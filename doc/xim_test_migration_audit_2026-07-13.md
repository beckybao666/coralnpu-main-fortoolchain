# XIM 单指令/混合序列测试迁移审计（2026-07-13）

## 1. 结论

- 只读基线：`C:\Users\ghw\Desktop\SME\coral npu集成1.0\coralnpu-main-forfpga`。
- 工作区：`D:\coralnpu_work\coralnpu-main-toolchain`。
- 本次没有写入只读基线。
- 在迁移前，单指令与混合多指令两套 cocotb Python、Bazel 测试定义、
  C/C++ runner、编码/期望字表以及矩阵 RTL 均与基线逐字节相同。
- 本次只改了正常指令的 C/C++ 发射层：单指令 56 个正常发射、混合序列
  44 个正常发射改由 XIM 助记符经过 GAS；混合序列 6 个故意非法的 trap
  注入仍使用原始 `.word`。
- 累加压力路径的 36 个基础族 × 10 次字段变化（共 360 个 case）也已全部
  改为编译期 XIM 助记符。原 case 展开顺序、step id、状态写入、打印、判定和
  `ebreak` 均未改变；每个操作数由 GCC `"i"` 常量约束替换成数字字面量后再
  交给 GAS。
- 另外将 frontdoor 正常程序中的 26 个编译期常量发射点改为 LIM、PSET、
  ZERO、LDR/STR、LD1B/ST1W、MOVA、SMOPA 助记符。函数、执行顺序、状态字、
  `ebreak` 均未改。
- Bazel 的静态选择链已经闭合到 `toolchain/local/xim` 下的 GNU GCC/GAS，
  测试 target 名称和启动入口没有变化。当前 Windows 工作区的该安装目录只有
  `.gitkeep`，所以最终编译、反汇编和 cocotb 动态验证应在 Linux 服务器安装
  工具链后执行。

## 2. 两套测试的完整入口和程序链路

### 2.1 单指令测试

- cocotb testcase：`core_mini_matrix_instr_step_smoke`，定义于
  `tests/cocotb/matrix_ml_ops_cocotb_test.py:2231-2253`。
- Verilator 普通 target：
  `//tests/cocotb:matrix_ml_ops_cocotb_test_core_mini_matrix_instr_step_smoke`。
- VCS 普通 target：
  `//tests/cocotb:vcs_matrix_ml_ops_cocotb_test_core_mini_matrix_instr_step_smoke`。
- Verilator 波形 target：
  `//tests/cocotb:matrix_ml_ops_waves_cocotb_test_core_mini_matrix_instr_step_smoke`。
- VCS 波形 target：
  `//tests/cocotb:vcs_matrix_ml_ops_waves_cocotb_test_core_mini_matrix_instr_step_smoke`。
- Bazel suite/testcase 声明：`tests/cocotb/BUILD:811-813,898-937,939-979`。
- C/C++ 构建 target：`//tests/cocotb/matrix/ml_ops:matrix_instr_step`；ELF
  filegroup 为 `:matrix_mlop_tests`，见
  `tests/cocotb/matrix/ml_ops/BUILD:8-18,51-57`。
- C/C++ 程序：
  `matrix_instr_encoding.h`（独立期望机器字与描述符）、
  `matrix_instr_step_runner.cc`（ABI/状态机/ebreak）、
  `matrix_instr_steps.cc`（发射层）、
  `matrix_instr_asm.h`（机器字到助记符的可审计映射）。
- cocotb 通过 runfiles 加载
  `coralnpu_hw/tests/cocotb/matrix/ml_ops/matrix_instr_step.elf`，符号列表见
  `tests/cocotb/matrix_ml_ops_cocotb_test.py:28-40`。

启动命令：

```sh
# 默认 fixed_outer
bazel test //tests/cocotb:matrix_ml_ops_cocotb_test_core_mini_matrix_instr_step_smoke

# 一个或多个 step id（逗号分隔）
bazel test --test_env=MATRIX_STEP_ID=1,9,56 \
  //tests/cocotb:matrix_ml_ops_cocotb_test_core_mini_matrix_instr_step_smoke

# 规范 group：fixed_outer / float_outer / all_outer /
# multi_vector_inner_product / move / all_matrix
bazel test --test_env=MATRIX_STEP_GROUP=all_matrix \
  //tests/cocotb:matrix_ml_ops_cocotb_test_core_mini_matrix_instr_step_smoke

# 可选寄存器打印
bazel test --test_env=MATRIX_DUMP_REGS=1 --test_env=MATRIX_STEP_GROUP=all_matrix \
  //tests/cocotb:matrix_ml_ops_waves_cocotb_test_core_mini_matrix_instr_step_smoke
```

选择逻辑和别名完整定义在
`tests/cocotb/matrix_ml_ops_cocotb_test.py:157-195`。

### 2.2 混合多指令序列测试

- cocotb testcase：`core_mini_matrix_instr_sequence_smoke`，定义于
  `tests/cocotb/matrix_ml_ops_sequence_cocotb_test.py:3112-3133`。
- Verilator 普通 target：
  `//tests/cocotb:matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke`。
- VCS 普通 target：
  `//tests/cocotb:vcs_matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke`。
- Verilator 波形 target：
  `//tests/cocotb:matrix_ml_ops_sequence_waves_cocotb_test_core_mini_matrix_instr_sequence_smoke`。
- VCS 波形 target：
  `//tests/cocotb:vcs_matrix_ml_ops_sequence_waves_cocotb_test_core_mini_matrix_instr_sequence_smoke`。
- Bazel suite/testcase 声明：`tests/cocotb/BUILD:815-817,1026-1106`。
- C/C++ 构建 target：`//tests/cocotb/matrix/ml_ops:matrix_instr_sequence`；
  ELF filegroup 为 `:matrix_mlop_sequence_tests`，见
  `tests/cocotb/matrix/ml_ops/BUILD:30-38,75-81`。
- C/C++ 程序：
  `matrix_instr_sequence_encoding.h`（期望字/op id）、
  `matrix_instr_sequence_runner.cc`（状态机、fflags、trap handler）、
  `matrix_instr_sequence_steps.cc`（正常助记符与非法字发射）、
  `matrix_instr_asm.h`（共享正常助记符映射）。
- cocotb 加载
  `coralnpu_hw/tests/cocotb/matrix/ml_ops/matrix_instr_sequence.elf`，符号列表见
  `tests/cocotb/matrix_ml_ops_sequence_cocotb_test.py:23-37`。

启动命令：

```sh
# 默认 all：compute + feedback + hazard + fflags，默认排除故障用例
bazel test //tests/cocotb:matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke

# 一个或多个 sequence id
bazel test --test_env=MATRIX_SEQUENCE_ID=1,10,29 \
  //tests/cocotb:matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke

# 规范 group：all / compute / feedback / hazard / fflags / legacy / trap_debug
bazel test --test_env=MATRIX_SEQUENCE_GROUP=hazard \
  //tests/cocotb:matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke

# trap/fault 用例必须显式打开
bazel test --test_env=MATRIX_SEQUENCE_GROUP=trap_debug \
  --test_env=MATRIX_SEQUENCE_ENABLE_FAULT_CASES=1 \
  //tests/cocotb:matrix_ml_ops_sequence_waves_cocotb_test_core_mini_matrix_instr_sequence_smoke

# 可选：寄存器打印和每条 op 后额外排空周期
bazel test --test_env=MATRIX_DUMP_REGS=1 \
  --test_env=MATRIX_SEQUENCE_POST_OP_DRAIN_CYCLES=32 \
  //tests/cocotb:matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke
```

用例表在 `tests/cocotb/matrix_ml_ops_sequence_cocotb_test.py:2398-2608`，
选择/故障门控在 `:2612-2682`。

`rules/coco_tb.bzl:334-393,469-554,556-655` 证明真实 target 命名规则：
Verilator 为 `<suite>_<testcase>`，VCS 为 `vcs_<suite>_<testcase>`。

### 2.3 累加压力测试（36 族 × 10 编码变化）

- cocotb 动态用例生成在
  `tests/cocotb/matrix_ml_ops_accumulate_cocotb_test.py:1592-1655`；每个基础族
  调用同一原有流程，连续执行 10 个不复位的字段变化并累加检查 ZA。
- ELF：`coralnpu_hw/tests/cocotb/matrix/ml_ops/matrix_instr_accum.elf`，定义见
  同一 Python 文件 `:28`。
- C/C++：`matrix_instr_accum_encoding.h`（36 族描述和 360 个期望字公式）、
  `matrix_instr_accum_runner.cc`（状态/符号/ebreak）和
  `matrix_instr_accum_steps.cc`（唯一改动的发射层）。构建定义见
  `tests/cocotb/matrix/ml_ops/BUILD:19-28,68-74`。
- 启动 target 保持：

```sh
bazel test \
  //tests/cocotb:matrix_ml_ops_accumulate_cocotb_test_core_mini_matrix_instr_accumulate_sequence_smoke
```

### 2.4 frontdoor 与 MobileNet 活动程序

- frontdoor testcase：
  `tests/cocotb/matrix_frontdoor_data_path_cocotb_test.py:71`；它检查固定符号地址、
  LDR→STR 数据、checksum、LD1B→MOVA→SMOPA→ST1W 非零/掩码结果和最终
  status=`0x2000`。ELF 构建见 `tests/cocotb/matrix/ml_ops/BUILD:40-49,60-66`。
- frontdoor 原启动 target 保持：

```sh
bazel test \
  //tests/cocotb:matrix_frontdoor_data_path_cocotb_test_core_mini_matrix_frontdoor_data_path_smoke
```

- MobileNet testcase 在
  `tests/cocotb/matrix_nn_mobilenet_tflm_cocotb_test.py:12-45`，runner/ELF 定义在
  `tests/cocotb/BUILD:836-893`。本轮只把活动 kernel 的 SMOPA/ZERO 发射改为助记符，
  MobileNet 阶段选择、golden、打印和判定没有修改。

### 2.5 参考目录与工作目录的一一映射

以下所有相对路径在两棵树中一一对应。参考文件的绝对路径为
`C:\Users\ghw\Desktop\SME\coral npu集成1.0\coralnpu-main-forfpga\<相对路径>`；
工作文件的绝对路径为
`D:\coralnpu_work\coralnpu-main-toolchain\<相对路径>`。

| 类型 | 相对路径 | 工作区改动 |
|---|---|---|
| 矩阵硬件 | `hdl/verilog/matrix/design` | 116/116 文件逐字节相同；本轮零修改。 |
| Chisel 接入 | `hdl/chisel/src/coralnpu/matrix/MatrixCore.scala` | 逐字节相同。 |
| cocotb/Bazel 入口 | `tests/cocotb/BUILD`、四个 matrix `*_cocotb_test.py`、`rules/coco_tb.bzl` | 逐字节相同。 |
| 单指令 | `tests/cocotb/matrix/ml_ops/matrix_instr_*` | encoding/runner 相同；仅 `steps.cc` 发射层和 BUILD srcs 改动，新增 `matrix_instr_asm.h`。 |
| 累加 | `tests/cocotb/matrix/ml_ops/matrix_instr_accum_*` | encoding/runner 相同；仅 `steps.cc` 发射层改动。 |
| 混合序列 | `tests/cocotb/matrix/ml_ops/matrix_instr_sequence_*` | encoding/runner 相同；仅 `steps.cc` 正常助记符/非法 raw-word 分流。 |
| frontdoor | `tests/cocotb/matrix/ml_ops/matrix_frontdoor_*` | 编码宏仍保留 oracle；只删除无调用者 raw-word helper并替换 `data_path.cc` 26 个发射点。 |
| MobileNet | `tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.cc` | 仅 `EmitSmopa/EmitZeroTiles` 改为助记符。 |

## 3. cocotb 判定与打印保持不变

单指令主要判定：

- post-instruction 状态字必须为 `0x2000 | step_id`：
  `matrix_ml_ops_cocotb_test.py:1965-1981`；
- ELF 导出的期望字必须等于 Python 表：`:1993-1997,2117-2121`；
- ZRF 源不被破坏，ZA 完整 64x64 字节 golden 匹配：`:1999-2016,2089-2110`；
- MOVA seed/destination/sentinel/ZA 检查：`:2134-2228`；
- 正常结束仍由原 runner 在指令后写状态并执行 ebreak。

单指令打印格式仍为：

- outer：`matrix instruction step ... Zada/Pm/Pn/Zn/Zm`；
- inner：`... nreg/rv/za_base/offset/Zn/Zm`；
- MOVA：`... direction/tile/nreg/V/Rs/base_slice/da/addrs`；

对应代码为 `matrix_ml_ops_cocotb_test.py:2027-2069,2146-2161`。

混合序列主要判定：

- 每条 op 写入 expected word/op id/go，并等待 `0x7000 | op_id`：
  `matrix_ml_ops_sequence_cocotb_test.py:2909-2981`；
- trap 校验 `mcause=2`、`mtval=word`、非零 `mepc`、op id 和无副作用：
  `:2918-2951,3081-3100`；
- fflags、ZRF、ZA touched/untouched 结果：`:2976-2981,2994-3053`；
- 正常队列最终状态必须为 `0x6fff0000`：`:2984-2991`。

混合序列打印仍为：
`matrix sequence <id> <name> group=<group> queue=<...>` 和
`queue[i] op_id=<id> <key> word=<word>`，见 `:3056-3080`。

以上两个 Python 文件未修改，SHA256 与基线完全相同，因此判定和打印没有
隐含变化。

## 4. RTL 路径与基线一致性

- cocotb top：`MatrixRvvCoreMiniAxi`；Verilator model 定义在
  `tests/cocotb/BUILD:78-114`，生成 Verilog target 为
  `//hdl/chisel/src/coralnpu:MatrixRvvCoreMiniAxi.sv`。
- Chisel 接入：`hdl/chisel/src/coralnpu/matrix/MatrixCore.scala`；矩阵资源清单在
  `hdl/chisel/src/coralnpu/BUILD:212-245`。
- 矩阵 RTL 主目录：`hdl/verilog/matrix/design`；清单在该目录的 `BUILD:3-59`。
  主要路径包括 `MatrixCoreTop.sv`、`MatrixFrontEnd.sv`、`matrix_backend*.sv`、
  `matrix_command_queue.sv`、`matrix_compute_rs.sv`、`matrix_lsu_rs.sv`、
  `PE_Array*.sv/.v`、`PE_ZA_*`、`P_Register_File.v`、`Z_Register_File.v`、
  `ZA_Array_Ldr.sv` 与 `PE/*.v`。

对 `hdl/verilog/matrix/design` 全目录递归比较：双方均为 116 个文件，差异数 0；
按 `相对路径|文件SHA256` 排序后计算的清单 SHA256 均为：

`718FDD20D6213D790CB4954D146B0E80B01073760651B16E2AD169681233AE6C`

因此本次测试迁移没有改变 RTL 语义。

## 5. SHA256/逐行差异审计

迁移后仍与基线完全相同的关键文件：

| 文件 | SHA256 |
|---|---|
| `tests/cocotb/BUILD` | `3E93CF2E0494B06949093F1F506BEACEE4BA174FC0CB0F7377EAC5370230DEBB` |
| `rules/coco_tb.bzl` | `FC33D1CEE82A14103176461D73959557D328FA81537B3FE7219A3CE88F8E0C1B` |
| `matrix_ml_ops_cocotb_test.py` | `5D1A96DB1C73DF5D9416008266266C95629BEDDAD4A891321822A653708F201A` |
| `matrix_ml_ops_sequence_cocotb_test.py` | `E09AE1C9B4F3F9A814F38F49397D0B4D61BDB81B1AA7572E1431BC43DC1E689B` |
| `matrix_instr_encoding.h` | `0E7C67CACFF91AD045AD02C159BBB4C8819B954A3C1132CF0C5C2FCC08912FDE` |
| `matrix_instr_step_runner.cc` | `DD9F3761C4F4E377F9FF8D30F7BD40AB67BE619367C1C7FA461B8B2258A215A3` |
| `matrix_instr_accum_encoding.h` | `CA3E3CDB34C59D6A63C8873BF6D3935A315CAB55C48EFCACDA13F97061DCC6B4` |
| `matrix_instr_accum_runner.cc` | `FD22087CA59221245101456A087EA5D1EB63496C1E8482A6B1287CA288ABEE12` |
| `matrix_instr_sequence_encoding.h` | `AC880D46E00478E6BA3000054E3928551988E82E2680E97A77106AE8BCEB714F` |
| `matrix_instr_sequence_runner.cc` | `D33B591F7CB07C93B9D4A5AEA9E6E9D71B6F998E30A5EBA0E8E9A589BB9D423E` |
| `MatrixCore.scala` | `5861E8640ED85D9912E55A53B1368C920B922E966C22BF9CA76D8763E1C28223` |
| `MatrixCoreTop.sv` | `BE84220CD2D1D7F4AF21E00F9262EFCA3844C8DFB36E569FEFD3277FC6768024` |
| `MatrixFrontEnd.sv` | `292804C06CD315F30C5A357862A0BCBCE1B662B3D46432DCB32317A3661914CC` |
| `matrix_backend_decode.sv` | `C684E394DE418A23C63AE892A2F86F0F1DC8397FE12595F8F682B34D9F539A66` |

仅发射迁移相关差异：

- `matrix_instr_steps.cc`：仅增加映射头并把两个正常发射宏体换为助记符映射；
  同时将正常宏重命名为 `MATRIX_EMIT_XIM_*`。函数、switch、状态写入和
  ebreak 未动。
- `matrix_instr_sequence_steps.cc`：13 行新增、6 行删除；正常宏体改助记符，
  6 个 illegal case 单独改名为 raw-word 宏，case 编号/顺序不变。
- `matrix_instr_accum_steps.cc`：把原模板 `.word %0` 改为 11 类字段布局的
  助记符发射模板，并以 `funct7` 在编译期选择全部 36 个助记符；36 条基础族
  调用相对只读基线保持同一顺序，runner 与 encoding 文件未改。
- `matrix/ml_ops/BUILD`：仅为两个原 target 各增加同一个头文件，target/filegroup
  名称不变。
- 新文件 `matrix_instr_asm.h` SHA256：
  `1DEF6570B004DE019C621B8CF301D5C34CD3CA16F7641459F1A7A67CE8836415`。
- frontdoor 仅改 `matrix_frontdoor_data_path.cc:42-74` 的 26 个发射表达式并删除
  已无调用者的 `.word` helper；`main()` 的状态字和 ebreak 保持原样。

静态一致性检查结果：

- 单指令使用 56 个正常机器字符号，缺失助记符映射 0；
- 混合序列使用 44 个正常机器字符号，缺失映射 0；
- 将 56 条助记符按当前 `riscv-opc.c` 的 operand spec 与
  `riscv-opc.h` 的 MATCH/MASK 重新编码，失败 0；
- 将 frontdoor 的 26 条助记符重新编码并与迁移前宏计算值逐条比较，失败 0。
- 累加路径解析到 36 个 `funct7 -> 助记符` 分支和 36 个基础描述符；按原编码
  公式重建 36 × 10 = 360 个机器字，再经当前 binutils operand spec、
  MATCH/MASK 逐条重新编码，检查 360/360，失败 0。每族 repeat=0/9 均纳入
  边界复核。
- 当前与只读基线的 36 条基础族调用序列逐项比较，顺序差异 0；step id 为
  1..360，数量 360、唯一值 360。
- 运行 `toolchain/build_scripts/verify_xim_source_contract.py`：
  `SUMMARY: pass=28 fail=0`。其中包含 GAS/objdump 73/73、单步/序列 oracle
  56/56、累加 360/360、frontdoor 26/26、序列正常助记符 44/44，以及 raw
  XIM 机器字精确限制为 6 条故意非法注入；还逐项证明单指令、累加、混合序列、
  frontdoor 与 MobileNet 的非发射控制流相对只读基线没有改变。

## 6. `.word` 清点和剩余项

当前活动正常程序：

- 单指令 `matrix_instr_steps.cc`：正常发射已全部走助记符，正常发射宏均使用
  `MATRIX_EMIT_XIM_*` 名称，文件内不再含 `.word` 或
  `MATRIX_EMIT_WORD*`。
- 混合序列 `matrix_instr_sequence_steps.cc`：44 条正常指令走助记符；仅 6 条
  `ILLEGAL_CUSTOM*` 故障注入保留 raw `.word`，位置为当前文件
  `:149,158,161,164,167,170`。
- 累加压力路径 `matrix_instr_accum_steps.cc`：360 条正常组合全部走助记符；
  文件内不再含 `.word` 或 `MATRIX_EMIT_WORD*`。
- MobileNet 活动源码：`matrix_nn_tflm_kernels.cc:342-351` 已直接使用
  `smopa 0,5,7,2,3` 与 `zero`；同目录 `.bak*` 不是 Bazel src，不参与构建。
- frontdoor：当前 `matrix_frontdoor_data_path.cc:42-74` 的 26 条正常指令均走
  助记符。

因此，当前活动测试/程序中不存在用 raw `.word` 绕过 GAS 的正常 XIM 指令。
唯一保留的是混合序列的 6 条故意非法编码；它们无法用合法助记符表达，必须
保留机器字才能验证 illegal-instruction trap。

`matrix_instr_sequence_runner.cc:44` 的 `.word 0x08000073` 是原工程 mpause
陷阱处理，不是 XIM 自定义矩阵指令；不应因本次迁移删除。

## 7. Bazel 到本地 XIM 工具链的静态闭环

1. `WORKSPACE:154-169` 使用 `new_local_repository` 将
   `@toolchain_coralnpu_v2` 固定到 `toolchain/local/xim`，不再下载官方预编译包。
2. `WORKSPACE:171-174` 注册 CoralNPU V2 普通/semihosting C++ toolchain。
3. `rules/coralnpu_v2.bzl:21-34,52-55` 对 `coralnpu_v2_binary` 自动施加
   `//platforms:coralnpu_v2` transition，所以原 `bazel test` 入口不需要额外
   `--config` 才能选择目标平台。
4. `toolchain/BUILD.bazel:40-70` 将 `@toolchain_coralnpu_v2//:all_files`
   放入真正的 `cc_toolchain`。
5. `toolchain/cc_toolchain_config.bzl:50-54,154-164,374-399` 将编译器工具设为
   `wrappers/gcc`，指定
   `-march=rv32imf_zve32f_zicsr_zifencei_zbb_xim -mabi=ilp32`，并声明
   `compiler="gcc"`。
6. `toolchain/wrappers/driver.sh:16-38` 最终执行
   `external/toolchain_coralnpu_v2/bin/riscv32-unknown-elf-${PROG}`。

这证明配置不会静默回落到原官方 RV32 archive。动态边界是：服务器必须先把
修改版 GNU 工具链安装进 `toolchain/local/xim`。

## 8. Linux 服务器最终验证命令

```sh
cd /path/to/coralnpu-main-toolchain
sh toolchain/build_scripts/coralnpu_v2_toolchain_build.sh

# 工具链、源码契约、五个 Bazel ELF 及全部 matrix cocotb 的一键回归。
# 脚本会把每个 Bazel build/cquery/test 显式绑定到本次构建的修改版 XIM 工具链。
sh toolchain/build_scripts/xim_server_regression.sh

# 如需使用非默认安装目录，必须通过同一脚本传入；它会以
# --override_repository 把 Bazel 绑定到该目录，并在安装完成后生成所需的
# WORKSPACE/BUILD.bazel repository 元数据；不能改用裸 bazel 命令。
TOOLCHAIN_OUT_DIR=/absolute/path/to/xim \
  sh toolchain/build_scripts/xim_server_regression.sh

# 编译迁移后的三个测试 ELF 和 frontdoor ELF
bazel build \
  //tests/cocotb/matrix/ml_ops:matrix_instr_step.elf \
  //tests/cocotb/matrix/ml_ops:matrix_instr_accum.elf \
  //tests/cocotb/matrix/ml_ops:matrix_instr_sequence.elf \
  //tests/cocotb/matrix/ml_ops:matrix_frontdoor_data_path.elf

# 建议用 cquery 获取真实输出路径后，以本地 XIM objdump 检查助记符和机器字
bazel cquery --output=files //tests/cocotb/matrix/ml_ops:matrix_instr_step.elf
bazel cquery --output=files //tests/cocotb/matrix/ml_ops:matrix_instr_accum.elf
bazel cquery --output=files //tests/cocotb/matrix/ml_ops:matrix_instr_sequence.elf
bazel cquery --output=files //tests/cocotb/matrix/ml_ops:matrix_frontdoor_data_path.elf

# 全单指令、360 组合累加、全正常混合序列、frontdoor cocotb
bazel test --test_env=MATRIX_STEP_GROUP=all_matrix \
  //tests/cocotb:matrix_ml_ops_cocotb_test_core_mini_matrix_instr_step_smoke
bazel test \
  //tests/cocotb:matrix_ml_ops_accumulate_cocotb_test_core_mini_matrix_instr_accumulate_sequence_smoke
bazel test --test_env=MATRIX_SEQUENCE_GROUP=all \
  //tests/cocotb:matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke
bazel test \
  //tests/cocotb:matrix_frontdoor_data_path_cocotb_test_core_mini_matrix_frontdoor_data_path_smoke

# 故障注入单独跑，确认保留的 raw words 仍命中 mcause/mtval 判定
bazel test --test_env=MATRIX_SEQUENCE_GROUP=trap_debug \
  --test_env=MATRIX_SEQUENCE_ENABLE_FAULT_CASES=1 \
  //tests/cocotb:matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke
```

最终验收应同时满足：GAS 编译成功；objdump 显示 XIM 助记符且机器字等于原
期望表；单指令/累加/混合序列/frontdoor cocotb 判定与基线一致；非法注入仍
按预期产生 trap。
