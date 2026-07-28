#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_stage3_waw_war_status = 0;

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_stage3_waw_war_start = 0;

}  // extern "C"

static inline void MatrixCaseGap() {
  asm volatile(".rept 64\n"
               "nop\n"
               ".endr\n" ::: "memory");
}

extern "C" int main() {
  matrix_compute_lsu_stage3_waw_war_status = 0x1000u;
  while (matrix_compute_lsu_stage3_waw_war_start != 0xC0DEC0DEu) {
    asm volatile("nop\n" ::: "memory");
  }

  // WAW-P0: PLDR P2(A) -> PLDR P2(B).
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(1, 0, 2));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(2, 0, 2));
  MatrixCaseGap();

  // WAW-P1: PSET P3(A) -> PLDR P3(B).
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(3, 5));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(2, 0, 3));
  MatrixCaseGap();

  // WAW-Z0: ZLDR Z8(A) -> ZLDR Z8(B).
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(3, 0, 8));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(4, 0, 8));
  MatrixCaseGap();

  // Prepare ZA.B slice 5 with A, then test MOVA T2V Z10(A) -> ZLDR Z10(B).
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(8, 16, 7, 0, 5, 0));
  MatrixCaseGap();
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MOVA_T2V_B(10, 7, 0, 0, 5));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(4, 0, 10));
  MatrixCaseGap();

  // Prepare ZA.B slice 6 with B, then test ZLDR Z11(A) -> MOVA T2V Z11(B).
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(9, 16, 7, 0, 6, 0));
  MatrixCaseGap();
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(3, 0, 11));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MOVA_T2V_B(11, 7, 0, 0, 6));
  MatrixCaseGap();

  // WAW-A0: two loads write the same ZA.B slice; observer must see B.
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(8, 16, 7, 0, 1, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(9, 16, 7, 0, 1, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MOVA_T2V_B(20, 7, 0, 0, 1));
  MatrixCaseGap();

  // WAW-A1: two accumulating FMOPAS operations on ZA0.S.
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(10, 16, 7, 0, 0, 0, 0));
  MatrixCaseGap();

  // WAW-A2: FMOPAS writes ZA1, then XZEROT overwrites all ZA state.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 1));
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1B(11, 16, 7, 0, 0, 0));
  MatrixCaseGap();

  // WAR-Z0: MOVA reads old Z16, then ZLDR overwrites Z16.
  MATRIX_EMIT_WORD(0x31038A2Bu);  // MOVA V2T B single: Z16 -> ZA.B slice 5.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(4, 0, 16));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MOVA_T2V_B(21, 7, 0, 0, 5));
  MatrixCaseGap();

  // WAR-Z1: ZSTR snapshots old Z17 before ZLDR writes the new value.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZSTR(6, 0, 17));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(4, 0, 17));
  MatrixCaseGap();

  // WAR-P0: ZST1B snapshots old P4 before PLDR overwrites P4.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZST1B(7, 16, 4, 18));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(2, 0, 4));
  MatrixCaseGap();

  // WAR-A0: ST1B reads old ZA.B slice 2 before XZEROT writes ZA.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(8, 16, 7, 0, 2, 0));
  MatrixCaseGap();
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1B(13, 16, 7, 0, 2, 0));
  MATRIX_EMIT_WORD(MATRIX_WORD_ZERO_TILES);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MOVA_T2V_B(22, 7, 0, 0, 2));
  MatrixCaseGap();

  // OVL-0: independent LSU and Compute instructions may be in flight together.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(15, 16, 7, 23));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 2));
  MatrixCaseGap();

  // OVL-1: producer -> independent LOAD -> dependent consumer.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PLDR(14, 0, 5));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(15, 0, 24));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(15, 16, 5, 25));
  MatrixCaseGap();

  // OVL-2: Compute -> independent LOAD -> Compute. The second Compute still
  // observes the intentionally conservative global ZA lock.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(15, 0, 26));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 1));
  MatrixCaseGap();

  // IND-P: P7 is busy, but a consumer of P6 must not be falsely blocked.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 6, 6, 31, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(15, 16, 6, 27));
  MatrixCaseGap();

  // IND-Z: Z28 is busy, but Compute reads only independent Z29.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(15, 0, 28));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(29, 6, 6, 29, 2));
  MatrixCaseGap();

  // IND-M: R20 is busy, but ZLDR reads independent R21.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 6, 6, 31, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MLIM(20, 0x015, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(21, 0, 29));
  MatrixCaseGap();

  // ZA-GLOBAL: different ZA.B slices still obey the agreed global ZA lock.
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(8, 16, 6, 0, 3, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(9, 16, 6, 0, 4, 0));

  matrix_compute_lsu_stage3_waw_war_status = 0x2000u;
  MATRIX_EMIT_WORD(0x08000073u);  // MPAUSE.
  return 0;
}
