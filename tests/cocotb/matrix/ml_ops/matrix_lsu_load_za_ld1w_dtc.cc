#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_load_za_ld1w_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_load_za_ld1w_status = 0x1000u;

  // MSRF[1] = 0x00014000, MSRF[2] = 0x00000400.
  // LD1W must therefore read 0x14000 + (0x400 << 2) = 0x15000.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, 0x014, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x400, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x000, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));

  matrix_lsu_load_za_ld1w_status = 0x1100u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 2, 0, 0, 0, 0, 0));

  matrix_lsu_load_za_ld1w_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE
  return 0;
}
