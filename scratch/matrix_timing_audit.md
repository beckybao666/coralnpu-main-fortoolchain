# Matrix PE 集成时序审查报告

审查基准：`doc/matrix_pe_integration_scheme.md`。  
审查重点：valid/ready 握手、flush、ROB/retire 完成事件、LSU 多拍返回、ZA mode 切换保护、PE_ZA_Array 组合读写路径。  
本次只读审查 RTL/Chisel 连接与时序边界，未修改 `MY PE`、`寄存器设计` 或 PE 原始子模块。

## 1. 按设计文档定位到的文件树

```text
C:\Users\admin\Desktop\coral npu集成_antigravity_cs
├── doc
│   ├── matrix_pe_integration_scheme.md
│   ├── matrix_pe_detailed_design.md
│   ├── matrix_pe_hardware_spec.md
│   ├── custom_matrix_instruction_spec.md
│   ├── custom_matrix_instruction_decode_spec.md
│   ├── custom_matrix_precise_instruction_encoding_spec.md
│   ├── coral_npu_matrix_verification_environment_plan.md
│   └── coral_npu_matrix_verification_environment_plan_precise.md
├── 指令
│   ├── 指令编码1.xlsx
│   ├── 指令表格简化1.xlsx
│   └── 指令行为解释版.docx
└── coralnpu-main
    ├── hdl
    │   ├── chisel
    │   │   └── src
    │   │       └── coralnpu
    │   │           ├── Interfaces.scala
    │   │           ├── RetirementBuffer.scala
    │   │           ├── Core.scala
    │   │           ├── CoreAxi.scala
    │   │           ├── L1DCache.scala
    │   │           ├── matrix
    │   │           │   └── MatrixCore.scala
    │   │           └── scalar
    │   │               ├── Decode.scala
    │   │               ├── SCore.scala
    │   │               ├── Csr.scala
    │   │               ├── FaultManager.scala
    │   │               └── Lsu.scala
    │   └── verilog
    │       └── matrix
    │           └── design
    │               ├── BUILD
    │               ├── MatrixCoreTop.sv
    │               ├── MatrixFrontEnd.sv
    │               ├── matrix_command_queue.sv
    │               ├── matrix_backend.sv
    │               ├── matrix_backend_decode.sv
    │               ├── matrix_backend_dispatch.sv
    │               ├── matrix_backend_rob.sv
    │               ├── matrix_backend_retire.sv
    │               ├── matrix_backend_msrf.sv
    │               ├── matrix_backend_zrf.sv
    │               ├── matrix_backend_prf.sv
    │               ├── matrix_compute_rs.sv
    │               ├── matrix_lsu_rs.sv
    │               ├── matrix_backend_compute_unit.sv
    │               ├── matrix_backend_lsu_remap.sv
    │               ├── matrix_backend_arb.sv
    │               ├── Z_Register_File.v
    │               ├── P_Register_File.v
    │               ├── PE_ZA_Array.sv
    │               ├── ZA_Array_Ldr.sv
    │               ├── PE_Array.sv
    │               ├── PE_Array_Control.v
    │               ├── PE_Node.v
    │               ├── PE_ZA_RegFile.v
    │               └── PE
    │                   ├── Macro_Definition.v
    │                   ├── PE.v
    │                   ├── Pipline_0.v
    │                   ├── Pipline_1.v
    │                   ├── Pipline_2.v
    │                   ├── Pipline_3.v
    │                   ├── Pipline_4.v
    │                   ├── Pipline_5.v
    │                   ├── Pipline_6.v
    │                   ├── C1_BFUnpack.v
    │                   ├── C1_Booth_12x12.v
    │                   ├── C1_Booth_4x4.v
    │                   ├── C1_Booth_8x8.v
    │                   ├── C1_Booth_ALL.v
    │                   ├── C1_Booth_pp.v
    │                   ├── C1_Compress_3to2.v
    │                   ├── C1_Compress_4to2.v
    │                   ├── C1_CSLA.v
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
    │                   └── IntSubtraction.v
    └── scratch
        ├── matrix_integration_audit.md
        ├── matrix_timing_audit.md
        └── matrix_xvlog_files.f
```

