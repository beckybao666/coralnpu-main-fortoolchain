# Matrix PE Integration Audit

本报告按 `doc/matrix_pe_integration_scheme.md` 审阅当前 `coralnpu-main` 矩阵核集成代码。
用户约束：不修改 `MY PE`、`寄存器设计` 以及已集成的 PE 用户源；Custom-2 SME LD1/ST1/LDR/STR/LOAD/STORE 均搬运 ZA，不走 ZRF；MSRF debug 口暂不接入；PE 内部保留端口未连接警告忽略。

## 审阅文件树

```text
C:\Users\admin\Desktop\coral npu集成_antigravity_cs
├── doc
│   └── matrix_pe_integration_scheme.md
└── coralnpu-main
    ├── hdl
    │   ├── chisel
    │   │   └── src
    │   │       └── coralnpu
    │   │           ├── Parameters.scala
    │   │           ├── RetirementBuffer.scala
    │   │           ├── matrix
    │   │           │   └── MatrixCore.scala
    │   │           └── scalar
    │   │               ├── Csr.scala
    │   │               ├── Decode.scala
    │   │               ├── FaultManager.scala
    │   │               └── SCore.scala
    │   └── verilog
    │       └── matrix
    │           └── design
    │               ├── BUILD
    │               ├── MatrixCoreTop.sv
    │               ├── MatrixFrontEnd.sv
    │               ├── P_Register_File.v
    │               ├── PE_Array.sv
    │               ├── PE_Array_Control.v
    │               ├── PE_Node.v
    │               ├── PE_ZA_Array.sv
    │               ├── PE_ZA_RegFile.v
    │               ├── Z_Register_File.v
    │               ├── ZA_Array_Ldr.sv
    │               ├── matrix_backend.sv
    │               ├── matrix_backend_arb.sv
    │               ├── matrix_backend_compute_unit.sv
    │               ├── matrix_backend_decode.sv
    │               ├── matrix_backend_dispatch.sv
    │               ├── matrix_backend_lsu_remap.sv
    │               ├── matrix_backend_msrf.sv
    │               ├── matrix_backend_prf.sv
    │               ├── matrix_backend_retire.sv
    │               ├── matrix_backend_rob.sv
    │               ├── matrix_backend_zrf.sv
    │               ├── matrix_command_queue.sv
    │               ├── matrix_compute_rs.sv
    │               ├── matrix_lsu_rs.sv
    │               └── PE
    │                   ├── C1_BFUnpack.v
    │                   ├── C1_Booth_12x12.v
    │                   ├── C1_Booth_4x4.v
    │                   ├── C1_Booth_8x8.v
    │                   ├── C1_Booth_ALL.v
    │                   ├── C1_Booth_pp.v
    │                   ├── C1_CSLA.v
    │                   ├── C1_Compress_3to2.v
    │                   ├── C1_Compress_4to2.v
    │                   ├── C1_ExceptionHandling.v
    │                   ├── C1_FPConvertNaN.v
    │                   ├── C1_FPDefaultNaN.v
    │                   ├── C1_FPInfinity.v
    │                   ├── C1_FPMultiplyComb.v
    │                   ├── C1_FPProcessNaN.v
    │                   ├── C1_FPProcessNaNs.v
    │                   ├── C1_FPUnpackAll.v
    │                   ├── C1_FPUnpackBase.v
    │                   ├── C1_FPZero.v
    │                   ├── C1_Ks48add.v
    │                   ├── C1_Mult_ALL.v
    │                   ├── C2_FPInfinity.v
    │                   ├── C2_FPZero.v
    │                   ├── C2_Gen_FuseAdd.v
    │                   ├── C2_LZC.v
    │                   ├── C2_NormalizeReal.v
    │                   ├── C2_Round.v
    │                   ├── C3_BFUnpack.v
    │                   ├── C3_CLA_4.v
    │                   ├── C3_CLA_48.v
    │                   ├── C3_CLA_72.v
    │                   ├── C3_ExceptionHandling.v
    │                   ├── C3_FPADDComb.v
    │                   ├── C3_FPAddition.v
    │                   ├── C3_FPDefaultNaN.v
    │                   ├── C3_FPInfinity.v
    │                   ├── C3_FPProcessNaN.v
    │                   ├── C3_FPProcessNaNs.v
    │                   ├── C3_FPUnpackAll.v
    │                   ├── C3_FPUnpackBase.v
    │                   ├── C3_FPZero.v
    │                   ├── C4_BFRound.v
    │                   ├── C4_CarryDetector.v
    │                   ├── C4_FPInfinity.v
    │                   ├── C4_FPMaxNormal.v
    │                   ├── C4_FPNaN.v
    │                   ├── C4_FPRoundBase.v
    │                   ├── C4_FPZero.v
    │                   ├── C4_Gen_OuterSign.v
    │                   ├── C4_LZC.v
    │                   ├── C4_Normal_Result.v
    │                   ├── C4_NormalizeReal.v
    │                   ├── C4_Round.v
    │                   ├── C5_BFUnpack.v
    │                   ├── C5_CLA_4.v
    │                   ├── C5_CLA_48.v
    │                   ├── C5_CLA_72.v
    │                   ├── C5_ExceptionHandling.v
    │                   ├── C5_FPADDComb.v
    │                   ├── C5_FPAddition.v
    │                   ├── C5_FPDefaultNaN.v
    │                   ├── C5_FPInfinity.v
    │                   ├── C5_FPProcessNaN.v
    │                   ├── C5_FPProcessNaNs.v
    │                   ├── C5_FPUnpackAll.v
    │                   ├── C5_FPUnpackBase.v
    │                   ├── C5_FPZero.v
    │                   ├── C6_BFRound.v
    │                   ├── C6_CarryDetector.v
    │                   ├── C6_FPInfinity.v
    │                   ├── C6_FPMaxNormal.v
    │                   ├── C6_FPNaN.v
    │                   ├── C6_FPRoundBase.v
    │                   ├── C6_FPZero.v
    │                   ├── C6_LZC.v
    │                   ├── C6_Normal_Result.v
    │                   ├── C6_NormalizeReal.v
    │                   ├── C6_Round.v
    │                   ├── Int16Addition.v
    │                   ├── IntAddAarry.v
    │                   ├── IntAddition.v
    │                   ├── IntSubtraction.v
    │                   ├── Macro_Definition.v
    │                   ├── PE.v
    │                   ├── Pipline_0.v
    │                   ├── Pipline_1.v
    │                   ├── Pipline_2.v
    │                   ├── Pipline_3.v
    │                   ├── Pipline_4.v
    │                   ├── Pipline_5.v
    │                   └── Pipline_6.v
    └── scratch
        └── matrix_xvlog_files.f
```

