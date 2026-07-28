#include <stdint.h>

#include "matrix_instr_encoding.h"
#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

#define WORD_ZERO 0x7600002bu
#define WORD_MPAUSE 0x08000073u
#define MAGIC 0xc0dec0deu

#define EMIT(word) MATRIX_EMIT_WORD(word)

#define ENC_XLIM(rd, imm, hi) \
  (((0x3c) << 25) | (((imm) & 0xfff) << 13) | (((hi) & 1) << 12) | \
   (((rd) & 0x1f) << 7) | 0x2b)
#define ENC_PLDR(rn, imm, pt) \
  (((0x12) << 27) | (((imm) & 0x1ff) << 18) | (((pt) & 0xf) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)
#define ENC_ZLDR(rn, imm, zt) \
  (((0x11) << 27) | (((imm) & 0x1ff) << 18) | (((zt) & 0x1f) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)
#define ENC_ZLD1(f, rn, rm, pg, zt) \
  (((f) << 27) | (((rm) & 0x1f) << 22) | (((zt) & 0x1f) << 17) | \
   (((pg) & 7) << 13) | (((rn) & 0x1f) << 7) | 0x5b)
#define ENC_ZST1(f, rn, rm, pg, zt) \
  (((f) << 27) | (((rm) & 0x1f) << 22) | (((zt) & 0x1f) << 17) | \
   (((pg) & 7) << 13) | (((rn) & 0x1f) << 7) | 0x5b)
#define ENC_LD1(f, rn, rm, pg, rs, tile, vertical) \
  (((f) << 27) | (((rm) & 0x1f) << 22) | (((tile) & 0xf) << 18) | \
   (((pg) & 7) << 15) | (((rs) & 3) << 13) | (((vertical) & 1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)
#define ENC_ST1(f, rn, rm, pg, rs, tile, vertical) \
  (((f) << 27) | (((rm) & 0x1f) << 22) | (((tile) & 0xf) << 18) | \
   (((pg) & 7) << 15) | (((rs) & 3) << 13) | (((vertical) & 1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define ENC_LD1B(rn, rm, pg, rs, tile, v) ENC_LD1(0x01, rn, rm, pg, rs, tile, v)
#define ENC_LD1H(rn, rm, pg, rs, tile, v) ENC_LD1(0x03, rn, rm, pg, rs, tile, v)
#define ENC_LD1W(rn, rm, pg, rs, tile, v) ENC_LD1(0x05, rn, rm, pg, rs, tile, v)
#define ENC_LD1D(rn, rm, pg, rs, tile, v) ENC_LD1(0x02, rn, rm, pg, rs, tile, v)
#define ENC_LD1Q(rn, rm, pg, rs, tile, v) ENC_LD1(0x04, rn, rm, pg, rs, tile, v)
#define ENC_ST1B(rn, rm, pg, rs, tile, v) ENC_ST1(0x07, rn, rm, pg, rs, tile, v)
#define ENC_ST1H(rn, rm, pg, rs, tile, v) ENC_ST1(0x09, rn, rm, pg, rs, tile, v)
#define ENC_ST1W(rn, rm, pg, rs, zada, slice, v) \
  MATRIX_ENCODE_ST1W(rn, rm, pg, rs, zada, slice, v)
#define ENC_ST1D(rn, rm, pg, rs, tile, v) ENC_ST1(0x08, rn, rm, pg, rs, tile, v)
#define ENC_ST1Q(rn, rm, pg, rs, tile, v) ENC_ST1(0x0a, rn, rm, pg, rs, tile, v)

#define ENC_ZLD1B(rn, rm, pg, zt) ENC_ZLD1(0x0d, rn, rm, pg, zt)
#define ENC_ZLD1H(rn, rm, pg, zt) ENC_ZLD1(0x0e, rn, rm, pg, zt)
#define ENC_ZLD1W(rn, rm, pg, zt) ENC_ZLD1(0x0f, rn, rm, pg, zt)
#define ENC_ZLD1D(rn, rm, pg, zt) ENC_ZLD1(0x10, rn, rm, pg, zt)
#define ENC_ZST1B(rn, rm, pg, zt) ENC_ZST1(0x13, rn, rm, pg, zt)
#define ENC_ZST1H(rn, rm, pg, zt) ENC_ZST1(0x14, rn, rm, pg, zt)
#define ENC_ZST1W(rn, rm, pg, zt) ENC_ZST1(0x15, rn, rm, pg, zt)
#define ENC_ZST1D(rn, rm, pg, zt) ENC_ZST1(0x16, rn, rm, pg, zt)
#define ENC_ZSTR(rn, imm, zt) \
  (((0x17) << 27) | (((imm) & 0x1ff) << 18) | (((zt) & 0x1f) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)
#define ENC_PSTR(rn, imm, pt) \
  (((0x18) << 27) | (((imm) & 0x1ff) << 18) | (((pt) & 7) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)
#define ENC_LDR(rn, rm) (((0x06) << 27) | (((rm) & 0x1f) << 22) | (((rn) & 0x1f) << 7) | 0x5b)
#define ENC_STR(rn, rm) (((0x0c) << 27) | (((rm) & 0x1f) << 22) | (((rn) & 0x1f) << 7) | 0x5b)

extern "C" {
__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_instruction_coverage_status = 0;
__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_instruction_coverage_start = 0;
__attribute__((used, aligned(32))) volatile uint32_t
    matrix_compute_lsu_instruction_coverage_group_id = 0;
}

static inline void Gap() {
  asm volatile(".rept 16\n nop\n .endr\n" ::: "memory");
}

// Forty compact templates are repeated across forty ELF groups. The template
// table is intentionally mixed: every case has a protocol-visible operation,
// and the complete table covers all supported-current manifest instructions.
static inline void RunTemplate(uint32_t id) {
  switch (id % 40u) {
    case 0: EMIT(ENC_XLIM(20, 0x015, 1)); EMIT(MATRIX_ENCODE_PSET(7, 3)); EMIT(ENC_ZLDR(3, 0, 0)); EMIT(MATRIX_WORD_FMOPAS); EMIT(ENC_ST1W(10, 16, 7, 0, 0, 0, 0)); break;
    case 1: EMIT(MATRIX_ENCODE_PSET(5, 5)); EMIT(ENC_PLDR(1, 0, 2)); EMIT(ENC_PSTR(11, 0, 2)); break;
    case 2: EMIT(ENC_ZLDR(3, 1, 8)); EMIT(ENC_ZSTR(12, 1, 8)); break;
    case 3: EMIT(ENC_ZLD1B(15, 16, 7, 1)); EMIT(ENC_ZST1B(17, 16, 7, 1)); break;
    case 4: EMIT(ENC_ZLD1H(15, 16, 7, 2)); EMIT(ENC_ZST1H(17, 16, 7, 2)); break;
    case 5: EMIT(ENC_ZLD1W(15, 16, 7, 3)); EMIT(ENC_ZST1W(17, 16, 7, 3)); break;
    case 6: EMIT(ENC_ZLD1D(15, 16, 7, 4)); EMIT(ENC_ZST1D(17, 16, 7, 4)); break;
    case 7: EMIT(ENC_LD1B(8, 16, 7, 0, 1, 0)); EMIT(ENC_ST1B(10, 16, 7, 0, 1, 0)); break;
    case 8: EMIT(ENC_LD1H(8, 16, 7, 0, 1, 1)); EMIT(ENC_ST1H(10, 16, 7, 0, 1, 1)); break;
    case 9: EMIT(ENC_LD1W(8, 16, 7, 0, 1, 0)); EMIT(ENC_ST1W(10, 16, 7, 0, 0, 1, 0)); break;
    case 10: EMIT(ENC_LD1D(8, 16, 7, 0, 1, 1)); EMIT(ENC_ST1D(10, 16, 7, 0, 1, 1)); break;
    case 11: EMIT(ENC_LD1Q(8, 16, 7, 0, 1, 0)); EMIT(ENC_ST1Q(10, 16, 7, 0, 1, 0)); break;
    case 12: EMIT(ENC_LDR(8, 16)); EMIT(ENC_STR(10, 16)); break;
    case 13: EMIT(MATRIX_WORD_MOVA_T2V_B_SINGLE); EMIT(MATRIX_WORD_MOVA_V2T_B_SINGLE); break;
    case 14: EMIT(MATRIX_WORD_MOVA_T2V_H_SINGLE); EMIT(MATRIX_WORD_MOVA_V2T_H_SINGLE); break;
    case 15: EMIT(MATRIX_WORD_MOVA_T2V_S_SINGLE); EMIT(MATRIX_WORD_MOVA_V2T_S_SINGLE); break;
    case 16: EMIT(MATRIX_WORD_MOVA_T2V_D_SINGLE); EMIT(MATRIX_WORD_MOVA_V2T_D_SINGLE); break;
    case 17: EMIT(MATRIX_WORD_MOVA_T2V_B_4R); EMIT(MATRIX_WORD_MOVA_V2T_B_4R); break;
    case 18: EMIT(MATRIX_WORD_MOVA_T2V_H_4R); EMIT(MATRIX_WORD_MOVA_V2T_H_4R); break;
    case 19: EMIT(MATRIX_WORD_MOVA_T2V_S_4R); EMIT(MATRIX_WORD_MOVA_V2T_S_4R); break;
    case 20: EMIT(MATRIX_WORD_MOVA_T2V_D_4R); EMIT(MATRIX_WORD_MOVA_V2T_D_4R); break;
    case 21: EMIT(WORD_ZERO); EMIT(MATRIX_WORD_FMOPAS); EMIT(MATRIX_WORD_FMOPAS); break;
    case 22: EMIT(MATRIX_WORD_FMOPAS); EMIT(MATRIX_WORD_FMOPSS); break;
    case 23: EMIT(MATRIX_WORD_SMOPA_4WAY); EMIT(MATRIX_WORD_SMOPS_4WAY); break;
    case 24: EMIT(MATRIX_WORD_FDOT_2V); EMIT(MATRIX_WORD_FDOT_4V); break;
    case 25: EMIT(MATRIX_WORD_FMLA_FP32_2V); EMIT(MATRIX_WORD_FMLA_FP32_4V); break;
    case 26: EMIT(MATRIX_WORD_FMLAL_2V); EMIT(MATRIX_WORD_FMLAL_4V); break;
    case 27: EMIT(MATRIX_WORD_SDOT_2V); EMIT(MATRIX_WORD_SDOT_4V); break;
    case 28: EMIT(MATRIX_WORD_UDOT_2V); EMIT(MATRIX_WORD_UDOT_4V); break;
    case 29: EMIT(MATRIX_WORD_SMLAL_2V); EMIT(MATRIX_WORD_SMLAL_4V); break;
    case 30: EMIT(MATRIX_WORD_SMLALL_2V); EMIT(MATRIX_WORD_SMLALL_4V); break;
    case 31: EMIT(MATRIX_WORD_UMLAL_2V); EMIT(MATRIX_WORD_UMLAL_4V); break;
    case 32: EMIT(MATRIX_WORD_UMLALL_2V); EMIT(MATRIX_WORD_UMLALL_4V); break;
    case 33: EMIT(MATRIX_WORD_MOVA_A2V_4R); EMIT(MATRIX_WORD_MOVA_V2A_4R); break;
    case 34: EMIT(MATRIX_ENCODE_PSET(6, 1)); EMIT(ENC_ZLD1B(15, 16, 6, 29)); EMIT(MATRIX_WORD_FMOPAS); EMIT(ENC_ST1B(13, 16, 6, 0, 2, 0)); break;
    case 35: EMIT(WORD_ZERO); EMIT(MATRIX_WORD_FMOPAS); EMIT(ENC_ST1W(10, 16, 7, 0, 0, 0, 0)); break;
    case 36: EMIT(ENC_ZLDR(3, 0, 28)); EMIT(MATRIX_WORD_FMOPAS); EMIT(ENC_ST1B(13, 16, 7, 0, 0, 0)); break;
    case 37: EMIT(ENC_LD1W(8, 16, 7, 0, 1, 0)); EMIT(MATRIX_WORD_FMOPAS); EMIT(ENC_ST1W(10, 16, 7, 0, 1, 0, 0)); break;
    case 38: EMIT(ENC_ZLD1B(15, 16, 7, 20)); EMIT(MATRIX_WORD_MOVA_T2V_B_SINGLE); EMIT(MATRIX_WORD_MOVA_V2T_B_SINGLE); break;
    default: EMIT(MATRIX_ENCODE_PSET(6, 1)); EMIT(ENC_ZLD1B(15, 16, 6, 29)); EMIT(MATRIX_WORD_FMOPAS); EMIT(ENC_ST1B(13, 16, 6, 0, 2, 0)); break;
  }
}

extern "C" int main() {
  matrix_compute_lsu_instruction_coverage_status = 0x1000u;
  while (matrix_compute_lsu_instruction_coverage_start != MAGIC) {
    asm volatile("nop\n" ::: "memory");
  }
  const uint32_t group = matrix_compute_lsu_instruction_coverage_group_id;
  for (uint32_t case_id = 0; case_id < 8u; ++case_id) {
    matrix_compute_lsu_instruction_coverage_status =
        0x11000000u | ((group & 0xffu) << 8) | case_id;
    RunTemplate(group + case_id * 5u);
    Gap();
  }
  matrix_compute_lsu_instruction_coverage_status = 0x2000u;
  EMIT(WORD_MPAUSE);
  return 0;
}