## 2. 设计文档时序要求与当前实现对照

### 2.1 指令入口与前端 FIFO

设计要求：`MatrixCoreTop` 只通过 `i_inst_valid/o_inst_ready` 接收 SCore dispatch 的指令，前端 FIFO 在异常 flush 时清空。  
当前实现：`MatrixCoreTop.sv` 例化 `MatrixFrontEnd.sv`，`MatrixFrontEnd.sv` 用 `matrix_command_queue.sv` 保存 `pc/inst/frm`，`o_inst_ready = ~q_full && !i_flush`，`o_valid = ~q_empty && !i_flush`。  
结论：功能和时序边界基本符合文档。`matrix_command_queue` 是组合读 FIFO，队头输出到 backend decode/dispatch 的路径较短，主要风险不是这里。

### 2.2 本地 MSRF/ZRF/PRF 与 SCore 标量隔离

设计要求：矩阵核内部自带 MSRF，`Rn/Rm/Rs` 是 MSRF 地址，不从 SCore XRF 拉标量数据。  
当前实现：`matrix_backend.sv` 例化 `matrix_backend_msrf.sv`，Chisel `MatrixCore.scala` 把 legacy `rd` 端口固定无效，SCore 不向 MatrixCore 提供 XRF 数据。  
结论：符合设计边界。

### 2.3 LSU 多拍返回与 `i_lsu_last`

设计要求：load 通过 256-bit DBus 多拍返回，`i_lsu_last` 是拼接完成边界。  
当前实现：`matrix_backend_lsu_remap.sv` 在 `S_WAIT_RDATA` 中使用 `read_done_beat = i_mem_last`，Chisel `SCore.scala` 将 `matrix.lsu_last` 设为 `matrixMemReadValid && matrixMemLast`。  
结论：`i_lsu_last` 已被真实使用，不再是常量 0。当前 load 写 ZA 路径为“最后一拍先进入 `transfer_buf`，下一状态 `S_ZA_WRITE` 再写 ZA”，没有最后一拍数据同拍写 ZA 的 race。

### 2.4 ZA mode 切换保护

设计要求：`i_compute_or_ldr_mode` 翻转后 1 个周期内保持 `o_za_wr_en=0`，避免高扇出 mode 未稳定时误写 ZA。  
当前实现：`matrix_backend_arb.sv` 有 `za_mode_q` 与 `za_mode_guard_q`；`o_za_wr_en/o_za_rd_en` 受 `!za_mode_hold && za_mode_q` 约束。  
结论：基本符合设计要求。注意文档只显式提到写保护，当前实现也保护读使能，这是保守实现。

## 3. 时序/握手 Bug 与风险清单

### P0: SCore 矩阵完成队列无 backpressure 回传，可能丢矩阵退休完成事件

证据：
- `coralnpu-main/hdl/chisel/src/coralnpu/scalar/SCore.scala:106` 创建 `matrixRtQueue = Module(new Queue(new MatrixRob2Rt(p), 16))`。
- `SCore.scala:108-110` 直接 `matrixRtQueue.io.enq.valid := matrixRt.valid`，只用 `assert(!matrixRtEnqValid || matrixRtQueue.io.enq.ready)` 防溢出。
- `coralnpu-main/hdl/chisel/src/coralnpu/matrix/MatrixCore.scala:270-275` 只有 `rd_rob2rt_o.valid` 输出，没有 ready 输入。
- `coralnpu-main/hdl/verilog/matrix/design/matrix_backend_retire.sv:149` 中 `o_rob2rt_valid = i_retire_valid && o_retire_ready`，本地 ROB 同周期会退休。

问题：
当 SCore retirement buffer 因 RVV 写回 lane、trap pending、或下游退休停顿而长期无法消费 `matrixRtQueue` 时，队列满后 `enq.ready=0`。RTL 矩阵本地 ROB 没有收到回压，仍会弹出 head 并释放 scoreboard。仿真中 assert 会报错；综合后 assert 通常不能作为功能握手，存在完成事件丢失风险。

