#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

#ifndef MATRIX_ENCODE_FMOPAS
#define MATRIX_ENCODE_FMOPAS(zn, pm, pn, zm, zada) \
  (((0x04) << 25) | (((zn) & 0x1f) << 20) | (((pm) & 0x7) << 17) | \
   (((pn) & 0x7) << 14) | (((zm) & 0x1f) << 9) | (((zada) & 0x3) << 7) | \
   0x2b)
#endif

#ifndef MATRIX_ENCODE_ZLD1B
#define MATRIX_ENCODE_ZLD1B(rn, rm, pg, zt) \
  (((0x0d) << 27) | (((rm) & 0x1f) << 22) | (((zt) & 0x1f) << 17) | \
   (((pg) & 0x7) << 13) | (((rn) & 0x1f) << 7) | 0x5b)
#endif

#ifndef MATRIX_ENCODE_ZST1B
#define MATRIX_ENCODE_ZST1B(rn, rm, pg, zt) \
  (((0x13) << 27) | (((rm) & 0x1f) << 22) | (((zt) & 0x1f) << 17) | \
   (((pg) & 0x7) << 13) | (((rn) & 0x1f) << 7) | 0x5b)
#endif

#ifndef MATRIX_ENCODE_ST1B
#define MATRIX_ENCODE_ST1B(rn, rm, pg, rs, slice4, vertical) \
  (((0x07) << 27) | (((rm) & 0x1f) << 22) | (((slice4) & 0xf) << 18) | \
   (((pg) & 0x7) << 15) | (((rs) & 0x3) << 13) | \
   (((vertical) & 0x1) << 12) | (((rn) & 0x1f) << 7) | 0x5b)
#endif

// Keep the encoding aligned with the Stage-2/Stage-3 Python monitors.
#define MATRIX_STAGE6_WORD_ZERO 0x7600002bu
#define MATRIX_STAGE6_WORD_MPAUSE 0x08000073u
#define MATRIX_STAGE6_START_MAGIC 0xc0dec0deu

extern "C" {

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_stage6_mixed_status = 0;

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_stage6_mixed_start = 0;

__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_stage6_mixed_group_id = 0;

}  // extern "C"

static inline void MatrixStage6Gap() {
  asm volatile(".rept 24\n"
               "nop\n"
               ".endr\n" ::: "memory");
}

static inline void MatrixStage6Case0() {
  MATRIX_EMIT_WORD(MATRIX_STAGE6_WORD_ZERO);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(3, 0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(4, 0, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(0, 7, 7, 1, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(10, 16, 7, 0, 0, 0, 0));
}

static inline void MatrixStage6Case1() {
  MATRIX_EMIT_WORD(MATRIX_STAGE6_WORD_ZERO);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(6, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(5, 16, 6, 2));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(8, 16, 6, 0, 1, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(2, 6, 6, 2, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1B(11, 16, 6, 0, 1, 0));
}

static inline void MatrixStage6Case2() {
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(6, 0, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(3, 7, 7, 3, 2));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(12, 16, 7, 0, 2, 0, 0));
}

static inline void MatrixStage6Case3() {
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(8, 16, 7, 0, 2, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_LD1B(9, 16, 7, 0, 2, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_MOVA_T2V_B(4, 7, 0, 0, 2));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(4, 0, 4));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1B(13, 16, 7, 0, 2, 0));
}

static inline void MatrixStage6Case4() {
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(3, 0, 30));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(4, 0, 31));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(30, 7, 7, 31, 1));
  MATRIX_EMIT_WORD(MATRIX_STAGE6_WORD_ZERO);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1B(14, 16, 7, 0, 0, 0));
}

static inline void MatrixStage6Case5() {
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(5, 5));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLD1B(15, 16, 5, 5));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZST1B(17, 16, 5, 5));
}

static inline void MatrixStage6Case6() {
  MATRIX_EMIT_WORD(MATRIX_STAGE6_WORD_ZERO);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(3, 0, 6));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(4, 0, 7));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(5, 0, 8));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(6, 7, 7, 7, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(8, 7, 7, 7, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(18, 16, 7, 0, 0, 0, 0));
}

static inline void MatrixStage6Case7() {
  MATRIX_EMIT_WORD(MATRIX_STAGE6_WORD_ZERO);
  MATRIX_EMIT_WORD(MATRIX_ENCODE_PSET(7, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(3, 0, 9));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ZLDR(4, 0, 10));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(9, 7, 7, 10, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(9, 7, 7, 10, 1));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(9, 7, 7, 10, 2));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_FMOPAS(9, 7, 7, 10, 3));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(19, 16, 7, 0, 0, 0, 0));
  MATRIX_EMIT_WORD(MATRIX_ENCODE_ST1W(20, 16, 7, 0, 1, 0, 0));
}

static inline void MatrixStage6RunVariant(uint32_t variant) {
  switch (variant & 7u) {
    case 0: MatrixStage6Case0(); break;
    case 1: MatrixStage6Case1(); break;
    case 2: MatrixStage6Case2(); break;
    case 3: MatrixStage6Case3(); break;
    case 4: MatrixStage6Case4(); break;
    case 5: MatrixStage6Case5(); break;
    case 6: MatrixStage6Case6(); break;
    default: MatrixStage6Case7(); break;
  }
}

extern "C" int main() {
  matrix_compute_lsu_stage6_mixed_status = 0x1000u;
  while (matrix_compute_lsu_stage6_mixed_start != MATRIX_STAGE6_START_MAGIC) {
    asm volatile("nop\n" ::: "memory");
  }

  uint32_t group = matrix_compute_lsu_stage6_mixed_group_id;
  uint32_t case_count = group < 20u ? 5u : 8u;
  for (uint32_t case_id = 0; case_id < case_count; ++case_id) {
    matrix_compute_lsu_stage6_mixed_status =
        0x11000000u | ((group & 0xffu) << 8) | case_id;
    MatrixStage6RunVariant(group + case_id);
    MatrixStage6Gap();
  }

  matrix_compute_lsu_stage6_mixed_status = 0x2000u;
  MATRIX_EMIT_WORD(MATRIX_STAGE6_WORD_MPAUSE);
  return 0;
}
