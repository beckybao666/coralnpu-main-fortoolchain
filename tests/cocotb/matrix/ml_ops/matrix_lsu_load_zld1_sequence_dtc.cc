#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_load_zld1_sequence_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_load_zld1_sequence_status = 0x1000u;

  // XLIM/MLIM is a custom1 instruction in the conflict-free encoding.
  // R1 is the common base. Rm is scaled by the ZLD1 element width.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_XLIM(1, 0x014, 1));  // R1 = 0x00014000
  MATRIX_EMIT_WORD(MATRIX_ENCODE_XLIM(2, 0x603, 0));  // B: +0x603
  MATRIX_EMIT_WORD(MATRIX_ENCODE_XLIM(3, 0x2e0, 0));  // H: +0x5c0
  MATRIX_EMIT_WORD(MATRIX_ENCODE_XLIM(4, 0x201, 0));  // W: +0x804
  MATRIX_EMIT_WORD(MATRIX_ENCODE_XLIM(5, 0x1a0, 0));  // D: +0xd00
  MATRIX_EMIT_WORD(MATRIX_ENCODE_XLIM(6, 0x940, 0));  // B: +0x940
  MATRIX_EMIT_WORD(MATRIX_ENCODE_XLIM(7, 0x540, 0));  // H: +0xa80
  MATRIX_EMIT_WORD(MATRIX_ENCODE_XLIM(8, 0x2c0, 0));  // W: +0xb00
  MATRIX_EMIT_WORD(MATRIX_ENCODE_XLIM(9, 0x180, 0));  // D: +0xc00

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x3));
  matrix_lsu_load_zld1_sequence_status = 0x1101u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(1, 2, 0, 4));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(1, 0x4));
  matrix_lsu_load_zld1_sequence_status = 0x1102u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1H(1, 3, 1, 5));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(2, 0x5));
  matrix_lsu_load_zld1_sequence_status = 0x1103u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1W(1, 4, 2, 6));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(3, 0x2));
  matrix_lsu_load_zld1_sequence_status = 0x1104u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1D(1, 5, 3, 7));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(4, 0x1));
  matrix_lsu_load_zld1_sequence_status = 0x1105u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(1, 6, 4, 8));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(5, 0x0));
  matrix_lsu_load_zld1_sequence_status = 0x1106u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1H(1, 7, 5, 9));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(6, 0x5));
  matrix_lsu_load_zld1_sequence_status = 0x1107u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1W(1, 8, 6, 10));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 0x4));
  matrix_lsu_load_zld1_sequence_status = 0x1108u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1D(1, 9, 7, 11));

  matrix_lsu_load_zld1_sequence_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE
  return 0;
}
