// Copyright 2025 Google LLC
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.

package coralnpu

import chisel3._
import chisel3.util._

class FaultManager(p: Parameters) extends Module {
  val io = IO(new Bundle {
    val in = new Bundle {
      val fault = Input(Vec(p.instructionLanes, new Bundle {
        val csr = Bool()
        val jal = Bool()
        val jalr = Bool()
        val bxx = Bool()
        val undef = Bool()
        /* Dispatch 阶段的 RVV/Matrix 非法指令共用 decode fault 位，因为同一 lane 同周期只有一条指令。 */
        val rvv = if (p.enableRvv || p.enableMatrix) Some(Bool()) else None
      }))
      val pc = Input(Vec(p.instructionLanes, new Bundle {
        val pc = UInt(32.W)
      }))
      val memory_fault = Input(Valid(new FaultInfo(p)))
      /* 退休/执行侧 trap 分开输入，避免 Matrix trap 覆盖同周期 RVV trap。 */
      val rvv_fault = Option.when(p.enableRvv)(Input(Valid(new FaultManagerOutput)))
      val matrix_fault = Option.when(p.enableMatrix)(Input(Valid(new FaultManagerOutput)))
      val undef = Input(Vec(p.instructionLanes, new Bundle {
        val inst = UInt(32.W)
      }))
      val jal = Input(Vec(p.instructionLanes, new Bundle {
        val target = UInt(32.W)
      }))
      val jalr = Input(Vec(p.instructionLanes, new Bundle {
        val target = UInt(32.W)
      }))
      val fetchFault = Input(Valid(UInt(32.W)))
    }
    val out = Output(Valid(new FaultManagerOutput))
  })

  val zeroFault = WireDefault(0.U.asTypeOf(new FaultManagerOutput))

  val faults = VecInit((0 until p.instructionLanes).map(x => (
      io.in.fault(x).csr |
      io.in.fault(x).jal |
      io.in.fault(x).jalr |
      io.in.fault(x).bxx |
      io.in.fault(x).undef |
      io.in.fault(x).rvv.getOrElse(false.B))))
  val fault = faults.reduce(_|_)
  val first_fault = PriorityEncoder(faults)
  val undef_fault = io.in.fault.map(_.undef).reduce(_|_)
  val undef_fault_idx = PriorityEncoder(io.in.fault.map(_.undef))
  val csr_fault = io.in.fault.map(_.csr).reduce(_|_)
  val csr_fault_idx = PriorityEncoder(io.in.fault.map(_.csr))
  val jal_fault = io.in.fault.map(_.jal).reduce(_|_)
  val jal_fault_idx = PriorityEncoder(io.in.fault.map(_.jal))
  val jalr_fault = io.in.fault.map(_.jalr).reduce(_|_)
  val jalr_fault_idx = PriorityEncoder(io.in.fault.map(_.jalr))
  val bxx_fault = io.in.fault.map(_.bxx).reduce(_|_)
  val bxx_fault_idx = PriorityEncoder(io.in.fault.map(_.bxx))
  val rvv_dispatch_fault = io.in.fault.map(_.rvv.getOrElse(false.B)).reduce(_|_)
  val rvv_dispatch_fault_idx = PriorityEncoder(io.in.fault.map(_.rvv.getOrElse(false.B)))
  val instr_access_fault = io.in.fetchFault.valid
  val load_fault = io.in.memory_fault.valid && !io.in.memory_fault.bits.write
  val store_fault = io.in.memory_fault.valid && io.in.memory_fault.bits.write

  /* RVV/Matrix trap 各自有 pending 保持位；同周期多个来源到达时低优先级来源后续周期输出。 */
  val rvvFaultValid = WireDefault(false.B)
  val rvvFaultBits = WireDefault(zeroFault)
  val matrixFaultValid = WireDefault(false.B)
  val matrixFaultBits = WireDefault(zeroFault)

  val rvvPendingValid = Option.when(p.enableRvv)(RegInit(false.B))
  val rvvPendingBits = Option.when(p.enableRvv)(Reg(new FaultManagerOutput))
  if (p.enableRvv) {
    rvvFaultValid := rvvPendingValid.get || io.in.rvv_fault.get.valid
    rvvFaultBits := Mux(rvvPendingValid.get, rvvPendingBits.get, io.in.rvv_fault.get.bits)
  }

