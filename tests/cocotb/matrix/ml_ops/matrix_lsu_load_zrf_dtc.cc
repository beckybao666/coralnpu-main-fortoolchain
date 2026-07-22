#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t matrix_lsu_load_zrf_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_load_zrf_status = 0x1000u;

  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, MATRIX_FD_PAGE, 1));

  matrix_lsu_load_zrf_status = 0x1100u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 0, 4));

  matrix_lsu_load_zrf_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE: halt without breakpoint fault.
  return 0;
}
