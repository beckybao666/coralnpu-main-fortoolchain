# XIM 73 条指令三方基线核对清单（2026-07-13）

## 结论与口径

- 只读参考源：`C:\Users\ghw\Desktop\SME\coral npu集成1.0\指令` 下 3 个 OOXML 文件；`指令编码1.xlsx` 的 Confirm 页有 71 条，当前工程另加 LIM、PSET，共 73 条。
- 硬件源：`hdl/verilog/matrix/design/matrix_backend_decode.sv`。Custom-1 opcode 为 `0x2B`，Custom-2 opcode 为 `0x5B`。
- 工具链源：binutils 的 `include/opcode/riscv-opc.h`、`include/opcode/riscv.h` 与 `opcodes/riscv-opc.c`。
- 表中参数按汇编文本顺序列出；`uN[hi:lo]` 表示 N 位无符号字段。
- `PASS` 表示当前 MATCH/MASK、参数顺序、位宽与 RTL 一致，且字段与固定掩码完整覆盖 32 位、互不重叠。

## 73 条逐项清单

| # | 助记符 | opcode | 功能字段 | MATCH | MASK | 汇编参数顺序与位域 | 结果 |
|---:|---|---:|---:|---:|---:|---|---|
| 1 | `addha` | 0x2B | f7=0x01 | `0x0200002B` | `0xFE003E7F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20] | PASS |
| 2 | `addva` | 0x2B | f7=0x02 | `0x0400002B` | `0xFE003E7F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20] | PASS |
| 3 | `fmopah` | 0x2B | f7=0x03 | `0x0600002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 4 | `fmopas` | 0x2B | f7=0x04 | `0x0800002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 5 | `fmopsh` | 0x2B | f7=0x05 | `0x0A00002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 6 | `fmopss` | 0x2B | f7=0x06 | `0x0C00002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 7 | `fmopa` | 0x2B | f7=0x07 | `0x0E00002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 8 | `fmops` | 0x2B | f7=0x08 | `0x1000002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 9 | `bfmopa` | 0x2B | f7=0x09 | `0x1200002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 10 | `bfmops` | 0x2B | f7=0x0A | `0x1400002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 11 | `smopa` | 0x2B | f7=0x0B | `0x1600002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 12 | `smops` | 0x2B | f7=0x0C | `0x1800002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 13 | `sumopa` | 0x2B | f7=0x0D | `0x1A00002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 14 | `sumops` | 0x2B | f7=0x0E | `0x1C00002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 15 | `umopa` | 0x2B | f7=0x0F | `0x1E00002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 16 | `umops` | 0x2B | f7=0x10 | `0x2000002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 17 | `usmopa` | 0x2B | f7=0x11 | `0x2200002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 18 | `usmops` | 0x2B | f7=0x12 | `0x2400002B` | `0xFE00007F` | zada:u2[8:7], pn:u3[16:14], pm:u3[19:17], zn:u5[24:20], zm:u5[13:9] | PASS |
| 19 | `fdot.2` | 0x2B | f7=0x1D | `0x3A00002B` | `0xFE1811FF` | rv:u2[14:13], off3:u3[11:9], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 20 | `fdot.4` | 0x2B | f7=0x1E | `0x3C00002B` | `0xFF1C11FF` | rv:u2[14:13], off3:u3[11:9], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 21 | `fmla.2s` | 0x2B | f7=0x1F | `0x3E00002B` | `0xFE1011FF` | rv:u2[14:13], off3:u3[11:9], sz:u1[19], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 22 | `fmla.2sh` | 0x2B | f7=0x20 | `0x4000002B` | `0xFE1011FF` | rv:u2[14:13], off3:u3[11:9], sz:u1[19], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 23 | `fmla.4s` | 0x2B | f7=0x21 | `0x4200002B` | `0xFF1411FF` | rv:u2[14:13], off3:u3[11:9], sz:u1[19], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 24 | `fmla.4sh` | 0x2B | f7=0x22 | `0x4400002B` | `0xFF1411FF` | rv:u2[14:13], off3:u3[11:9], sz:u1[19], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 25 | `fmlal.2d` | 0x2B | f7=0x23 | `0x4600002B` | `0xFE1019FF` | rv:u2[14:13], off2:u2[10:9], sz:u1[19], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 26 | `fmlal.4d` | 0x2B | f7=0x24 | `0x4800002B` | `0xFF1419FF` | rv:u2[14:13], off2:u2[10:9], sz:u1[19], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 27 | `sdot.2` | 0x2B | f7=0x25 | `0x4A00002B` | `0xFE1811FF` | rv:u2[14:13], off3:u3[11:9], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 28 | `sdot.4` | 0x2B | f7=0x26 | `0x4C00002B` | `0xFF1C11FF` | rv:u2[14:13], off3:u3[11:9], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 29 | `udot.2` | 0x2B | f7=0x27 | `0x4E00002B` | `0xFE1811FF` | rv:u2[14:13], off3:u3[11:9], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 30 | `udot.4` | 0x2B | f7=0x28 | `0x5000002B` | `0xFF1C11FF` | rv:u2[14:13], off3:u3[11:9], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 31 | `smlal.2` | 0x2B | f7=0x29 | `0x5200002B` | `0xFE1819FF` | rv:u2[14:13], off2:u2[10:9], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 32 | `smlal.4` | 0x2B | f7=0x2A | `0x5400002B` | `0xFF1C19FF` | rv:u2[14:13], off2:u2[10:9], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 33 | `smlall.2` | 0x2B | f7=0x2B | `0x5600002B` | `0xFE100FFF` | rv:u2[14:13], sz:u1[19], o1:u1[12], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 34 | `smlall.4` | 0x2B | f7=0x2C | `0x5800002B` | `0xFF140FFF` | rv:u2[14:13], sz:u1[19], o1:u1[12], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 35 | `umlal.2` | 0x2B | f7=0x2D | `0x5A00002B` | `0xFE1819FF` | rv:u2[14:13], off2:u2[10:9], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 36 | `umlal.4` | 0x2B | f7=0x2E | `0x5C00002B` | `0xFF1C19FF` | rv:u2[14:13], off2:u2[10:9], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 37 | `umlall.2` | 0x2B | f7=0x2F | `0x5E00002B` | `0xFE100FFF` | rv:u2[14:13], sz:u1[19], o1:u1[12], zn4:u4[18:15], zm4:u4[24:21] | PASS |
| 38 | `umlall.4` | 0x2B | f7=0x30 | `0x6000002B` | `0xFF140FFF` | rv:u2[14:13], sz:u1[19], o1:u1[12], zn3:u3[17:15], zm3:u3[23:21] | PASS |
| 39 | `mova.tvs8` | 0x2B | f7=0x13 | `0x2600002B` | `0xFE0401FF` | zd:u5[24:20], pg:u3[17:15], rs:u2[14:13], off4:u4[12:9], v:u1[19] | PASS |
| 40 | `mova.tvs16` | 0x2B | f7=0x14 | `0x2800002B` | `0xFE04117F` | zan1:u1[7], zd:u5[24:20], pg:u3[17:15], rs:u2[14:13], off3:u3[11:9], v:u1[19] | PASS |
| 41 | `mova.tvs32` | 0x2B | f7=0x15 | `0x2A00002B` | `0xFE04187F` | zan2:u2[8:7], zd:u5[24:20], pg:u3[17:15], rs:u2[14:13], off2:u2[10:9], v:u1[19] | PASS |
| 42 | `mova.tvs64` | 0x2B | f7=0x16 | `0x2C00002B` | `0xFE040C7F` | zan3:u3[9:7], zd:u5[24:20], pg:u3[17:15], rs:u2[14:13], o1:u1[12], v:u1[19] | PASS |
| 43 | `mova.tvs128` | 0x2B | f7=0x17 | `0x2E00002B` | `0xFE04187F` | zan4:u4[10:7], zd:u5[24:20], pg:u3[17:15], rs:u2[14:13], v:u1[19] | PASS |
| 44 | `mova.vts8` | 0x2B | f7=0x18 | `0x3000002B` | `0xFE0401FF` | zn:u5[24:20], pg:u3[17:15], rs:u2[14:13], off4:u4[12:9], v:u1[19] | PASS |
| 45 | `mova.vts16` | 0x2B | f7=0x19 | `0x3200002B` | `0xFE04117F` | zad1:u1[7], zn:u5[24:20], pg:u3[17:15], rs:u2[14:13], off3:u3[11:9], v:u1[19] | PASS |
| 46 | `mova.vts32` | 0x2B | f7=0x1A | `0x3400002B` | `0xFE04187F` | zad2:u2[8:7], zn:u5[24:20], pg:u3[17:15], rs:u2[14:13], off2:u2[10:9], v:u1[19] | PASS |
| 47 | `mova.vts64` | 0x2B | f7=0x1B | `0x3600002B` | `0xFE040C7F` | zad3:u3[9:7], zn:u5[24:20], pg:u3[17:15], rs:u2[14:13], o1:u1[12], v:u1[19] | PASS |
| 48 | `mova.vts128` | 0x2B | f7=0x1C | `0x3800002B` | `0xFE04187F` | zad4:u4[10:7], zn:u5[24:20], pg:u3[17:15], rs:u2[14:13], v:u1[19] | PASS |
| 49 | `mova.tvr8` | 0x2B | f7=0x31 | `0x6200002B` | `0xFF8799FF` | zd3:u3[22:20], rs:u2[14:13], off2:u2[10:9], v:u1[19] | PASS |
| 50 | `mova.tvr16` | 0x2B | f7=0x32 | `0x6400002B` | `0xFF878F7F` | zd3:u3[22:20], rs:u2[14:13], o1:u1[12], zan1:u1[7], v:u1[19] | PASS |
| 51 | `mova.tvr32` | 0x2B | f7=0x33 | `0x6600002B` | `0xFF879E7F` | zd3:u3[22:20], rs:u2[14:13], zan2:u2[8:7], v:u1[19] | PASS |
| 52 | `mova.tvr64` | 0x2B | f7=0x34 | `0x6800002B` | `0xFF879C7F` | zd3:u3[22:20], rs:u2[14:13], zan3:u3[9:7], v:u1[19] | PASS |
| 53 | `mova.vtr8` | 0x2B | f7=0x35 | `0x6A00002B` | `0xFFF419FF` | zn3:u3[17:15], rs:u2[14:13], off2:u2[10:9], v:u1[19] | PASS |
| 54 | `mova.vtr16` | 0x2B | f7=0x36 | `0x6C00002B` | `0xFFF40F7F` | zn3:u3[17:15], rs:u2[14:13], o1:u1[12], zad1:u1[7], v:u1[19] | PASS |
| 55 | `mova.vtr32` | 0x2B | f7=0x37 | `0x6E00002B` | `0xFFF41E7F` | zn3:u3[17:15], rs:u2[14:13], zad2:u2[8:7], v:u1[19] | PASS |
| 56 | `mova.vtr64` | 0x2B | f7=0x38 | `0x7000002B` | `0xFFF41C7F` | zn3:u3[17:15], rs:u2[14:13], zad3:u3[9:7], v:u1[19] | PASS |
| 57 | `mova.av` | 0x2B | f7=0x39 | `0x7200002B` | `0xFF8F91FF` | zd3:u3[22:20], rv:u2[14:13], off3:u3[11:9] | PASS |
| 58 | `mova.va` | 0x2B | f7=0x3A | `0x7400002B` | `0xFFFC11FF` | zn3:u3[17:15], rv:u2[14:13], off3:u3[11:9] | PASS |
| 59 | `ld1b` | 0x5B | f5=0x01 | `0x0800005B` | `0xF800007F` | rn:u5[11:7], rm:u5[26:22], slice4:u4[21:18], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 60 | `ld1d` | 0x5B | f5=0x02 | `0x1000005B` | `0xF800007F` | zat3:u3[21:19], rn:u5[11:7], rm:u5[26:22], slice1:u1[18], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 61 | `ld1h` | 0x5B | f5=0x03 | `0x1800005B` | `0xF800007F` | zat1:u1[21], rn:u5[11:7], rm:u5[26:22], slice3:u3[20:18], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 62 | `ld1q` | 0x5B | f5=0x04 | `0x2000005B` | `0xF800007F` | zat4:u4[21:18], rn:u5[11:7], rm:u5[26:22], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 63 | `ld1w` | 0x5B | f5=0x05 | `0x2800005B` | `0xF800007F` | zat2:u2[21:20], rn:u5[11:7], rm:u5[26:22], slice2:u2[19:18], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 64 | `ldr` | 0x5B | f5=0x06 | `0x3000005B` | `0xF803907F` | rn:u5[11:7], rm:u5[26:22], slice4:u4[21:18], rs:u2[14:13] | PASS |
| 65 | `st1b` | 0x5B | f5=0x07 | `0x3800005B` | `0xF800007F` | rn:u5[11:7], rm:u5[26:22], slice4:u4[21:18], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 66 | `st1d` | 0x5B | f5=0x08 | `0x4000005B` | `0xF800007F` | zat3:u3[21:19], rn:u5[11:7], rm:u5[26:22], slice1:u1[18], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 67 | `st1h` | 0x5B | f5=0x09 | `0x4800005B` | `0xF800007F` | zat1:u1[21], rn:u5[11:7], rm:u5[26:22], slice3:u3[20:18], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 68 | `st1q` | 0x5B | f5=0x0A | `0x5000005B` | `0xF800007F` | zat4:u4[21:18], rn:u5[11:7], rm:u5[26:22], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 69 | `st1w` | 0x5B | f5=0x0B | `0x5800005B` | `0xF800007F` | zat2:u2[21:20], rn:u5[11:7], rm:u5[26:22], slice2:u2[19:18], pg:u3[17:15], rs:u2[14:13], vl:u1[12] | PASS |
| 70 | `str` | 0x5B | f5=0x0C | `0x6000005B` | `0xF803907F` | rn:u5[11:7], rm:u5[26:22], slice4:u4[21:18], rs:u2[14:13] | PASS |
| 71 | `lim` | 0x2B | f7=0x3C | `0x7800002B` | `0xFE00007F` | rd:u5[11:7], imm12:u12[24:13], hi:u1[12] | PASS |
| 72 | `zero` | 0x2B | f7=0x3B | `0x7600002B` | `0xFFFFFFFF` | — | PASS |
| 73 | `pset` | 0x5B | f7=0x3D | `0x7A00005B` | `0xFFFE1C7F` | pd:u3[9:7], pattern:u4[16:13] | PASS |

## 重点复核

- ZERO：RTL 使用 Custom-1 `0x2B`、funct7 `0x3B`，精确机器码 `0x7600002B`；工具链一致。旧的 `0x7600005B` 已不是当前硬件编码。
- LIM：RTL 为 `imm12=i_inst[24:13]`、`hi=i_inst[12]`、`rd=i_inst[11:7]`，Custom-1 opcode `0x2B`；汇编顺序为 `lim rd,imm12,hi`。
- PSET：RTL 为 `pattern=i_inst[16:13]`、`pd=i_inst[9:7]`，funct7 `0x3D`、Custom-2 opcode `0x5B`；汇编顺序为 `pset pd,pattern`。
- LDR/STR：汇编顺序为 `rn,rm,slice4,rs`，位域分别是 `[11:7]`、`[26:22]`、`[21:18]`、`[14:13]`；固定保留位由 `MASK=0xF803907F` 约束。
- `fmlal.4d`：四向量字段为 `zn3=[17:15]`、`zm3=[23:21]`，不是 n4/m4。
- `mova.vtr64`：目标 tile 字段为 `zad3=[9:7]`；工具链掩码为 `0xFFF41C7F`，不是会固定 bit9 的 `0xFFF41E7F`。
- 参考表冲突按 RTL 解决：Detail 页少数 4V 行仍写 n4/m4；`mova.vtr64` 目标字段仍有 zad2 旧字样；当前清单采用 RTL 的 n3/m3 与 zad3。

## 可执行静态验证结果

运行 `toolchain/build_scripts/verify_xim_source_contract.py`（只读参考基线指向 `coral npu集成1.0\coralnpu-main-forfpga`）结果为：

- binutils opcode 数量/顺序：73/73。
- 73 条字段、固定掩码：完整覆盖、无重叠。
- `xim.s` → 编码 → `xim.d` objdump 预期：73/73。
- 现有单步/序列机器码 oracle：56/56。
- 累加测试编码重建：360/360。
- frontdoor 编码：26/26。
- 汇总：`pass=23 fail=0`。

本轮未在 Windows 上编译整套 binutils/GCC；按项目约定，最终原生构建与 DejaGNU 运行留待 Linux 服务器。
