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

// Control instructions use custom1 (opcode 0x2b). Keeping the original uop
// funct values makes the backend execution/retirement protocol unchanged.
#define MATRIX_ENCODE_XLIM(rd, imm12, hi) \
  ((((0x3c) & 0x7f) << 25) | (((imm12) & 0xfff) << 13) | \
   (((hi) & 0x1) << 12) | (((rd) & 0x1f) << 7) | 0x2b)

// Compatibility alias used by the existing matrix tests.
#define MATRIX_ENCODE_MLIM(rd, imm12, hi) \
  MATRIX_ENCODE_XLIM(rd, imm12, hi)

// PSET remains on the existing custom2 helper encoding in this revision.
#define MATRIX_ENCODE_PSET(pd, pattern) \
  ((((0x3d) & 0x7f) << 25) | (((pattern) & 0xf) << 13) | \
   (((pd) & 0x7) << 7) | 0x5b)

#define MATRIX_ENCODE_LD1B(rn, rm, pg, rs, slice4, vertical) \
  (((0x01) << 27) | (((rm) & 0x1f) << 22) | (((slice4) & 0xf) << 18) | \
   (((pg) & 0x7) << 15) | (((rs) & 0x3) << 13) | (((vertical) & 0x1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_LD1D(rn, rm, pg, rs, zat, off1, vertical) \
  (((0x02) << 27) | (((rm) & 0x1f) << 22) | (((zat) & 0x7) << 19) | \
   (((off1) & 0x1) << 18) | (((pg) & 0x7) << 15) | \
   (((rs) & 0x3) << 13) | (((vertical) & 0x1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_LD1H(rn, rm, pg, rs, zat, off3, vertical) \
  (((0x03) << 27) | (((rm) & 0x1f) << 22) | (((zat) & 0x1) << 21) | \
   (((off3) & 0x7) << 18) | (((pg) & 0x7) << 15) | \
   (((rs) & 0x3) << 13) | (((vertical) & 0x1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_LD1Q(rn, rm, pg, rs, zat, vertical) \
  (((0x04) << 27) | (((rm) & 0x1f) << 22) | (((zat) & 0xf) << 18) | \
   (((pg) & 0x7) << 15) | (((rs) & 0x3) << 13) | \
   (((vertical) & 0x1) << 12) | (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_LD1W(rn, rm, pg, rs, zada, slice2, vertical) \
  (((0x05) << 27) | (((rm) & 0x1f) << 22) | (((zada) & 0x3) << 20) | \
   (((slice2) & 0x3) << 18) | (((pg) & 0x7) << 15) | \
   (((rs) & 0x3) << 13) | (((vertical) & 0x1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_LDR_OFF(rn, rv, off4) \
  (((0x06) << 27) | (((off4) & 0xf) << 18) | (((rv) & 0x3) << 13) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_STR_OFF(rn, rv, off4) \
  (((0x0c) << 27) | (((off4) & 0xf) << 18) | (((rv) & 0x3) << 13) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_ST1B(rn, rm, pg, rs, slice4, vertical) \
  (((0x07) << 27) | (((rm) & 0x1f) << 22) | (((slice4) & 0xf) << 18) | \
   (((pg) & 0x7) << 15) | (((rs) & 0x3) << 13) | \
   (((vertical) & 0x1) << 12) | (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_ST1D(rn, rm, pg, rs, zat, off1, vertical) \
  (((0x08) << 27) | (((rm) & 0x1f) << 22) | (((zat) & 0x7) << 19) | \
   (((off1) & 0x1) << 18) | (((pg) & 0x7) << 15) | \
   (((rs) & 0x3) << 13) | (((vertical) & 0x1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_ST1H(rn, rm, pg, rs, zat, off3, vertical) \
  (((0x09) << 27) | (((rm) & 0x1f) << 22) | (((zat) & 0x1) << 21) | \
   (((off3) & 0x7) << 18) | (((pg) & 0x7) << 15) | \
   (((rs) & 0x3) << 13) | (((vertical) & 0x1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_ST1Q(rn, rm, pg, rs, zat, vertical) \
  (((0x0a) << 27) | (((rm) & 0x1f) << 22) | (((zat) & 0xf) << 18) | \
   (((pg) & 0x7) << 15) | (((rs) & 0x3) << 13) | \
   (((vertical) & 0x1) << 12) | (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_ST1W(rn, rm, pg, rs, zada, slice2, vertical) \
  (((0x0b) << 27) | (((rm) & 0x1f) << 22) | (((zada) & 0x3) << 20) | \
   (((slice2) & 0x3) << 18) | (((pg) & 0x7) << 15) | \
   (((rs) & 0x3) << 13) | (((vertical) & 0x1) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

// ZLD1 format: funct5 | Rm | Zn | 0 | Ps | 0 | Rn | custom2.
#define MATRIX_ENCODE_ZLD1(funct5, rn, rm, pg, zt) \
  ((((funct5) & 0x1f) << 27) | (((rm) & 0x1f) << 22) | \
   (((zt) & 0x1f) << 17) | (((pg) & 0x7) << 13) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_ZLD1B(rn, rm, pg, zt) \
  MATRIX_ENCODE_ZLD1(0x0d, rn, rm, pg, zt)
#define MATRIX_ENCODE_ZLD1H(rn, rm, pg, zt) \
  MATRIX_ENCODE_ZLD1(0x0e, rn, rm, pg, zt)
#define MATRIX_ENCODE_ZLD1W(rn, rm, pg, zt) \
  MATRIX_ENCODE_ZLD1(0x0f, rn, rm, pg, zt)
#define MATRIX_ENCODE_ZLD1D(rn, rm, pg, zt) \
  MATRIX_ENCODE_ZLD1(0x10, rn, rm, pg, zt)

#define MATRIX_ENCODE_ZLDR(rn, imm9, zt) \
  (((0x11) << 27) | (((imm9) & 0x1ff) << 18) | (((zt) & 0x1f) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

// PLDR format: funct5 | imm9 | 00 | Pt | Rn | custom2.
// Pt is encoded on four bits by the ISA, but this implementation accepts
// only architectural P0-P7; Decode rejects encodings with pt[3] set.
#define MATRIX_ENCODE_PLDR(rn, imm9, pt) \
  (((0x12) << 27) | (((imm9) & 0x1ff) << 18) | (((pt) & 0xf) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

// Simplified STORE ZRF format. The memory element width and the ZRF source
// element width match; truncating ARM ST1 source-width variants are omitted.
// Format: funct5 | Rm | Zt | 0 | Pg | 0 | Rn | custom2.
#define MATRIX_ENCODE_ZST1(funct5, rn, rm, pg, zt) \
  ((((funct5) & 0x1f) << 27) | (((rm) & 0x1f) << 22) | \
   (((zt) & 0x1f) << 17) | (((pg) & 0x7) << 13) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_ZST1B(rn, rm, pg, zt) \
  MATRIX_ENCODE_ZST1(0x13, rn, rm, pg, zt)
#define MATRIX_ENCODE_ZST1H(rn, rm, pg, zt) \
  MATRIX_ENCODE_ZST1(0x14, rn, rm, pg, zt)
#define MATRIX_ENCODE_ZST1W(rn, rm, pg, zt) \
  MATRIX_ENCODE_ZST1(0x15, rn, rm, pg, zt)
#define MATRIX_ENCODE_ZST1D(rn, rm, pg, zt) \
  MATRIX_ENCODE_ZST1(0x16, rn, rm, pg, zt)

// ZSTR stores one complete 512-bit ZRF register at Rn + signext(imm9) * 64.
#define MATRIX_ENCODE_ZSTR(rn, imm9, zt) \
  (((0x17) << 27) | (((imm9) & 0x1ff) << 18) | (((zt) & 0x1f) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

// PSTR stores one complete 64-bit predicate at Rn + signext(imm9) * 8.
// Only P0-P7 are architectural in the current Matrix backend.
#define MATRIX_ENCODE_PSTR(rn, imm9, pt) \
  (((0x18) << 27) | (((imm9) & 0x1ff) << 18) | (((pt) & 0x7) << 12) | \
   (((rn) & 0x1f) << 7) | 0x5b)

#define MATRIX_ENCODE_MOVA_T2V_B(zd, pg, rs, v, slice4) \
  (((0x13) << 25) | (((zd) & 0x1f) << 20) | (((v) & 0x1) << 19) | \
   (((pg) & 0x7) << 15) | (((rs) & 0x3) << 13) | (((slice4) & 0xf) << 9) | \
   0x2b)

#define MATRIX_ENCODE_SMOPA(zn, pm, pn, zm, zada) \
  (((0x0b) << 25) | (((zn) & 0x1f) << 20) | (((pm) & 0x7) << 17) | \
   (((pn) & 0x7) << 14) | (((zm) & 0x1f) << 9) | (((zada) & 0x3) << 7) | \
   0x2b)

#define MATRIX_ENCODE_FMOPAS(zn, pm, pn, zm, zada) \
  (((0x04) << 25) | (((zn) & 0x1f) << 20) | (((pm) & 0x7) << 17) | \
   (((pn) & 0x7) << 14) | (((zm) & 0x1f) << 9) | (((zada) & 0x3) << 7) | \
   0x2b)

#define MATRIX_WORD_ZERO_TILES 0x7600002b
