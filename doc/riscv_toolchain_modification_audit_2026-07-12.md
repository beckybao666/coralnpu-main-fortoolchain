# CoralNPU 自定义矩阵指令 RISC-V 工具链改造审计

审计日期：2026-07-12

> **2026-07-13 更正/状态说明：** 本文以下内容是改造前的历史审计快照，
> 其中“硬件 ZERO/MLIM/PSET 与工具链不一致”“MLIM 位于 Custom-2”等判断
> 已被当前 RTL 和用户确认废止。当前有效契约是：ZERO=`0x7600002B`，
> LIM 使用 Custom-1 opcode `0x2B` 且编码为
> `imm12[24:13] + hi[12] + rd[11:7]`，PSET 使用 Custom-2 opcode `0x5B`。
> 73 条工具链实现、测试迁移和最新验证结果以
> `doc/xim_phase1_interface_contract.md`、
> `doc/xim_test_migration_audit_2026-07-13.md` 及 `.codex/PROJECT_MEMORY.md`
> 为准；不要把本文的阻塞项当作当前状态。

## 1. 结论先行

当前改造已经完成了较大规模的“指令描述与编译器后端骨架”：binutils 和
GCC 各覆盖 72 条 XIM 指令入口，项目中 56 条计算/MOVA 样例机器码与
binutils 的 MATCH/MASK 定义 56/56 一致。

但它尚不是可直接替换 CoralNPU 现有工具链的端到端产品。核心阻塞包括：

1. 当前硬件的 ZERO、MLIM、PSET 与工具链不一致或缺失。
2. GCC 把矩阵本地 ZA/P/Z/MSRF 状态错误地建模成普通 GPR/FPR 数据流。
3. 工程实际 Bazel 工具链没有启用 `_xim`，仍下载官方预编译包。
4. 全部矩阵程序仍通过 `.word` 绕过新汇编器/builtin。
5. 没有 GAS、objdump、GCC builtin 的 XIM 回归测试，也没有可复核的成功
   RV32 工具链构建产物。

因此，当前成熟度应评价为：**编码与汇编器骨架进展明显，GCC 接口仍是早期
原型，项目集成与端到端闭环尚未完成。**

## 2. 审计范围与原版基线

### 2.1 路径

- 工程：`D:\coralnpu_work\coralnpu-main-toolchain`
- 修改版：`D:\coralnpu_work\coralnpu-main-toolchain\riscv-gnu-toolchain.zip\riscv-gnu-toolchain`
- 原版：`D:\coralnpu_work\coralnpu-main-toolchain\riscv-gnu-toolchain.zip\xxx_ori`
- 只读参考：`C:\Users\ghw\Desktop\SME\coral npu集成1.0`

### 2.2 原版来源

- 顶层官方仓库：`https://github.com/riscv-collab/riscv-gnu-toolchain.git`
- 顶层提交：`cfe9d78f8dc8dffc8ce371c46978b257ef2a5c35`
- 标签：`2025.08.29`（同提交也有 `2025.09.14`）
- binutils：`2bc7af1ff7732451b6a7b09462a815c3284f9613`
- GCC：`1b306039ac49f8ad91ca71d3de3150a3c9fa792a`
- GDB：`800169229d1c69a6d9ad4a6f7b7481aca75eeefb`
- newlib：`26f7004bf73c421c3fd5e5a6ccf470d05337b435`

修改版顶层 HEAD 为 `bd685f649cac43536422eb5a31b1c36a0bf4f2f6`，父提交
正是上述原版基线。该顶层提交只删除了 dejagnu 子模块配置；XIM 核心改动
没有成为 binutils/GCC 子模块提交，而是留在两个子模块的工作树中。

下载说明：官方顶层及大部分子模块通过网络获取；binutils/GDB 因本机 GitHub
凭据策略使用已有本地 Git 对象库检出相同固定提交。DejaGNU 官方 Git TLS
失败，源码内容来自官方 gitweb 的提交 `98d75813...` 快照。Windows 的
大小写不敏感文件系统会让 `linux-headers` 中仅大小写不同的文件显示为修改，
所以不要把 Windows `git status` 的这组冲突误判为用户改造。

## 3. 参考 ISA 与当前硬件

参考 XLSX 给出 SME/SME2 行为及自定义命名。简表的正式方向是：

- 浮点外积：`XMATAS/XMATSS`、`XMATAH/XMATSH`、`XMAWAF/XMAWSF`、
  `XMAWAB/XMAWSB`，另规划 FP8 `XMAWAE/XMAWSE`。
- 定点外积：`XMAIAS/XMAISS`、`XMAIAU/XMAISU`、
  `XMAIASU/XMAISSU`、`XMAIAUS/XMAISUS`。
- 多向量内积：`XVDTAF`、`XVMLAF`、`XVMLAH`、定点 DOT/MLAL 系列。
- 访存与搬移：`XLD1*`、`XST1*`、`XMOVT/XMOTV` 及四寄存器变体。
- 辅助：`XZEROT`。

当前 RTL 采用：