## 比对结论

1. 顶层接线符合方案：`MatrixCoreTop.sv` 只暴露指令握手、CSR `frm/vstart`、256-bit LSU 边界、ROB/trap/fflags 边界；没有 `i_rs1_data/i_rs2_data/i_frs_data` 等 SCore 标量数据输入。
2. Chisel 垫片符合方案：`MatrixCore.scala` 的 `MatrixCoreShim` 连接 `i_lsu_last`，并把旧 `rd` 标量写回口绑为无效；`SCore.scala` 未把 MatrixCore 标量结果接入 SCore XRF 写回仲裁。
3. MSRF 符合方案：`matrix_backend_msrf.sv` 是矩阵核本地 32 x 32-bit 标量寄存器，`lim` 在 retire 写 MSRF，读口有 retire-to-read bypass；debug 口按用户要求暂不接入。
4. `i_vector_num` 已统一：`00=无效/0V`，`01=1V`，`10=2V`，`11=4V`。`ZA_Array_Ldr.sv`、`matrix_backend_decode.sv`、`matrix_backend_dispatch.sv`、`matrix_backend_lsu_remap.sv`、`matrix_backend_retire.sv` 规则一致。
5. Custom-2 SME LD1/ST1/LDR/STR/LOAD/STORE 当前按用户最新约束全部走 ZA：load 多拍拼成 2048-bit 后写 ZA，store 先读 ZA 后拆成 256-bit beat 写 DBus；正常完成只向 ROB done，不写 ZRF。
6. `i_lsu_last` 已按设计进入真实完成路径：`SCore.scala` 用保存的 `mem_req_last` 形成 `matrix.lsu_last`，`MatrixCoreTop.sv`/`matrix_backend.sv` 传入 `matrix_backend_lsu_remap.sv`，remap 以 `i_mem_last` 判断 load 拼接结束。
7. ZA 多向量切片别名处理符合用户解释：decode 仍生成 `uop_bias_slice=32/16`；`matrix_backend_compute_unit.sv` 在 `uop_bias_slice != 0` 时强制 `ldr_tile_type=ZA.B`，避免 S/D/Q 低位截断别名。
8. mode 切换保护已实现：`matrix_backend_arb.sv` 用 `za_mode_q/za_mode_guard_q` 把 `o_compute_or_ldr_mode` 寄存，并在切换周期和后一周期禁止 `o_za_wr_en/o_za_rd_en`。
9. SME ZERO 已实现：`matrix_backend_decode.sv` 将无参数 ZERO 编成 `uop_funct=7'h3B`，`matrix_backend_compute_unit.sv` 在 `ex_fire && is_xzerot` 拉高 `i_ZA_Clear`，并通过 ROB 正常完成。
10. fflags/frm 符合方案：`SCore.scala` 向 Matrix 广播 `csr.io.matrix.get.out.frm`；`matrix_backend_compute_unit.sv` 转成 PE FPCR；`matrix_backend_retire.sv` 输出 fflags；`Csr.scala` 将 float/matrix fflags OR 到 CSR `fflags`。
11. 精确异常/flush 路径符合方案：异常先回填矩阵本地 ROB，只有 head retire 时输出 trap；`matrix_backend.sv` 生成 2-cycle `trap_flush` 清空前端、RS、ROB、arb/compute/LSU 路径。
12. PRF 可见范围符合当前实现：wrapper 只用 P0-P7 地址读；P8-P15 物理保留不用。
13. SCore retirement 侧已把 Matrix 完成作为独立来源进入 retirement buffer；RVV 与 Matrix 可同时启用时，矩阵完成经单独队列仲裁到 `matrixComplete` 或 vector completion lane。

