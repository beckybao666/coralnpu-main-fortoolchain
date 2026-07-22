// Copyright 2024
// Matrix Co-processor Integration

package coralnpu.matrix

import chisel3._
import chisel3.util._
import coralnpu.{Parameters, RegfileWriteDataIO}

class MatrixRob2Rt(p: Parameters) extends Bundle {
  /* 矩阵核返回给 SCore retirement buffer 的完成信息。 */
  val valid = Bool()
  /* w_valid=true 表示本次完成携带 SME MOVA tile-to-vector 的向量写回数据。 */
  val w_valid = Bool()
  /* SCore retirement 跟踪用的目的 ZRF 编号，不是 SCore XRF 地址。 */
  val w_index = UInt(5.W)
  /* 对外 retirement 跟踪只需要低 128-bit 向量结果。 */
  val w_data = UInt(p.rvvVlen.W)
  /* 完成指令的 PC，用于 SCore retirement buffer 精确匹配。 */
  val uop_pc = UInt(32.W)
  /* 单 uop 矩阵指令完成时与 valid 同步拉高。 */
  val last_uop_valid = Bool()
}

class MatrixCoreIO(p: Parameters) extends Bundle {
  val clk = Input(Clock())
  val rstn = Input(AsyncReset())
  /* SCore 全局退休级 flush/kill。更老指令 trap 退休时，用它清空矩阵核内尚未全局提交的年轻指令。 */
  val global_flush = Input(Bool())

  /* CSR 配置输入。frm 进入 RTL PE 控制路径，vstart 当前保留。 */
  val vstart = Input(UInt(log2Ceil(p.rvvVlen).W))
  val frm    = Input(UInt(3.W))

  /* Dispatch 接口：SCore 只把矩阵扩展原始指令送入矩阵核。 */
  val inst_valid = Input(Bool())
  val inst_pc    = Input(UInt(32.W))
  val inst_inst  = Input(UInt(32.W))
  val inst_ready = Output(Bool())

  /* Matrix LSU 请求/响应边界。访存地址由 RTL 内部 MSRF[Rn]+MSRF[Rm] 计算，不读 SCore XRF。 */
  val mem_req_valid = Output(Bool())
  val mem_req_write = Output(Bool())
  val mem_req_addr  = Output(UInt(32.W))
  val mem_req_data  = Output(UInt(256.W))
  val mem_req_wstrb = Output(UInt(32.W))
  val mem_req_last  = Output(Bool())
  val mem_req_ready = Input(Bool())
  val lsu_valid     = Input(Bool())
  val lsu_data      = Input(UInt(256.W))
  val lsu_last      = Input(Bool())
  val mem_fault_valid = Input(Bool())
  val mem_fault_cause = Input(UInt(32.W))

  /* 兼容旧外壳的标量写回端口。矩阵标量状态属于 RTL 内部 MSRF，不能接入 SCore Regfile。 */
  val rd = Valid(new RegfileWriteDataIO)

  /* ROB/Trap 接口：用于 SCore 精确退休和异常处理。 */
  val rd_rob2rt_o = new MatrixRob2Rt(p)
  /* SCore retirement 队列 ready。为 0 时矩阵 RTL 必须保持完成事件并禁止本地 ROB pop。 */
  val rd_rob2rt_ready = Input(Bool())
  val idle        = Output(Bool())
  val trap_valid  = Output(Bool())
  val trap_cause  = Output(UInt(32.W))
  val trap_pc     = Output(UInt(32.W))
  val trap_inst   = Output(UInt(32.W))
  val fflags      = Output(Valid(UInt(5.W)))
}