- Custom-1 `0b0101011`：funct7 `0x01..0x3A`，承载 58 条计算/MOVA。
- Custom-2 `0b1011011`：funct5 `0x01..0x0C`，承载 12 条 LD/ST/LDR/STR。
- Custom-2 funct5 `0x0E`：ZERO，当前无参数全清 ZA，机器码
  `0x7600005B`。
- Custom-2 funct5 `0x0F`：根据字段区分 MLIM 与 PSET；MLIM 使用 imm12 +
  hi 选择，PSET 使用 4-bit pattern。

## 4. 修改清单

### 4.1 binutils

直接对比 `xxx_ori` 后，关键增量为：

| 文件 | 增加 | 删除 | 作用 |
|---|---:|---:|---|
| `include/opcode/riscv-opc.h` | 216 | 0 | 72 条 MATCH/MASK 与 DECLARE_INSN |
| `include/opcode/riscv.h` | 137 | 0 | XIM 位域、mask、encode 宏和指令类 |
| `gas/config/tc-riscv.c` | 491 | 0 | 操作数位占用校验与 GAS 编码 |
| `opcodes/riscv-opc.c` | 78 | 0 | 72 条助记符表项 |
| `opcodes/riscv-dis.c` | 267 | 1 | objdump 操作数打印 |
| `bfd/elfxx-riscv.c` | 5 | 0 | `_xim` arch 属性和指令类支持 |

覆盖分组：18 条 ADD/外积、20 条多向量计算、20 条 MOVA、12 条访存、
ZERO 和旧 LIM，共 72 条。

优点：

- `_xim` 已进入 BFD 扩展表和指令类判断。
- 计算/MOVA 主编码与当前 cocotb 样例一致。
- GAS 与 objdump 两端都有相应操作数字段处理，不只是添加 opcode 常量。

问题：

- `MATCH_ZERO=0x7600002B`，当前硬件/测试是 `0x7600005B`。
- `MATCH_LIM=0x7800002B` 且只描述旧 5-bit immediate；当前硬件是 Custom-2
  的 MLIM，使用 imm12 + hi，并增加了 PSET。
- 汇编语法把 ZA/P/Z/MSRF 字段借用普通 GPR/FPR 名称；2/3-bit 字段仍先
  接受任意 x0..x31/f0..f31，再由 encode 宏截断，缺少领域寄存器和严格范围
  校验。
- `tc-riscv.c` 和 `riscv-dis.c` 中有大量历史注释分支、缩进/尾随空格；
  `git diff --check` 不能通过，后续维护风险高。
- `gas/testsuite/gas/riscv` 没有任何 XIM 正向、反汇编或非法操作数测试。

### 4.2 GCC

修改文件包括 `riscv-common.cc`、`riscv-builtins.cc`、`riscv.h`、
`riscv.md`、`riscv.opt` 等，并新增未跟踪文件：

- `gcc/config/riscv/riscv-xim.def`：72 个 `__builtin_riscv_*` 描述。
- `gcc/config/riscv/riscv-xim.md`：72 个对应 pattern/iterator。

已完成的接线：

- `_xim` 进入架构版本、implied extension 与扩展 flag 表。
- `riscv.md` include 新机器描述，type 属性加入 `xim`。
- builtin 参数类型扩展到 7 个参数，并加入 FP16/BF16 类型。
- builtin 可用条件限制为 `TARGET_XIM && !TARGET_64BIT`，与 CoralNPU 的
  RV32 方向一致。

关键语义问题：

- 外积 pattern 把 ZA 目的字段声明成普通 `=r`/`=f` 输出，输入也使用
  `r`/`f`。但硬件不会把 ZA 结果写回 SCore 标量 GPR/FPR。
- C 调用传入的是数值，GCC register allocator 选择的是承载这些数值的物理
  GPR/FPR；汇编器编码的却是该物理寄存器号。硬件再把同一位域解释为矩阵
  本地 P/Z/ZA 索引，二者语义不等价。
- LD/ST pattern 没有 `(mem ...)` 数据依赖，也没有能约束普通内存重排的
  明确 memory side-effect 模型，仅靠 `unspec_volatile` 不足以表达完整访存
  语义。
- `__riscv_xim` 预处理宏代码仍被注释，缺少公开 intrinsic header 和 API
  文档。
- `gcc/testsuite/gcc.target/riscv` 没有 XIM 编译/scan-assembler/错误诊断测试。

结论：GCC 已能“注册 builtin 和生成某种 asm 模板”，但数据流/副作用模型
没有匹配矩阵硬件，不能据此认定 C intrinsic 已可正确使用。

## 5. 编码一致性结果

审计脚本从 `matrix_instr_encoding.h` 读取 56 条实际 cocotb 样例机器码，
映射到 binutils 的 MATCH/MASK 后逐条执行：

```text
checked=56 pass=56 fail=0
```

这证明 SMOPA/SMOPS、浮点外积、DOT/MLAL 和 20 条 MOVA 样例的固定功能码
与 binutils 骨架一致，是当前改造最扎实的一部分。

但前门辅助编码明确不一致：

