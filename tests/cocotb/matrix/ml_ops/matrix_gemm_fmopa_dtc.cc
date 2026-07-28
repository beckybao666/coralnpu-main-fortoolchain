#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_gemm_fmopa_status = 0;

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_gemm_fmopa_start = 0;

}  // extern "C"

extern "C" int main() {
  matrix_gemm_fmopa_status = 0x1000u;
  while (matrix_gemm_fmopa_start != 0xC0DEC0DEu) {
    asm volatile("nop\n" ::: "memory");
  }

  // LD1W/ZLD1W/ST1W address = MSRF[R1] + MSRF[Rm] * 4.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, 0x014, 1));  // 0x00014000.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x000, 0));  // A column 0.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(3, 0x010, 0));  // A column 1.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(4, 0x040, 0));  // B row 0.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(5, 0x050, 0));  // B row 1.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(6, 0x080, 0));  // C row 0.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(7, 0x090, 0));  // C row 1.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(8, 0x0c0, 0));  // D row 0.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(9, 0x0d0, 0));  // D row 1.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x000, 0)); // Ws = 0.

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));  // P0: all active.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(1, 0x1));  // P1: all active.
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);

  matrix_gemm_fmopa_status = 0x1100u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 6, 0, 0, 0, 0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 7, 0, 0, 0, 1, 0));

  matrix_gemm_fmopa_status = 0x1200u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1W(1, 2, 0, 0));  // Z0 = A[:,0].
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1W(1, 4, 1, 1));  // Z1 = B[0,:].
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1W(1, 3, 0, 2));  // Z2 = A[:,1].
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1W(1, 5, 1, 3));  // Z3 = B[1,:].

  matrix_gemm_fmopa_status = 0x1300u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(0, 1, 0, 1, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(2, 1, 0, 3, 0));

  matrix_gemm_fmopa_status = 0x1400u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(1, 8, 0, 0, 0, 0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(1, 9, 0, 0, 0, 1, 0));

  matrix_gemm_fmopa_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE.
  return 0;
}
