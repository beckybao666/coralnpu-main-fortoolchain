#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_stage1_trace_status = 0;

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_stage1_trace_start = 0;

}  // extern "C"

extern "C" int main() {
  matrix_compute_lsu_stage1_trace_status = 0x1000u;
  while (matrix_compute_lsu_stage1_trace_start != 0xC0DEC0DEu) {
    asm volatile("nop\n" ::: "memory");
  }

  // ZLDR reads 64 bytes from 0x14000. ST1W writes ZA0.S row 0 to
  // 0x14000 + MSRF[R3] * 4 = 0x14100.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, 0x014, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(3, 0x040, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x000, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);

  matrix_compute_lsu_stage1_trace_status = 0x1100u;

  // Keep the target chain adjacent. The cocotb monitor correlates each word's
  // PC, ROB index, route dispatch, completion, and retirement.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(0, 0, 0, 0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(1, 3, 0, 0, 0, 0, 0));

  matrix_compute_lsu_stage1_trace_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE.
  return 0;
}