| 指令 | 当前硬件/测试 | 当前 binutils | 结果 |
|---|---|---|---|
| ZERO/XZEROT | `0x7600005B` | `0x7600002B` | opcode 错误 |
| MLIM | Custom-2、imm12+hi | Custom-1、旧 5-bit immediate | 格式过期 |
| PSET | Custom-2 funct5 `0x0F` 分支 | 无 | 缺失 |

## 6. 工程与测试现状

工程本身是 RV32：wrapper 使用 `riscv32-unknown-elf`，Bazel 默认
`-march=rv32imf_zve32f_zicsr_zifencei_zbb -mabi=ilp32`。

当前 `WORKSPACE` 仍下载
`toolchain_kelvin_v2-2025-09-11.tar.gz`，并使用固定 SHA256；它没有指向本目录
修改版工具链。官方构建脚本也仍使用 `rv32im_zve32x_zicsr`，没有 `_xim`。

现有软件测试通过宏或内联汇编直接发射 `.word`。例如 SMOPA 使用
`0x162F462B`，ZERO 使用 `0x7600005B`。因此这些测试能验证硬件机器码执行，
却没有验证新 GAS 助记符或 GCC builtin。

现有日志证据：

- 单指令 smoke：PASS。
- MobileNet boot：PASS。
- MobileNet layer0 tile：PASS。
- MobileNet layer0 full：PASS。
- 较早的 sequence smoke：FAIL，失败点是 FMOPAS FP32 无效操作 fflags，
  observed `0x0`、expected `0x10`。这是硬件/异常行为覆盖问题，不是工具链
  编译闭环证据。

修改版根目录只留下 configure 记录：

```text
--prefix=.../rv32_out --with-arch=rv64gcv_xim --with-abi=lp64d --disable-multilib
```

该 arch/ABI 与 CoralNPU RV32/ILP32 不一致，也没有 `rv32_out`、build 目录或
可执行编译器留在源码树中。本机没有可用 WSL distro、Docker 或本地 GCC，
所以本次无法在 Windows 现场重建 Linux 工具链；这不改变上述静态和编码
交叉检查结论，但意味着“成功构建”仍需在 Linux/容器中补证。

## 7. 版本控制与可复现性风险

- binutils/GCC 的改动未提交到各自子模块；顶层 gitlink 仍指向官方原版提交。
- `riscv-xim.def` 和 `riscv-xim.md` 是 GCC 未跟踪文件。
- 只 clone 修改版顶层 HEAD 不会得到这些 XIM 改造。
- 修改版归档中很多未初始化子模块目录为空，不能代替 `--recursive` 的完整
  可复现源码。

在继续功能开发前，应先把改动整理成可重放 patch/分支，固定顶层 gitlink，
并把生成/测试命令纳入仓库。

## 8. 建议路线与验收门禁

### 阶段 A：冻结 ISA

建立单一机器可读规范，至少包含：正式助记符、别名、opcode、funct、mask、
每个位域宽度/范围、操作数类别、读写矩阵状态、普通内存副作用、异常和延迟。
由此生成或检查 RTL、cocotb、binutils 与 intrinsic header，避免四份手写表漂移。

### 阶段 B：先闭环 binutils

1. 修复 ZERO、用 MLIM 替代旧 LIM、加入 PSET。
2. 决定正式 X 前缀助记符，必要时保留 SME 名称作为 alias。
3. 为 ZA/P/Z/MSRF 使用专用名字或显式数字索引，不再借普通 GPR/FPR 且静默
   截断。
4. 每条指令加入 GAS assemble + objdump round-trip；每种窄位域加入越界
   negative test。
5. 以 73 条当前硬件指令全覆盖为门禁。

### 阶段 C：重做 GCC/intrinsic 语义

优先交付公开 header 和明确的 intrinsic。ZA-only 指令应是 `void` 并建模
矩阵状态副作用；tile-to-vector、vector-to-tile 与 LD/ST 必须按真实可观察
状态建模。若现阶段编译器无法认识矩阵寄存器文件，建议 intrinsic 先展开成
受约束的 `asm volatile`/常量编码 helper，而不是伪装成普通 GPR/FPR 运算。

### 阶段 D：项目接入

1. 在 Linux/容器中构建
   `rv32imf_zve32f_zicsr_zifencei_zbb_xim / ilp32` 工具链。
2. 记录 build commit、命令、日志与二进制 SHA256。
3. 更新 `WORKSPACE` URL/SHA、Bazel `-march` 和工具链打包名。
4. 先把一条 SMOPA + ZERO + MLIM + LD1B + MOVA + ST1W 前门测试从
   `.word` 改为助记符/intrinsic，保留机器码断言。

### 阶段 E：最终验收

一次 CI 流水线必须证明：

```text
C/C++ intrinsic 或 .S
  -> 修改版 GCC/GAS
  -> ELF
  -> objdump 助记符与字段正确
  -> 抽取机器码与 ISA 表逐条一致
  -> CoralNPU cocotb 执行并通过结果/副作用检查
```

在该门禁完成前，不应把当前工具链标记为“可直接编译并运行自定义矩阵指令”。
