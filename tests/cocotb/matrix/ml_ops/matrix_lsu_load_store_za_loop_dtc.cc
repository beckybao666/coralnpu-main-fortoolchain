#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_load_store_za_loop_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_load_store_za_loop_status = 0x1000u;

  // Memory addresses use MSRF[Rn] + MSRF[Rm] * 4 for LD1W/ST1W.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, 0x014, 1));   // Source base 0x14000.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x000, 0));   // Row 0 offset 0x00.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(3, 0x010, 0));   // Row 1 offset 0x40.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(10, 0x016, 1));  // Output base 0x16000.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x000, 0));  // Ws = 0.

  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));  // P0: all active.

  matrix_lsu_load_store_za_loop_status = 0x1100u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 2, 0, 0, 0, 0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 3, 0, 0, 0, 1, 0));

  matrix_lsu_load_store_za_loop_status = 0x1200u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(10, 2, 0, 0, 0, 0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(10, 3, 0, 0, 0, 1, 0));

  matrix_lsu_load_store_za_loop_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE
  return 0;
}