## 注释审查

1. 集成层新增中文注释总体准确，重点边界包括“矩阵本地 MSRF、不写 SCore XRF”“Custom-2 load/store 不写 ZRF”“`i_vector_num` 编码”“`i_mem_last` 完成语义”“mode guard”。
2. `matrix_backend_decode.sv` 的指令注释已改为 SME 原始名称或 SME 语义名称，例如 `FMOPA/FMOPS`、`SMOPA/SUMOPA/UMOPA/USMOPA`、`MOVA`、`LD1/ST1/LDR/STR`、`ZERO`；集成 `.sv` 注释中不再出现 `XMAT/XMOV/XLD/XST/XLDR/XSTR/XZERO` 旧别名。
3. 端口/信号/例化连接注释已覆盖主要矩阵集成模块：`MatrixCoreTop.sv`、`MatrixFrontEnd.sv`、`matrix_command_queue.sv`、`matrix_backend.sv`、`matrix_backend_decode.sv`、`matrix_backend_dispatch.sv`、`matrix_backend_rob.sv`、`matrix_backend_retire.sv`、`matrix_backend_compute_unit.sv`、`matrix_backend_lsu_remap.sv`、`matrix_backend_arb.sv`、`matrix_backend_zrf.sv`、`matrix_backend_prf.sv`、`matrix_lsu_rs.sv`。
4. 未发现会误导实现方向的注释，例如“访存写 ZRF”“Matrix 标量写 SCore XRF”“`00=1V`”等。
5. `PE_ZA_Array.sv`、`PE_ZA_RegFile.v`、`PE_Node.v` 等用户 PE/ZA 相关源内存在旧中文注释编码显示不稳定的问题；按用户要求未修改这些硬件源。
6. `doc/matrix_pe_integration_scheme.md` 的旧段落仍有 “vector load/store 写 ZRF/`o_wb_data` 送 Arbiter” 一类表述，但用户已明确修正为 Custom-2 访存全部搬运 ZA；当前代码按用户最新约束实现。

## 验证记录

1. `xvlog -sv -f scratch\matrix_xvlog_files.f`：通过。
2. `xelab MatrixCoreTop -snapshot matrix_core_top_elab`：通过；仅有用户要求忽略的 PE 内部保留端口警告：
   - `PE.v:409` port `i_Product_Active` remains unconnected
   - `C2_Round.v:76` port `biased_exp_unconstrained` remains unconnected
3. `rg -n "\bfunction\b|\bendfunction\b" --glob "*.sv" coralnpu-main\hdl\verilog\matrix\design`：无命中，矩阵集成 SystemVerilog 层已不使用 `function/endfunction` 语法。PE 用户源 `.v` 内部自带 helper function 按用户保护约束未修改。
4. `rg -n "XMAT|XMOV|XLD|XST|XZERO|XLDR|XSTR" coralnpu-main\hdl\verilog\matrix\design --glob "*.sv"`：无命中，集成 `.sv` 注释已避免旧自定义别名。
5. Chisel 全量构建未运行：当前环境未找到 `bazel`、`bazelisk`、`sbt`、`mill`、`scala-cli`。
6. `git` 命令当前 PowerShell 环境不可用，未能生成 git 状态摘要。

## 当前未作为 bug 处理的事项

1. MSRF debug 口未接到 DM：设计文档要求 debug 只读口，但用户明确说明暂不需要。
2. PE 内部两个 unconnected warning：用户明确要求忽略，且未修改 PE 用户源。
3. 设计文档中 Custom-2 vector load/store 写 ZRF 的旧描述与用户最新约束冲突；当前审阅以用户最新约束为准。