建议：
给 `MatrixCoreIO/MatrixCoreTop` 增加 `rob2rt_ready` 或 credit 输入，并将其反馈到 `matrix_backend_retire.o_retire_ready` 的生成逻辑；或者让 Chisel shim 在队列接近满时反压矩阵指令入口并阻止 RTL 本地 ROB 退休。

### P1: MOVA tile-to-vector 和 store 读 ZA 是超宽组合路径，缺少寄存切分

证据：
- `coralnpu-main/hdl/verilog/matrix/design/matrix_backend_compute_unit.sv:512` 在 `ex_fire` 时直接 `pending_vector_data <= writes_zrf ? pe_ldr_rdata : 2048'd0`。
- `matrix_backend_compute_unit.sv:420` `o_za_lsu_rdata = pe_ldr_rdata`。
- `coralnpu-main/hdl/verilog/matrix/design/ZA_Array_Ldr.sv:252-287` `o_LDR_VECTOR` 为组合汇总网络，遍历 ZA match 后从 16x16 PE 节点汇总 2048-bit。
- `coralnpu-main/hdl/verilog/matrix/design/PE_ZA_RegFile.v:223-247` ZA 读口为组合输出。
- `coralnpu-main/hdl/verilog/matrix/design/matrix_backend_lsu_remap.sv:326-327` store 在 `S_ZA_READ` 周期把 `i_za_rdata` 直接锁存到 `transfer_buf`。

问题：
从 uop/arb 读使能、ZA_Array_Ldr 空间匹配、256 个 PE_ZA_RegFile 组合读、2048-bit 汇总，到 compute/LSU 寄存器采样，路径非常宽。文档 5.2 已指出 `i_compute_or_ldr_mode` 是高扇出关键网，当前虽然加了 mode guard，但数据读路径本身没有打一拍，1.2GHz 目标下很容易 setup 违例。

建议：
将 ZA read 拆为 request/response 两拍：第 1 拍稳定 `mode/rd_en/uop/p_mask`，第 2 拍采样 `o_LDR_VECTOR`。MOVA tile-to-vector 和 store 共用该两拍协议，避免同一周期穿过完整 ZA 路由和 2048-bit 汇总。

### P1: SCore DBus 仲裁对标量 LSU 固定优先，矩阵访存可能被无限期饥饿

证据：
- `coralnpu-main/hdl/chisel/src/coralnpu/scalar/SCore.scala:665` `matrixOwnsDbus = matrixDbusValid && !lsu.io.dbus.valid`。
- `SCore.scala:666-676` 只有在标量 LSU 没有 valid 时矩阵请求才接管 DBus。
- `SCore.scala:589` `matrix.mem_req_ready := matrixMemCanAccept`，只表示 shim 本地寄存器能接收，不表示已经获得外部 DBus 仲裁。

问题：
如果标量 LSU 连续保持 `lsu.io.dbus.valid=1`，矩阵请求会停在 `matrixMemBusy` 状态，`matrixDbusReady` 长期为 0。矩阵不会丢数据，但可被无限期饥饿，导致矩阵 LSU/ROB 阻塞，进一步影响精确异常空闲判断。文档要求 Matrix 与 RVV/标量并存，当前 arbitration 没有公平性或最大等待时间保证。

建议：
在 SCore DBus mux 增加简单轮询或矩阵 pending 后的 grant 保持策略；或者把 `matrix.mem_req_ready` 改为“本地能接收且可在有限周期内获得 DBus grant”的语义，并给标量 LSU 引入公平仲裁。

### P2: `o_lsu_hold` 是文档已指出的长组合控制路径，当前仍未寄存切分

证据：
- 设计文档 5.1 明确说 `i_comp_valid` 经过仲裁产生 `o_lsu_hold` 到 `LSU_Remap` 是纯组合路径，物理布局远时容易 setup 违例。
- `coralnpu-main/hdl/verilog/matrix/design/matrix_backend_arb.sv:119` `o_lsu_hold` 由 `i_alu_we/i_lsu_we/za_mode_conflict/lsu_mode_guard` 组合产生。
- `coralnpu-main/hdl/verilog/matrix/design/matrix_backend_lsu_remap.sv:221,258,265` 同周期消费 `i_lsu_hold` 决定状态推进。

