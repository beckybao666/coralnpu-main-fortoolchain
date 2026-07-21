#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_load_prf_sequence_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_load_prf_sequence_status = 0x1000u;

  // MSRF R1-R8 are initialized by cocotb. This keeps the sequence focused on
  // PLDR and permits non-page-aligned bases that exercise DBus reassembly.
  matrix_lsu_load_prf_sequence_status = 0x1101u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(1, -256, 0));

  matrix_lsu_load_prf_sequence_status = 0x1102u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(2, -17, 1));

  matrix_lsu_load_prf_sequence_status = 0x1103u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(3, -1, 2));

  matrix_lsu_load_prf_sequence_status = 0x1104u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(4, 0, 3));

  matrix_lsu_load_prf_sequence_status = 0x1105u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(5, 1, 4));

  matrix_lsu_load_prf_sequence_status = 0x1106u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(6, 3, 5));

  matrix_lsu_load_prf_sequence_status = 0x1107u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(7, 128, 6));

  matrix_lsu_load_prf_sequence_status = 0x1108u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(8, 255, 7));

  matrix_lsu_load_prf_sequence_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE
  return 0;
}
