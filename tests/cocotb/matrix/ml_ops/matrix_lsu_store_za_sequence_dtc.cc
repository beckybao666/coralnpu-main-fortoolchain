#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_store_za_sequence_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_store_za_sequence_status = 0x1000u;

  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, 0x014, 1));   // Source base 0x14000.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(10, 0x016, 1));  // Store base 0x16000.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(13, 0x017, 1));  // Boundary base 0x17000.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x000, 0));  // Ws/Wv = 0.
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);

  // 0: aligned ST1B, all bytes active.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x000, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 2, 0, 0, 2, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0x040, 0));
  matrix_lsu_store_za_sequence_status = 0x1200u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1B(10, 11, 0, 0, 2, 0));

  // 1: ST1H at +0x102, mixed predicate and three physical beats.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x040, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(1, 0x1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1H(1, 2, 1, 0, 1, 3, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0x081, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(1, 0x4));
  matrix_lsu_store_za_sequence_status = 0x1201u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1H(10, 11, 1, 0, 1, 3, 0));

  // 2: ST1W at +0x204, alternating active words and three beats.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x040, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(2, 0x1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 2, 2, 0, 2, 1, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0x081, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(2, 0x5));
  matrix_lsu_store_za_sequence_status = 0x1202u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(10, 11, 2, 0, 2, 1, 0));

  // 3: ST1D at +0x308, mixed predicate and three beats.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x030, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(3, 0x1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1D(1, 2, 3, 0, 1, 1, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0x061, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(3, 0x4));
  matrix_lsu_store_za_sequence_status = 0x1203u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1D(10, 11, 3, 0, 1, 1, 0));

  // 4: ST1Q at +0x410. Only the first two Q elements are active, so
  // the inactive trailing physical beat must be skipped.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x020, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(4, 0x1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1Q(1, 2, 4, 0, 2, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0x041, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(4, 0x2));
  matrix_lsu_store_za_sequence_status = 0x1204u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1Q(10, 11, 4, 0, 2, 0));

  // 5: vertical ST1W with a mixed predicate.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x0a0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(5, 0x1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 2, 5, 0, 1, 3, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0x140, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(5, 0x5));
  matrix_lsu_store_za_sequence_status = 0x1205u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(10, 11, 5, 0, 1, 3, 1));

  // 6: nonzero Ws participates in ZA routing but not in the memory AGU.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x011, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x300, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(6, 0x1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 2, 6, 0, 3, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0x603, 0));
  matrix_lsu_store_za_sequence_status = 0x1206u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1B(10, 11, 6, 0, 3, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x000, 0));

  // 7: all-inactive ST1B must not read ZA or access memory.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x380, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 0x1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 2, 7, 0, 13, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0x705, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 0x0));
  matrix_lsu_store_za_sequence_status = 0x1207u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1B(10, 11, 7, 0, 13, 0));

  // 8: only the valid lower DTCM beat is active. No request may be sent to
  // 0x18000, and the single accepted request must carry last=1.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x400, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(1, 0x1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 2, 1, 0, 14, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0xfe0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(1, 0x2));
  matrix_lsu_store_za_sequence_status = 0x1208u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1B(13, 11, 1, 0, 14, 0));

  // 9: unpredicated STR array-vector. Wv=MSRF[12]=5 and off4=3 select
  // array vector 8; the source and destination memory addresses use off4.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x005, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LDR_OFF(1, 0, 3));
  matrix_lsu_store_za_sequence_status = 0x1209u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_STR_OFF(10, 0, 3));

  matrix_lsu_store_za_sequence_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE
  return 0;
}
