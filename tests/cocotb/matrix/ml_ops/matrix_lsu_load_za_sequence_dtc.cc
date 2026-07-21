#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_lsu_load_za_sequence_status = 0;

}  // extern "C"

extern "C" int main() {
  matrix_lsu_load_za_sequence_status = 0x1000u;

  // Reproducible randomized address layout (seed 0x7145). The addresses are
  // baked into the ELF because MLIM and LD1 are literal instruction words.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(1, 0x014, 1));  // R1  = 0x00014000
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x040, 0));  // B   = 0x00014040
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(3, 0x2e0, 0));  // H   = 0x000145c0
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(4, 0x270, 0));  // W   = 0x000149c0
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(5, 0x1a0, 0));  // D   = 0x00014d00
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(6, 0x10c, 0));  // Q   = 0x000150c0
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(8, 0x900, 0));  // B   = 0x00014900
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(9, 0x520, 0));  // W/V = 0x00015480

  // LDR uses Xn + off4 * 64 bytes. The final LD1B starts at the last valid
  // 32-byte DTCM beat; its second 32-byte beat is outside DTCM.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(7, 0x016, 1));   // 0x00016000
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(10, 0x017, 1));  // 0x00017000
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(11, 0xfe0, 0));  // +0x00000fe0

  // Rs/Rv encoding zero maps to MSRF[12]. Start from a known-empty ZA.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x000, 0));
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);

  // Prefill ZA0H.B slice 12 with nonzero data. The next masked /Z load writes
  // the same destination, so inactive bytes must become zero, not retain this.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));
  matrix_lsu_load_za_sequence_status = 0x1101u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 2, 0, 0, 12, 0));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x3c0, 0));  // B = 0x000143c0
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x4));       // 0x00ff repeating
  matrix_lsu_load_za_sequence_status = 0x1102u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 2, 0, 0, 12, 0));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x4));
  matrix_lsu_load_za_sequence_status = 0x1103u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1H(1, 3, 0, 0, 1, 3, 0));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x5));
  matrix_lsu_load_za_sequence_status = 0x1104u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 4, 0, 0, 2, 2, 0));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x4));
  matrix_lsu_load_za_sequence_status = 0x1105u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1D(1, 5, 0, 0, 1, 1, 0));

  // PSET's available patterns cannot produce a mixed Q predicate while also
  // keeping both 256-bit beats active, so Q remains an all-active baseline.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));
  matrix_lsu_load_za_sequence_status = 0x1106u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1Q(1, 6, 0, 0, 2, 0));

  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x4));
  matrix_lsu_load_za_sequence_status = 0x1107u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 9, 0, 0, 1, 3, 1));

  // LDR is unpredicated. off4=7 gives 0x16000 + 7*64 = 0x161c0.
  matrix_lsu_load_za_sequence_status = 0x1108u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LDR_OFF(7, 0, 7));

  // Exercise the byte-alternating predicate pattern on a dedicated slice.
  // The later all-inactive /Z load targets the same slice, proving that it
  // clears previously written nonzero bytes instead of preserving them.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x280, 0));  // B = 0x00014280
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x3));       // 0x5555 repeating
  matrix_lsu_load_za_sequence_status = 0x1109u;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 2, 0, 0, 13, 0));

  // Byte loads have no element-alignment requirement. This address is also
  // intentionally unaligned to the 32-byte memory-request beat.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x603, 0));  // B = 0x00014603
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));
  matrix_lsu_load_za_sequence_status = 0x110au;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 2, 0, 0, 15, 0));

  // Rm is scaled by the four-byte LD1W element size: 0x201 * 4 = 0x804.
  // 0x14804 is element-aligned but deliberately not 32-byte-beat-aligned.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(4, 0x201, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));
  matrix_lsu_load_za_sequence_status = 0x110bu;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1W(1, 4, 0, 0, 3, 1, 0));

  // Rs encoding zero selects MSRF[12]. A nonzero Ws value must participate in
  // ZA routing without changing the memory AGU: effective slice = 17 + 3 = 20,
  // while the memory address remains R1 + R8 = 0x00014900.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x011, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x1));
  matrix_lsu_load_za_sequence_status = 0x110cu;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 8, 0, 0, 3, 0));

  // LDR uses the same MSRF[12] port as Wv. Its off4 participates in both
  // independent calculations: memory = R7 + 2*64, ZA slice = 21 + 2 = 23.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x015, 0));
  matrix_lsu_load_za_sequence_status = 0x110du;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LDR_OFF(7, 0, 2));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(12, 0x000, 0));

  // Pg is entirely inactive. /Z must clear the slice written by pattern 3,
  // and inactive elements must not generate memory requests.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(2, 0x280, 0));  // B = 0x00014280
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x0));
  matrix_lsu_load_za_sequence_status = 0x110eu;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(1, 2, 0, 0, 13, 0));

  // PSET pattern 2 activates bytes 0..31 and deactivates bytes 32..63.
  // Therefore only 0x17fe0 may be accessed. A request to 0x18000 would be an
  // inactive-element access and would raise a DTCM access fault.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(0, 0x2));
  matrix_lsu_load_za_sequence_status = 0x110fu;
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(10, 11, 0, 0, 14, 0));

  matrix_lsu_load_za_sequence_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE
  return 0;
}
