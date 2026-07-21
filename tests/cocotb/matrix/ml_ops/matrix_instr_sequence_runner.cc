#include <stddef.h>
#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_instr_sequence_encoding.h"

extern "C" {

#define MATRIX_COCOTB_ABI __attribute__((section(".data"), used))

volatile uint32_t matrix_sequence_mode MATRIX_COCOTB_ABI = 2;
volatile uint32_t matrix_sequence_op_id MATRIX_COCOTB_ABI = 0xffffffffu;
volatile uint32_t matrix_sequence_op_go MATRIX_COCOTB_ABI = 0;
volatile uint32_t matrix_sequence_expected_word MATRIX_COCOTB_ABI = 0xeeeeeeeeu;
volatile uint32_t matrix_sequence_status MATRIX_COCOTB_ABI = 0xdead0000u;
volatile uint32_t matrix_sequence_fflags MATRIX_COCOTB_ABI = 0;
volatile uint32_t matrix_sequence_clear_fflags MATRIX_COCOTB_ABI = 1;
volatile uint32_t matrix_sequence_trap_seen MATRIX_COCOTB_ABI = 0;
volatile uint32_t matrix_sequence_trap_mcause MATRIX_COCOTB_ABI = 0;
volatile uint32_t matrix_sequence_trap_mepc MATRIX_COCOTB_ABI = 0;
volatile uint32_t matrix_sequence_trap_mtval MATRIX_COCOTB_ABI = 0;
volatile uint32_t matrix_sequence_trap_op_id MATRIX_COCOTB_ABI = 0;

}  // extern "C"

extern "C" void MatrixRunSequenceOpNoEbreak(uint32_t op_id);
extern "C" void MatrixSequenceTrapHandler(void);

__attribute__((naked)) void MatrixSequenceTrapHandler(void) {
  asm volatile(
      "li t0, 1\n"
      "la t1, matrix_sequence_trap_seen\n"
      "sw t0, 0(t1)\n"
      "csrr t0, mcause\n"
      "la t1, matrix_sequence_trap_mcause\n"
      "sw t0, 0(t1)\n"
      "csrr t0, mepc\n"
      "la t1, matrix_sequence_trap_mepc\n"
      "sw t0, 0(t1)\n"
      "addi t0, t0, 4\n"
      "csrw mepc, t0\n"
      "csrr t0, mtval\n"
      "la t1, matrix_sequence_trap_mtval\n"
      "sw t0, 0(t1)\n"
      ".word 0x08000073\n" ::: "memory");
}

static inline void ClearFflags() {
  asm volatile("csrw fflags, zero\n" ::: "memory");
}

static inline uint32_t ReadFflags() {
  uint32_t value;
  asm volatile("csrr %0, fflags\n" : "=r"(value) :: "memory");
  return value;
}

static int RunMatrixSequenceOpMode() {
  matrix_sequence_op_go = 0;
  matrix_sequence_status = 0x60000000u;

  while (true) {
    while (matrix_sequence_op_go != (0x6a6a0000u | matrix_sequence_op_id)) {
      asm volatile("" ::: "memory");
    }

    uint32_t op_id = matrix_sequence_op_id;
    matrix_sequence_op_go = 0;

    if (op_id == 0) {
      matrix_sequence_status = 0x6fff0000u;
      asm volatile("ebreak\n" ::: "memory");
      return 0;
    }

    if (op_id > kMatrixSequenceOpMax) {
      matrix_sequence_status = 0xbad20000u | (op_id & 0xffffu);
      asm volatile("ebreak\n" ::: "memory");
      return 1;
    }

    matrix_sequence_trap_seen = 0;
    matrix_sequence_trap_mcause = 0;
    matrix_sequence_trap_mepc = 0;
    matrix_sequence_trap_mtval = 0;
    matrix_sequence_trap_op_id = op_id;

    if (matrix_sequence_clear_fflags != 0) {
      ClearFflags();
    }

    matrix_sequence_status = 0x6200u | op_id;
    MatrixRunSequenceOpNoEbreak(op_id);
    matrix_sequence_fflags = ReadFflags();
    matrix_sequence_status =
        (matrix_sequence_trap_seen != 0) ? (0x7200u | op_id) : (0x7000u | op_id);
  }
}

extern "C" int main() {
  asm volatile("csrw mtvec, %0" :: "rK"((uint32_t)(&MatrixSequenceTrapHandler)));
  return RunMatrixSequenceOpMode();
}
