#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_store_zrf_prf_sequence_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_store_zrf_prf_sequence_status = 0x1000u;

  // Source vectors start at 0x14000 and predicate payloads at 0x14200.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, 0x014, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(3, 0x014, 1));

  // Scalar-plus-scalar ZST1 destination base and scaled offsets.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(10, 0x016, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x003, 0));   // B: +0x003.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(4, 0x043, 0));   // H: +0x086.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(5, 0x042, 0));   // W: +0x108.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(6, 0x031, 0));   // D: +0x188.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(7, 0x225, 0));   // B: +0x225.

  // Cocotb initializes non-page-aligned R11/R12 before execution. Two MLIM
  // writes cannot be used to concatenate high and low address fragments.

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));  // All active.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(2, 0x5));  // Mixed W predicate.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(5, 0x0));  // All inactive.

  // ZLDR -> ZST1B: directed ZRF RAW with no scalar instruction in between.
  matrix_lsu_store_zrf_prf_sequence_status = 0x1100u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 0, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZST1B(10, 2, 0, 1));

  // PLDR -> ZST1H: directed PRF RAW. Z2 is loaded first and already stable.
  matrix_lsu_store_zrf_prf_sequence_status = 0x1200u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 1, 2));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(3, 64, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZST1H(10, 4, 1, 2));

  // ZLDR -> ZST1W: mixed P2 mask and another directed ZRF RAW.
  matrix_lsu_store_zrf_prf_sequence_status = 0x1300u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 2, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZST1W(10, 5, 2, 3));

  // PLDR -> ZST1D: mixed loaded predicate and directed PRF RAW.
  matrix_lsu_store_zrf_prf_sequence_status = 0x1400u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 3, 4));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(3, 65, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZST1D(10, 6, 3, 4));

  // Full-vector, unpredicated and unaligned ZRF store.
  matrix_lsu_store_zrf_prf_sequence_status = 0x1500u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(1, 4, 5));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZSTR(11, 1, 5));

  // Full 64-bit predicate store crossing a 32-byte DBus boundary.
  matrix_lsu_store_zrf_prf_sequence_status = 0x1600u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(3, 66, 4));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSTR(12, 1, 4));

  // All-inactive predicated store: no memory request, but normal ROB done.
  matrix_lsu_store_zrf_prf_sequence_status = 0x1700u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZST1B(10, 7, 5, 1));

  matrix_lsu_store_zrf_prf_sequence_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE
  return 0;
}