class MatrixCoreTopWrapper(p: Parameters) extends BlackBox
    with HasBlackBoxInline
    with HasBlackBoxResource {
  val io = IO(new Bundle {
    val clk = Input(Clock())
    val rstn = Input(AsyncReset())
    val i_global_flush = Input(Bool())

    val i_vstart = Input(UInt(7.W))
    val i_frm    = Input(UInt(3.W))

    val i_inst_valid = Input(Bool())
    val i_inst_pc    = Input(UInt(32.W))
    val i_inst_inst  = Input(UInt(32.W))
    val o_inst_ready = Output(Bool())

    val o_mem_req_valid = Output(Bool())
    val o_mem_req_write = Output(Bool())
    val o_mem_req_addr  = Output(UInt(32.W))
    val o_mem_req_data  = Output(UInt(256.W))
    val o_mem_req_wstrb = Output(UInt(32.W))
    val o_mem_req_last  = Output(Bool())
    val i_mem_req_ready = Input(Bool())
    val i_lsu_valid     = Input(Bool())
    val i_lsu_data      = Input(UInt(256.W))
    val i_lsu_last      = Input(Bool())
    val i_mem_fault_valid = Input(Bool())
    val i_mem_fault_cause = Input(UInt(32.W))

    val o_rd_valid   = Output(Bool())
    val o_rd_addr    = Output(UInt(5.W))
    val o_rd_data    = Output(UInt(32.W))

    val o_rob2rt_valid = Output(Bool())
    val o_rob2rt_w_valid = Output(Bool())
    val o_rob2rt_w_index = Output(UInt(5.W))
    val o_rob2rt_w_data  = Output(UInt(128.W))
    val o_rob2rt_uop_pc  = Output(UInt(32.W))
    val i_rob2rt_ready   = Input(Bool())

    val o_trap_valid = Output(Bool())
    val o_trap_cause = Output(UInt(32.W))
    val o_trap_pc    = Output(UInt(32.W))
    val o_trap_inst  = Output(UInt(32.W))
    val o_idle       = Output(Bool())
    val o_fflags_valid = Output(Bool())
    val o_fflags_bits  = Output(UInt(5.W))
  })

  /* 指定 Chisel blackbox 绑定的 SystemVerilog 顶层模块名。 */
  override val desiredName = "MatrixCoreTop"

  addResource("hdl/verilog/matrix/design/matrix_command_queue.sv")
  addResource("hdl/verilog/matrix/design/MatrixFrontEnd.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_decode.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_dispatch.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_rob.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_retire.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_msrf.sv")
  addResource("hdl/verilog/matrix/design/Z_Register_File.v")
  addResource("hdl/verilog/matrix/design/P_Register_File.v")
  addResource("hdl/verilog/matrix/design/matrix_backend_zrf.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_prf.sv")
  addResource("hdl/verilog/matrix/design/matrix_compute_rs.sv")
  addResource("hdl/verilog/matrix/design/matrix_lsu_rs.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_compute_unit.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_lsu_remap.sv")
  addResource("hdl/verilog/matrix/design/matrix_lsu.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_arb.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend.sv")
  addResource("hdl/verilog/matrix/design/matrix_backend_lsu_v2_top.sv")
  addResource("hdl/verilog/matrix/design/MatrixCoreTop.sv")
  Seq(
    "PE_Array.sv",
    "PE_Array_Control.v",
    "PE_Node.v",
    "PE_ZA_Array.sv",
    "PE_ZA_RegFile.v",
    "ZA_Array_Ldr.sv",
    "PE/Macro_Definition.v",
    "PE/C1_BFUnpack.v",
    "PE/C1_Booth_12x12.v",
    "PE/C1_Booth_4x4.v",
    "PE/C1_Booth_8x8.v",
    "PE/C1_Booth_ALL.v",
    "PE/C1_Booth_pp.v",
    "PE/C1_Compress_3to2.v",
    "PE/C1_Compress_4to2.v",
    "PE/C1_CSLA.v",
    "PE/C1_ExceptionHandling.v",
    "PE/C1_FPConvertNaN.v",
    "PE/C1_FPDefaultNaN.v",
    "PE/C1_FPInfinity.v",
    "PE/C1_FPMultiplyComb.v",
    "PE/C1_FPProcessNaN.v",
    "PE/C1_FPProcessNaNs.v",
    "PE/C1_FPUnpackAll.v",
    "PE/C1_FPUnpackBase.v",
    "PE/C1_FPZero.v",
    "PE/C1_Ks48add.v",
    "PE/C1_Mult_ALL.v",
    "PE/C2_FPInfinity.v",
    "PE/C2_FPZero.v",
    "PE/C2_Gen_FuseAdd.v",
    "PE/C2_LZC.v",
    "PE/C2_NormalizeReal.v",
    "PE/C2_Round.v",
    "PE/C3_BFUnpack.v",
    "PE/C3_CLA_4.v",
    "PE/C3_CLA_48.v",
    "PE/C3_CLA_72.v",
    "PE/C3_ExceptionHandling.v",
    "PE/C3_FPADDComb.v",
    "PE/C3_FPAddition.v",
    "PE/C3_FPDefaultNaN.v",
    "PE/C3_FPInfinity.v",
    "PE/C3_FPProcessNaN.v",
    "PE/C3_FPProcessNaNs.v",
    "PE/C3_FPUnpackAll.v",
    "PE/C3_FPUnpackBase.v",
    "PE/C3_FPZero.v",
    "PE/C4_BFRound.v",
    "PE/C4_CarryDetector.v",
    "PE/C4_FPInfinity.v",
    "PE/C4_FPMaxNormal.v",
    "PE/C4_FPNaN.v",
    "PE/C4_FPRoundBase.v",
    "PE/C4_FPZero.v",
    "PE/C4_Gen_OuterSign.v",
    "PE/C4_LZC.v",
    "PE/C4_Normal_Result.v",
    "PE/C4_NormalizeReal.v",
    "PE/C4_Round.v",
    "PE/C5_BFUnpack.v",
    "PE/C5_CLA_4.v",
    "PE/C5_CLA_48.v",
    "PE/C5_CLA_72.v",
    "PE/C5_ExceptionHandling.v",
    "PE/C5_FPADDComb.v",
    "PE/C5_FPAddition.v",
    "PE/C5_FPDefaultNaN.v",
    "PE/C5_FPInfinity.v",
    "PE/C5_FPProcessNaN.v",
    "PE/C5_FPProcessNaNs.v",
    "PE/C5_FPUnpackAll.v",
    "PE/C5_FPUnpackBase.v",
    "PE/C5_FPZero.v",
    "PE/C6_BFRound.v",
    "PE/C6_CarryDetector.v",
    "PE/C6_FPInfinity.v",
    "PE/C6_FPMaxNormal.v",
    "PE/C6_FPNaN.v",
    "PE/C6_FPRoundBase.v",
    "PE/C6_FPZero.v",
    "PE/C6_LZC.v",
    "PE/C6_Normal_Result.v",
    "PE/C6_NormalizeReal.v",
    "PE/C6_Round.v",
    "PE/Int16Addition.v",
    "PE/IntAddAarry.v",
    "PE/IntAddition.v",
    "PE/IntSubtraction.v",
    "PE/PE.v",
    "PE/Pipline_0.v",
    "PE/Pipline_1.v",
    "PE/Pipline_2.v",
    "PE/Pipline_3.v",
    "PE/Pipline_4.v",
    "PE/Pipline_5.v",
    "PE/Pipline_6.v",
  ).foreach(file => addResource(s"hdl/verilog/matrix/design/$file"))
}

