#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_load_zrf_protocol_fault_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_load_zrf_protocol_fault_status = 0x1000u;

  // MSRF[1] = 0x00015000: valid DTCM source base.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, MATRIX_FD_PAGE, 1));

  // Baseline transfer: two 256-bit beats, no injected Arb stall.
  matrix_lsu_load_zrf_protocol_fault_status = 0x1100u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 0, 3));

  // The cocotb monitor checks the real memory-ready wait on this transfer.
  matrix_lsu_load_zrf_protocol_fault_status = 0x1200u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 1, 9));

  // The full-system test observes the normal Arb acknowledge on this transfer.
  matrix_lsu_load_zrf_protocol_fault_status = 0x1300u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 2, 17));

  // MSRF[2] = 0x00020000, outside the 32-KiB DTCM at 0x10000..0x17fff.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x020, 1));
  matrix_lsu_load_zrf_protocol_fault_status = 0x1F00u;

  // Expected precise load access fault (mcause=5). This must not write Z23.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(2, 0, 23));

  // Keep younger scalar code side-effect free while the Matrix fault retires.
  asm volatile("1: j 1b\n" ::: "memory");
  __builtin_unreachable();
}
