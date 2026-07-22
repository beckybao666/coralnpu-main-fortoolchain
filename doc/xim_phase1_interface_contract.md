# CoralNPU XIM 第一阶段工具链接口约定

更新时间：2026-07-13

本文件冻结本轮 GNU binutils/GCC 与 CoralNPU 矩阵核之间的接口，防止 RTL、
GAS、objdump、GCC builtin 和 Bazel 再次分别漂移。

## 1. 固定编码

| 指令 | funct7 | opcode | MATCH | MASK |
|---|---:|---:|---:|---:|
| `zero` | `0x3b` | `0x2b` | `0x7600002b` | `0xffffffff` |
| `lim` | `0x3c` | `0x2b` | `0x7800002b` | `0xfe00007f` |
| `pset` | `0x3d` | `0x5b` | `0x7a00005b` | `0xfffe1c7f` |

`lim` 保留现有命名，不改成新的公开助记符。其新字段为：

- `imm12 = inst[24:13]`
- `hi = inst[12]`
- `rd = inst[11:7]`，表示矩阵本地 `MSRF[rd]`

`pset` 字段为：

- `pattern = inst[16:13]`
- `pd = inst[9:7]`，表示矩阵本地 `PRF[pd]`

## 2. 汇编操作数策略

第一阶段保留现有助记符名称，但所有矩阵资源选择字段均使用显式数字，不再借用
RISC-V GPR/FPR 名称。例如：

```asm
smopa 0, 1, 2, 3, 4
lim   1, 0x015, 1
pset  3, 2
zero
```

这些数字表示指令中的原始编码字段值。对于 `Xpn4/Xpm4/Xpn3/Xpm3` 等
2V/4V 窄字段，本轮不自动执行除 2/除 4 映射；硬件按既有规则在译码时补低位。
这样能够保持当前 72 条指令及 cocotb 样例的机器码不变。

GAS 必须按字段宽度拒绝越界值，objdump 必须打印相同的数字字段值，从而保证
assemble/disassemble round-trip 不改变机器码。

## 3. GCC builtin 策略

- 所有矩阵资源选择参数必须是编译期常量。
- 所有仅修改 ZA/ZRF/PRF/MSRF 的 builtin 返回 `void`。
- 机器描述使用 `const_int_operand` 和对应范围检查，不使用 `r`/`f` 约束承载
  矩阵资源索引。
- 第一阶段使用保守的 `unspec_volatile` 矩阵状态副作用模型。
- 矩阵访存指令增加保守内存副作用，禁止普通 C 内存访问跨越它们重排。

该策略优先保证机器码与程序语义正确。只有未来需要 GCC 自动分配矩阵寄存器时，
才引入独立 hard register、register class、machine mode 和 ABI。

## 4. Bazel 与服务器产物约定

修改版源代码位于：

`toolchain/build_scripts/riscv-gnu-toolchain`

Linux 服务器构建产物固定安装到工程目录下的 `toolchain/local/xim`。Bazel 通过
`@toolchain_coralnpu_v2` 使用该本地产物，
不再下载官方预编译工具链；编译架构必须包含：

`rv32imf_zve32f_zicsr_zifencei_zbb_xim / ilp32`

服务器验收必须覆盖：GAS 编码、objdump 反汇编、GCC builtin、Bazel 实际命令、
ELF 机器码和 CoralNPU cocotb 执行。

默认构建和一键前门回归命令分别为：

```sh
sh toolchain/build_scripts/coralnpu_v2_toolchain_build.sh
sh toolchain/build_scripts/xim_server_regression.sh
```
