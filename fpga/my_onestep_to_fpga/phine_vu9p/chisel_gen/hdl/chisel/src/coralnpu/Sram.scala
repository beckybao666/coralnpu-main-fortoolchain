// Copyright 2024 Google LLC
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

class SramBlock(numEntries: Int, globalBaseAddr: Int = 0) extends SRAM128(numEntries, globalBaseAddr) with HasBlackBoxResource {
  override val desiredName = "Sram"
  addResource("Sram.v")
}

class SRAM(p: Parameters, addrBits: Int) extends Module {
  val byteCount = p.axi2DataBits / 8
  val byteOffsetBits = log2Ceil(byteCount)
  val io = IO(new Bundle {
    val fabric = Flipped(new FabricIO(p))
    val sram = new Bundle {
      val address = Output(UInt(addrBits.W))
      val enable = Output(Bool())
      val isWrite = Output(Bool())
      val writeData = Output(Vec(byteCount, UInt(8.W)))
      val mask = Output(Vec(byteCount, Bool()))
      val readData = Input(Vec(byteCount, UInt(8.W)))
    }
  })

  val readValid = io.fabric.readDataAddr.valid
  val writeValid = io.fabric.writeDataAddr.valid
  assert(!(readValid && writeValid))

  val addr = Mux(writeValid, io.fabric.writeDataAddr.bits, io.fabric.readDataAddr.bits)
  io.sram.address := addr(addrBits + byteOffsetBits - 1, byteOffsetBits)
  io.sram.enable := readValid || writeValid
  io.sram.isWrite := writeValid
  io.sram.writeData := VecInit((0 until byteCount).map(i => io.fabric.writeDataBits(8 * i + 7, 8 * i)))
  io.sram.mask := VecInit((0 until byteCount).map(i => io.fabric.writeDataStrb(i)))
  io.fabric.readData.valid := RegNext(readValid, false.B)
  io.fabric.readData.bits := Cat(io.sram.readData.reverse)
  io.fabric.writeResp := writeValid
}
