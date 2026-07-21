#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_load_za_backpressure_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_load_za_backpressure_status = 0x1000u;

  // LD1W address = MSRF[R1] + MSRF[R2] * 4 = 0x00014100.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, 0x014, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x040, 0));

  // Rs=0 selects MSRF[12] as Ws. Keep it zero so encoded slice2=2 is the
  // effective ZA.S row. P0 is all active to require exactly two memory beats.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x000, 0));
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));

  matrix_lsu_load_za_backpressure_status = 0x1100u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 2, 0, 0, 0, 2, 0));

  matrix_lsu_load_za_backpressure_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE
  return 0;
}