问题：
当前修复了 mode guard，但没有切断 `compute_unit/arb/lsu_remap` 的组合反压链。对于 P&R，`o_lsu_hold` 仍是跨后端的大扇出/长距离控制路径。

建议：
将 LSU remap 的 ZA 访问改成注册化 grant/hold 协议：remap 发出 request 后等待 arb 注册 grant，再推进状态。这样 `o_lsu_hold` 不需要同周期返回。

### P2: 前端/RS FIFO 满时同拍 pop 不能接收新 push，会产生吞吐泡泡

证据：
- `coralnpu-main/hdl/verilog/matrix/design/matrix_command_queue.sv:29-30` full/empty 只看当前 count。
- `matrix_command_queue.sv:43-54` 同拍 push+pop 时 count 不变，但 `MatrixFrontEnd.sv:36/49` 的 ready/push 在 full 时被压低，不能利用同拍 pop 腾出的空间。
- `coralnpu-main/hdl/verilog/matrix/design/matrix_compute_rs.sv` 与 `matrix_lsu_rs.sv` 也采用相似 FIFO 控制。

问题：
这不是功能错误，但在连续矩阵指令流下，FIFO 满时即使 backend/execute 同周期 pop，也会对上游多打一拍 backpressure，降低吞吐并可能放大 DBus/retire 侧停顿。

建议：
如果目标是高频单发射，可以接受；若追求满吞吐，应把 ready 改为 `!full || pop`，并在写指针/读指针同拍更新时处理旁路。

## 4. 未发现问题或已符合设计的部分

- `i_vector_num` 当前在 decode/dispatch/remap/ZA_Array_Ldr 注释和逻辑中统一为 `00=无效/0V, 01=1V, 10=2V, 11=4V`。
- Custom-2 访存当前被视为 ZA load/store，不写 ZRF，符合用户最新约束。
- `uop_bias_slice != 0` 时 compute_unit 强制 `ldr_tile_type = ZA.B`，满足“用到 uop_bias_slice 时 ZA 切片一律选择 ZA.B”的规则。
- `i_lsu_last` 已经从 SCore shim 传入 RTL remap 并作为 load 完成条件。
- `MatrixCoreShim` 把 legacy scalar `rd` 端口绑无效，未写 SCore XRF。
- `matrix_backend_arb` 已实现 mode 翻转保护窗口，`o_za_wr_en/o_za_rd_en` 在 guard 期间为 0。
- MSRF debug 口仍绑 0，按当前用户约束暂不使用。

## 5. 注释与语法检查

- `rg -n "function|endfunction" coralnpu-main\hdl\verilog\matrix\design --glob "*.sv"` 无结果：集成 SystemVerilog 文件未使用 `function/endfunction`。
- `rg -n "XLD|XST|XLDR|XSTR|XMAT|XMOV|XZERO" coralnpu-main\hdl\verilog\matrix\design --glob "*.sv"` 无结果：集成 RTL 注释未继续使用这些自定义名。
- `PE_ZA_Array.sv`、`PE_Array.sv`、`PE_Node.v`、`PE_ZA_RegFile.v` 中仍有一部分原始注释存在编码显示异常；这些属于用户 PE/ZA 原始模块范围，本次按约束未修改。

## 6. 编译/例化验证

执行目录：`C:\Users\admin\Desktop\coral npu集成_antigravity_cs\coralnpu-main`

```text
xvlog -sv -f scratch\matrix_xvlog_files.f
结果：通过。

xelab MatrixCoreTop -snapshot matrix_core_top_elab
结果：通过。
仅保留用户要求忽略的 PE 子模块未连接警告：
- PE.v:409 port 'i_Product_Active' remains unconnected
- C2_Round.v:76 port 'biased_exp_unconstrained' remains unconnected
```