  val matrixPendingValid = Option.when(p.enableMatrix)(RegInit(false.B))
  val matrixPendingBits = Option.when(p.enableMatrix)(Reg(new FaultManagerOutput))
  if (p.enableMatrix) {
    matrixFaultValid := matrixPendingValid.get || io.in.matrix_fault.get.valid
    matrixFaultBits := Mux(matrixPendingValid.get, matrixPendingBits.get, io.in.matrix_fault.get.bits)
  }

  /* 保持原优先级：memory fault 最高；Matrix/RVV trap 在 decode/fetch fault 之前。 */
  val matrix_fault = !load_fault && !store_fault && matrixFaultValid
  val rvv_fault = !load_fault && !store_fault && !matrixFaultValid && rvvFaultValid

  io.out.valid := fault || instr_access_fault || load_fault || store_fault || matrix_fault || rvv_fault
  io.out.bits.mepc := MuxCase(0.U(32.W), Seq(
    load_fault -> io.in.memory_fault.bits.epc,
    store_fault -> io.in.memory_fault.bits.epc,
    matrix_fault -> matrixFaultBits.mepc,
    rvv_fault -> rvvFaultBits.mepc,
    fault -> io.in.pc(first_fault).pc,
    instr_access_fault -> io.in.fetchFault.bits,
  ))

  val first_fault_is_csr          = (csr_fault && (csr_fault_idx === first_fault))
  val first_fault_is_jal          = (jal_fault && (jal_fault_idx === first_fault))
  val first_fault_is_jalr         = (jalr_fault && (jalr_fault_idx === first_fault))
  val first_fault_is_bxx          = (bxx_fault && (bxx_fault_idx === first_fault))
  val first_fault_is_undef        = (undef_fault && (undef_fault_idx === first_fault))
  val first_fault_is_rvv_dispatch = (rvv_dispatch_fault && (rvv_dispatch_fault_idx === first_fault))
  io.out.bits.mcause := MuxCase(0.U(32.W), Seq(
    load_fault -> 5.U(32.W),
    store_fault -> 7.U(32.W),
    matrix_fault -> matrixFaultBits.mcause,
    rvv_fault -> rvvFaultBits.mcause,
    first_fault_is_csr -> 2.U(32.W),
    first_fault_is_jal -> 0.U(32.W),
    first_fault_is_jalr -> 0.U(32.W),
    first_fault_is_bxx -> 0.U(32.W),
    first_fault_is_undef -> 2.U(32.W),
    first_fault_is_rvv_dispatch -> 2.U(32.W),
    instr_access_fault -> 1.U(32.W),
  ))
  io.out.bits.mtval := MuxCase(0.U(32.W), Seq(
    load_fault -> io.in.memory_fault.bits.addr,
    store_fault -> io.in.memory_fault.bits.addr,
    matrix_fault -> matrixFaultBits.mtval,
    rvv_fault -> rvvFaultBits.mtval,
    first_fault_is_csr -> 0.U,
    first_fault_is_jal -> io.in.jal(jal_fault_idx).target,
    first_fault_is_jalr -> (io.in.jalr(jalr_fault_idx).target & "xFFFFFFFE".U),
    first_fault_is_bxx -> 0.U(32.W),
    first_fault_is_undef -> io.in.undef(undef_fault_idx).inst,
    first_fault_is_rvv_dispatch -> io.in.undef(rvv_dispatch_fault_idx).inst,
    instr_access_fault -> 0.U(32.W),
  ))
  io.out.bits.decode := MuxCase(false.B, Seq(
    first_fault_is_csr -> true.B,
    first_fault_is_jal -> true.B,
    first_fault_is_jalr -> true.B,
    first_fault_is_bxx -> true.B,
    first_fault_is_undef -> true.B,
    first_fault_is_rvv_dispatch -> true.B,
  ))

  if (p.enableRvv) {
    val rawRvvValid = io.in.rvv_fault.get.valid
    when (rawRvvValid && (rvvPendingValid.get || !rvv_fault)) {
      rvvPendingValid.get := true.B
      rvvPendingBits.get := io.in.rvv_fault.get.bits
    } .elsewhen (rvv_fault && rvvPendingValid.get) {
      rvvPendingValid.get := false.B
    }
  }

  if (p.enableMatrix) {
    val rawMatrixValid = io.in.matrix_fault.get.valid
    when (rawMatrixValid && (matrixPendingValid.get || !matrix_fault)) {
      matrixPendingValid.get := true.B
      matrixPendingBits.get := io.in.matrix_fault.get.bits
    } .elsewhen (matrix_fault && matrixPendingValid.get) {
      matrixPendingValid.get := false.B
    }
  }
}
