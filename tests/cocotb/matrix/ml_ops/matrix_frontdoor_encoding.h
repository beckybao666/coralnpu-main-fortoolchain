#pragma once

#include <stdint.h>

#define MATRIX_FD_BASE_ADDR 0x00015000
#define MATRIX_FD_PAGE      0x015

#define MATRIX_FD_TRANSPORT_IN_OFF   0x000
#define MATRIX_FD_TRANSPORT_OUT_OFF  0x100
#define MATRIX_FD_LHS_OFF            0x200
#define MATRIX_FD_RHS_OFF            0x400
#define MATRIX_FD_COMPUTE_OUT_OFF    0x600

#define MATRIX_STR1(x) #x
#define MATRIX_STR(x) MATRIX_STR1(x)
#define MATRIX_EMIT_WORD(word_) asm volatile(".word " MATRIX_STR(word_) "\n" ::: "memory")

#define MATRIX_ENCODE_MLIM(rd, imm12, hi) \
  ((((0x3c) & 0x7f) << 25) | (((imm12) & 0xfff) << 13) | \
   (((hi) & 0x1) << 12) | (((rd) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_PSET(pd, pattern) \
  ((((0x3d) & 0x7f) << 25) | (((pattern) & 0xf) << 13) | \
   (((pd) & 0x7) << 7) | 0x5b)

#define MATRIX_ENCODE_LD1B(rn, rm, pg, rs, slice4, vertical) \
  (((0x01) << 27) | (((rm) & 0x1f) << 22) | (((slice4) & 0xf) << 18) | \
   (((pg) & 0x7) << 15) | (((rs) & 0x3) << 13) | (((vertical) & 0x1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_LD1W(rn, rm, pg, rs, zada, slice2, vertical) \
  (((0x05) << 27) | (((rm) & 0x1f) << 22) | (((zada) & 0x3) << 20) | \
   (((slice2) & 0x3) << 18) | (((pg) & 0x7) << 15) | \
   (((rs) & 0x3) << 13) | (((vertical) & 0x1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

// Architectural LDR/STR form. off4 selects both the ZA array vector and the
// memory offset in units of one 512-bit streaming vector (64 bytes).
#define MATRIX_ENCODE_LDR_OFF(rn, rv, off4) \
  (((0x06) << 27) | (((off4) & 0xf) << 18) | (((rv) & 0x3) << 13) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_STR_OFF(rn, rv, off4) \
  (((0x0c) << 27) | (((off4) & 0xf) << 18) | (((rv) & 0x3) << 13) | \
   (((rn) & 0x1f) << 7) | 0x5b)

// Legacy scalar-plus-scalar encodings retained for existing v3 tests. New
// LDR/STR tests should use MATRIX_ENCODE_LDR_OFF/STR_OFF.
#define MATRIX_ENCODE_LDR(rn, rm) \
  (((0x06) << 27) | (((rm) & 0x1f) << 22) | (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_ZLDR(rn, imm9, zt) \
  (((0x11) << 27) | (((imm9) & 0x1ff) << 18) | (((zt) & 0x1f) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_ST1W(rn, rm, pg, rs, zada, slice2, vertical) \
  (((0x0b) << 27) | (((rm) & 0x1f) << 22) | (((zada) & 0x3) << 20) | \
   (((slice2) & 0x3) << 18) | (((pg) & 0x7) << 15) | (((rs) & 0x3) << 13) | \
   (((vertical) & 0x1) << 12) | (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_STR(rn, rm) \
  (((0x0c) << 27) | (((rm) & 0x1f) << 22) | (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_MOVA_T2V_B(zd, pg, rs, v, slice4) \
  (((0x13) << 25) | (((zd) & 0x1f) << 20) | (((v) & 0x1) << 19) | \
   (((pg) & 0x7) << 15) | (((rs) & 0x3) << 13) | (((slice4) & 0xf) << 9) | \
   0x2b)

#define MATRIX_ENCODE_SMOPA(zn, pm, pn, zm, zada) \
  (((0x0b) << 25) | (((zn) & 0x1f) << 20) | (((pm) & 0x7) << 17) | \
   (((pn) & 0x7) << 14) | (((zm) & 0x1f) << 9) | (((zada) & 0x3) << 7) | \
   0x2b)

#define MATRIX_WORD_ZERO_TILES 0x7600005b