class MatrixCoreShim(p: Parameters) extends Module {
  val io = IO(new MatrixCoreIO(p))

  val wrapper = Module(new MatrixCoreTopWrapper(p))

  wrapper.io.clk := io.clk
  wrapper.io.rstn := io.rstn
  /* SCore retirement buffer 发出的全局 kill 直接送入 RTL backend flush 网络。 */
  wrapper.io.i_global_flush := io.global_flush

  wrapper.io.i_vstart := io.vstart
  wrapper.io.i_frm    := io.frm

  wrapper.io.i_inst_valid := io.inst_valid
  wrapper.io.i_inst_pc    := io.inst_pc
  wrapper.io.i_inst_inst  := io.inst_inst
  io.inst_ready           := wrapper.io.o_inst_ready

  io.mem_req_valid := wrapper.io.o_mem_req_valid
  io.mem_req_write := wrapper.io.o_mem_req_write
  io.mem_req_addr  := wrapper.io.o_mem_req_addr
  io.mem_req_data  := wrapper.io.o_mem_req_data
  io.mem_req_wstrb := wrapper.io.o_mem_req_wstrb
  io.mem_req_last  := wrapper.io.o_mem_req_last
  wrapper.io.i_mem_req_ready := io.mem_req_ready
  wrapper.io.i_lsu_valid     := io.lsu_valid
  wrapper.io.i_lsu_data      := io.lsu_data
  wrapper.io.i_lsu_last      := io.lsu_last
  wrapper.io.i_mem_fault_valid := io.mem_fault_valid
  wrapper.io.i_mem_fault_cause := io.mem_fault_cause

  /* 矩阵核内部有独立 MSRF；任何 LIMM/矩阵标量写回都不进入 SCore XRF。 */
  io.rd.valid     := false.B
  io.rd.bits.addr := 0.U
  io.rd.bits.data := 0.U

  /* 把 SCore retirement 队列 ready 反压进 RTL，避免本地 ROB 先 pop 而完成事件丢失。 */
  wrapper.io.i_rob2rt_ready := io.rd_rob2rt_ready

  /* 这里传递的是完成事件/向量结果，不是 SCore 标量寄存器写回。 */
  io.rd_rob2rt_o := DontCare
  io.rd_rob2rt_o.valid   := wrapper.io.o_rob2rt_valid
  io.rd_rob2rt_o.w_valid := wrapper.io.o_rob2rt_w_valid
  io.rd_rob2rt_o.w_index := wrapper.io.o_rob2rt_w_index
  io.rd_rob2rt_o.w_data  := wrapper.io.o_rob2rt_w_data
  io.rd_rob2rt_o.uop_pc  := wrapper.io.o_rob2rt_uop_pc
  io.rd_rob2rt_o.last_uop_valid := wrapper.io.o_rob2rt_valid

  io.trap_valid := wrapper.io.o_trap_valid
  io.trap_cause := wrapper.io.o_trap_cause
  io.trap_pc    := wrapper.io.o_trap_pc
  io.trap_inst  := wrapper.io.o_trap_inst
  io.idle       := wrapper.io.o_idle
  io.fflags.valid := wrapper.io.o_fflags_valid
  io.fflags.bits  := wrapper.io.o_fflags_bits
}
