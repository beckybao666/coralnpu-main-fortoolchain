#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_mixed_load_hazard_status = 0;

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_mixed_load_hazard_start = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_mixed_load_hazard_status = 0x1000u;
  while (matrix_lsu_mixed_load_hazard_start != 0xC0DEC0DEu) {
    asm volatile("nop\n" ::: "memory");
  }

  // Start from a known ZA state. Cocotb initializes all address MSRFs and
  // source data before releasing the start gate above.
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);

  // PRF RAW: each consumer must wait for the immediately preceding PLDR.
  matrix_lsu_mixed_load_hazard_status = 0x1101u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(1, 0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(2, 0, 0, 0, 1, 0));

  matrix_lsu_mixed_load_hazard_status = 0x1102u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(3, 0, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1W(4, 0, 1, 4));

  matrix_lsu_mixed_load_hazard_status = 0x1103u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(5, 0, 7));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(6, 0, 7, 5));

  // PRF WAW followed immediately by a RAW consumer of the younger value.
  matrix_lsu_mixed_load_hazard_status = 0x1201u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(7, 0, 2));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(8, 0, 2));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1H(9, 0, 2, 6));

  matrix_lsu_mixed_load_hazard_status = 0x1202u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(10, 0, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(11, 0, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(13, 0, 3, 0, 2, 0));

  // ZRF WAW: same-type and cross-type producer pairs.
  matrix_lsu_mixed_load_hazard_status = 0x1301u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(14, 0, 8));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(15, 0, 8));

  matrix_lsu_mixed_load_hazard_status = 0x1302u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(16, 0, 0, 9));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(17, 0, 9));

  matrix_lsu_mixed_load_hazard_status = 0x1303u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(18, 0, 10));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1W(19, 0, 1, 10));

  // ZA WAW: both instructions target the same physical horizontal B slice.
  matrix_lsu_mixed_load_hazard_status = 0x1401u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(20, 0, 0, 0, 5, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(21, 0, 1, 0, 5, 0));

  // Independent mixed loads check that unrelated destinations still progress.
  matrix_lsu_mixed_load_hazard_status = 0x1501u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(22, 0, 5));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(23, 0, 15));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(24, 0, 0, 0, 7, 0));

  // Selective blocking: the independent ZLDR must dispatch while P6 is busy,
  // whereas the following ZLD1B consumer must wait for PLDR P6 to retire.
  matrix_lsu_mixed_load_hazard_status = 0x1601u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(25, 0, 6));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(26, 0, 20));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(27, 0, 6, 21));

  matrix_lsu_mixed_load_hazard_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE
  return 0;
}
