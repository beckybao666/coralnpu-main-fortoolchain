#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_instr_accum_encoding.h"

// GCC substitutes every "i" operand below with a numeric immediate before GAS
// parses the inline assembly.  Thus all 360 generated cases exercise the XIM
// mnemonic parser while keeping the original compile-time word as the expected
// encoding oracle in matrix_instr_accum_encoding.h.
#define MATRIX_ACCUM_EMIT_OUTER(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3, %4\n" :: \
      "i"((word >> 7) & 0x3u), "i"((word >> 14) & 0x7u), \
      "i"((word >> 17) & 0x7u), "i"((word >> 20) & 0x1fu), \
      "i"((word >> 9) & 0x1fu) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_2V_OFF3(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 9) & 0x7u), \
      "i"((word >> 15) & 0xfu), "i"((word >> 21) & 0xfu) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_4V_OFF3(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 9) & 0x7u), \
      "i"((word >> 15) & 0x7u), "i"((word >> 21) & 0x7u) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_2V_OFF3_SZ(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3, %4\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 9) & 0x7u), \
      "i"((word >> 19) & 0x1u), "i"((word >> 15) & 0xfu), \
      "i"((word >> 21) & 0xfu) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_4V_OFF3_SZ(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3, %4\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 9) & 0x7u), \
      "i"((word >> 19) & 0x1u), "i"((word >> 15) & 0x7u), \
      "i"((word >> 21) & 0x7u) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_2V_OFF2(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 9) & 0x3u), \
      "i"((word >> 15) & 0xfu), "i"((word >> 21) & 0xfu) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_4V_OFF2(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 9) & 0x3u), \
      "i"((word >> 15) & 0x7u), "i"((word >> 21) & 0x7u) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_2V_OFF2_SZ(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3, %4\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 9) & 0x3u), \
      "i"((word >> 19) & 0x1u), "i"((word >> 15) & 0xfu), \
      "i"((word >> 21) & 0xfu) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_4V_OFF2_SZ(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3, %4\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 9) & 0x3u), \
      "i"((word >> 19) & 0x1u), "i"((word >> 15) & 0x7u), \
      "i"((word >> 21) & 0x7u) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_2V_O1_SZ(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3, %4\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 19) & 0x1u), \
      "i"((word >> 12) & 0x1u), "i"((word >> 15) & 0xfu), \
      "i"((word >> 21) & 0xfu) : "memory")

#define MATRIX_ACCUM_EMIT_INNER_4V_O1_SZ(mnemonic) \
  asm volatile(mnemonic " %0, %1, %2, %3, %4\n" :: \
      "i"((word >> 13) & 0x3u), "i"((word >> 19) & 0x1u), \
      "i"((word >> 12) & 0x1u), "i"((word >> 15) & 0x7u), \
      "i"((word >> 21) & 0x7u) : "memory")

template <uint32_t word>
static inline void MatrixEmitAccumMnemonicOnly() {
  constexpr uint32_t funct7 = (word >> 25) & 0x7fu;
  static_assert((word & 0x7fu) == 0x2bu, "XIM accumulate word must use Custom-1");
  static_assert(((funct7 >= 0x03u) && (funct7 <= 0x12u)) ||
                    ((funct7 >= 0x1du) && (funct7 <= 0x30u)),
                "unsupported XIM accumulate funct7");

  if constexpr (funct7 == 0x03u) {
    MATRIX_ACCUM_EMIT_OUTER("fmopah");
  } else if constexpr (funct7 == 0x04u) {
    MATRIX_ACCUM_EMIT_OUTER("fmopas");
  } else if constexpr (funct7 == 0x05u) {
    MATRIX_ACCUM_EMIT_OUTER("fmopsh");
  } else if constexpr (funct7 == 0x06u) {
    MATRIX_ACCUM_EMIT_OUTER("fmopss");
  } else if constexpr (funct7 == 0x07u) {
    MATRIX_ACCUM_EMIT_OUTER("fmopa");
  } else if constexpr (funct7 == 0x08u) {
    MATRIX_ACCUM_EMIT_OUTER("fmops");
  } else if constexpr (funct7 == 0x09u) {
    MATRIX_ACCUM_EMIT_OUTER("bfmopa");
  } else if constexpr (funct7 == 0x0au) {
    MATRIX_ACCUM_EMIT_OUTER("bfmops");
  } else if constexpr (funct7 == 0x0bu) {
    MATRIX_ACCUM_EMIT_OUTER("smopa");
  } else if constexpr (funct7 == 0x0cu) {
    MATRIX_ACCUM_EMIT_OUTER("smops");
  } else if constexpr (funct7 == 0x0du) {
    MATRIX_ACCUM_EMIT_OUTER("sumopa");
  } else if constexpr (funct7 == 0x0eu) {
    MATRIX_ACCUM_EMIT_OUTER("sumops");
  } else if constexpr (funct7 == 0x0fu) {
    MATRIX_ACCUM_EMIT_OUTER("umopa");
  } else if constexpr (funct7 == 0x10u) {
    MATRIX_ACCUM_EMIT_OUTER("umops");
  } else if constexpr (funct7 == 0x11u) {
    MATRIX_ACCUM_EMIT_OUTER("usmopa");
  } else if constexpr (funct7 == 0x12u) {
    MATRIX_ACCUM_EMIT_OUTER("usmops");
  } else if constexpr (funct7 == 0x1du) {
    MATRIX_ACCUM_EMIT_INNER_2V_OFF3("fdot.2");
  } else if constexpr (funct7 == 0x1eu) {
    MATRIX_ACCUM_EMIT_INNER_4V_OFF3("fdot.4");
  } else if constexpr (funct7 == 0x1fu) {
    MATRIX_ACCUM_EMIT_INNER_2V_OFF3_SZ("fmla.2s");
  } else if constexpr (funct7 == 0x20u) {
    MATRIX_ACCUM_EMIT_INNER_2V_OFF3_SZ("fmla.2sh");
  } else if constexpr (funct7 == 0x21u) {
    MATRIX_ACCUM_EMIT_INNER_4V_OFF3_SZ("fmla.4s");
  } else if constexpr (funct7 == 0x22u) {
    MATRIX_ACCUM_EMIT_INNER_4V_OFF3_SZ("fmla.4sh");
  } else if constexpr (funct7 == 0x23u) {
    MATRIX_ACCUM_EMIT_INNER_2V_OFF2_SZ("fmlal.2d");
  } else if constexpr (funct7 == 0x24u) {
    MATRIX_ACCUM_EMIT_INNER_4V_OFF2_SZ("fmlal.4d");
  } else if constexpr (funct7 == 0x25u) {
    MATRIX_ACCUM_EMIT_INNER_2V_OFF3("sdot.2");
  } else if constexpr (funct7 == 0x26u) {
    MATRIX_ACCUM_EMIT_INNER_4V_OFF3("sdot.4");
  } else if constexpr (funct7 == 0x27u) {
    MATRIX_ACCUM_EMIT_INNER_2V_OFF3("udot.2");
  } else if constexpr (funct7 == 0x28u) {
    MATRIX_ACCUM_EMIT_INNER_4V_OFF3("udot.4");
  } else if constexpr (funct7 == 0x29u) {
    MATRIX_ACCUM_EMIT_INNER_2V_OFF2("smlal.2");
  } else if constexpr (funct7 == 0x2au) {
    MATRIX_ACCUM_EMIT_INNER_4V_OFF2("smlal.4");
  } else if constexpr (funct7 == 0x2bu) {
    MATRIX_ACCUM_EMIT_INNER_2V_O1_SZ("smlall.2");
  } else if constexpr (funct7 == 0x2cu) {
    MATRIX_ACCUM_EMIT_INNER_4V_O1_SZ("smlall.4");
  } else if constexpr (funct7 == 0x2du) {
    MATRIX_ACCUM_EMIT_INNER_2V_OFF2("umlal.2");
  } else if constexpr (funct7 == 0x2eu) {
    MATRIX_ACCUM_EMIT_INNER_4V_OFF2("umlal.4");
  } else if constexpr (funct7 == 0x2fu) {
    MATRIX_ACCUM_EMIT_INNER_2V_O1_SZ("umlall.2");
  } else if constexpr (funct7 == 0x30u) {
    MATRIX_ACCUM_EMIT_INNER_4V_O1_SZ("umlall.4");
  }
}

#undef MATRIX_ACCUM_EMIT_INNER_4V_O1_SZ
#undef MATRIX_ACCUM_EMIT_INNER_2V_O1_SZ
#undef MATRIX_ACCUM_EMIT_INNER_4V_OFF2_SZ
#undef MATRIX_ACCUM_EMIT_INNER_2V_OFF2_SZ
#undef MATRIX_ACCUM_EMIT_INNER_4V_OFF2
#undef MATRIX_ACCUM_EMIT_INNER_2V_OFF2
#undef MATRIX_ACCUM_EMIT_INNER_4V_OFF3_SZ
#undef MATRIX_ACCUM_EMIT_INNER_2V_OFF3_SZ
#undef MATRIX_ACCUM_EMIT_INNER_4V_OFF3
#undef MATRIX_ACCUM_EMIT_INNER_2V_OFF3
#undef MATRIX_ACCUM_EMIT_OUTER

extern "C" void MatrixRunSelectedAccumStepNoEbreak(uint32_t step_id) {
  switch (step_id) {
#define MATRIX_ACCUM_CASE(base, repeat, funct7, zada) \
    case MATRIX_ACCUM_STEP_ID((base), (repeat)): \
      MatrixEmitAccumMnemonicOnly<MATRIX_ACCUM_ENCODE_WORD( \
          (funct7), (zada), MATRIX_ACCUM_PM((base), (repeat)), \
          MATRIX_ACCUM_PN((base), (repeat)), MATRIX_ACCUM_ZN((base), (repeat)), \
          MATRIX_ACCUM_ZM((base), (repeat)))>(); \
      break

#define MATRIX_ACCUM_CASES_FOR_BASE(base, funct7, zada) \
    MATRIX_ACCUM_CASE(base, 0, funct7, zada); \
    MATRIX_ACCUM_CASE(base, 1, funct7, zada); \
    MATRIX_ACCUM_CASE(base, 2, funct7, zada); \
    MATRIX_ACCUM_CASE(base, 3, funct7, zada); \
    MATRIX_ACCUM_CASE(base, 4, funct7, zada); \
    MATRIX_ACCUM_CASE(base, 5, funct7, zada); \
    MATRIX_ACCUM_CASE(base, 6, funct7, zada); \
    MATRIX_ACCUM_CASE(base, 7, funct7, zada); \
    MATRIX_ACCUM_CASE(base, 8, funct7, zada); \
    MATRIX_ACCUM_CASE(base, 9, funct7, zada)

#define MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, repeat, funct7, rv, off3) \
    case MATRIX_ACCUM_STEP_ID((base), (repeat)): \
      MatrixEmitAccumMnemonicOnly<MATRIX_ACCUM_ENCODE_INNER_2V_OFF3( \
          (funct7), (rv), (off3), MATRIX_ACCUM_INNER_ZN_2V((base), (repeat)), \
          MATRIX_ACCUM_INNER_ZM_2V((base), (repeat)))>(); \
      break

#define MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, repeat, funct7, rv, off3) \
    case MATRIX_ACCUM_STEP_ID((base), (repeat)): \
      MatrixEmitAccumMnemonicOnly<MATRIX_ACCUM_ENCODE_INNER_4V_OFF3( \
          (funct7), (rv), (off3), MATRIX_ACCUM_INNER_ZN_4V((base), (repeat)), \
          MATRIX_ACCUM_INNER_ZM_4V((base), (repeat)))>(); \
      break

#define MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, repeat, funct7, rv, off2) \
    case MATRIX_ACCUM_STEP_ID((base), (repeat)): \
      MatrixEmitAccumMnemonicOnly<MATRIX_ACCUM_ENCODE_INNER_2V_OFF2( \
          (funct7), (rv), (off2), MATRIX_ACCUM_INNER_ZN_2V((base), (repeat)), \
          MATRIX_ACCUM_INNER_ZM_2V((base), (repeat)))>(); \
      break

#define MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, repeat, funct7, rv, off2) \
    case MATRIX_ACCUM_STEP_ID((base), (repeat)): \
      MatrixEmitAccumMnemonicOnly<MATRIX_ACCUM_ENCODE_INNER_4V_OFF2( \
          (funct7), (rv), (off2), MATRIX_ACCUM_INNER_ZN_4V((base), (repeat)), \
          MATRIX_ACCUM_INNER_ZM_4V((base), (repeat)))>(); \
      break

#define MATRIX_ACCUM_CASE_INNER_2V_O1(base, repeat, funct7, rv, o1) \
    case MATRIX_ACCUM_STEP_ID((base), (repeat)): \
      MatrixEmitAccumMnemonicOnly<MATRIX_ACCUM_ENCODE_INNER_2V_O1( \
          (funct7), (rv), (o1), MATRIX_ACCUM_INNER_ZN_2V((base), (repeat)), \
          MATRIX_ACCUM_INNER_ZM_2V((base), (repeat)))>(); \
      break

#define MATRIX_ACCUM_CASE_INNER_4V_O1(base, repeat, funct7, rv, o1) \
    case MATRIX_ACCUM_STEP_ID((base), (repeat)): \
      MatrixEmitAccumMnemonicOnly<MATRIX_ACCUM_ENCODE_INNER_4V_O1( \
          (funct7), (rv), (o1), MATRIX_ACCUM_INNER_ZN_4V((base), (repeat)), \
          MATRIX_ACCUM_INNER_ZM_4V((base), (repeat)))>(); \
      break

#define MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF3(base, funct7, rv, off3) \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 0, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 1, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 2, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 3, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 4, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 5, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 6, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 7, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 8, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF3(base, 9, funct7, rv, off3)

#define MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF3(base, funct7, rv, off3) \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 0, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 1, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 2, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 3, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 4, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 5, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 6, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 7, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 8, funct7, rv, off3); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF3(base, 9, funct7, rv, off3)

#define MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF2(base, funct7, rv, off2) \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 0, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 1, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 2, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 3, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 4, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 5, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 6, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 7, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 8, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_2V_OFF2(base, 9, funct7, rv, off2)

#define MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF2(base, funct7, rv, off2) \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 0, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 1, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 2, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 3, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 4, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 5, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 6, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 7, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 8, funct7, rv, off2); \
    MATRIX_ACCUM_CASE_INNER_4V_OFF2(base, 9, funct7, rv, off2)

#define MATRIX_ACCUM_CASES_FOR_INNER_2V_O1(base, funct7, rv, o1) \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 0, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 1, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 2, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 3, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 4, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 5, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 6, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 7, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 8, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_2V_O1(base, 9, funct7, rv, o1)

#define MATRIX_ACCUM_CASES_FOR_INNER_4V_O1(base, funct7, rv, o1) \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 0, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 1, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 2, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 3, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 4, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 5, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 6, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 7, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 8, funct7, rv, o1); \
    MATRIX_ACCUM_CASE_INNER_4V_O1(base, 9, funct7, rv, o1)

    MATRIX_ACCUM_CASES_FOR_BASE(1, 0x0B, 0);
    MATRIX_ACCUM_CASES_FOR_BASE(2, 0x0C, 1);
    MATRIX_ACCUM_CASES_FOR_BASE(3, 0x0D, 2);
    MATRIX_ACCUM_CASES_FOR_BASE(4, 0x0E, 3);
    MATRIX_ACCUM_CASES_FOR_BASE(5, 0x0F, 0);
    MATRIX_ACCUM_CASES_FOR_BASE(6, 0x10, 1);
    MATRIX_ACCUM_CASES_FOR_BASE(7, 0x11, 2);
    MATRIX_ACCUM_CASES_FOR_BASE(8, 0x12, 3);
    MATRIX_ACCUM_CASES_FOR_BASE(9, 0x03, 0);
    MATRIX_ACCUM_CASES_FOR_BASE(10, 0x04, 1);
    MATRIX_ACCUM_CASES_FOR_BASE(11, 0x05, 1);
    MATRIX_ACCUM_CASES_FOR_BASE(12, 0x06, 2);
    MATRIX_ACCUM_CASES_FOR_BASE(13, 0x07, 3);
    MATRIX_ACCUM_CASES_FOR_BASE(14, 0x08, 0);
    MATRIX_ACCUM_CASES_FOR_BASE(15, 0x09, 1);
    MATRIX_ACCUM_CASES_FOR_BASE(16, 0x0A, 2);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF3(17, 0x1D, 0, 1);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF3(18, 0x1E, 1, 2);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF3(19, 0x1F, 2, 3);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF3(20, 0x20, 3, 4);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF3(21, 0x21, 0, 5);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF3(22, 0x22, 1, 6);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF2(23, 0x23, 2, 1);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF2(24, 0x24, 3, 2);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF3(25, 0x25, 0, 7);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF3(26, 0x26, 1, 0);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF3(27, 0x27, 2, 2);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF3(28, 0x28, 3, 3);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF2(29, 0x29, 0, 3);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF2(30, 0x2A, 1, 0);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_O1(31, 0x2B, 2, 0);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_O1(32, 0x2C, 3, 1);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF2(33, 0x2D, 0, 1);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF2(34, 0x2E, 1, 2);
    MATRIX_ACCUM_CASES_FOR_INNER_2V_O1(35, 0x2F, 2, 1);
    MATRIX_ACCUM_CASES_FOR_INNER_4V_O1(36, 0x30, 3, 0);

#undef MATRIX_ACCUM_CASES_FOR_INNER_4V_O1
#undef MATRIX_ACCUM_CASES_FOR_INNER_2V_O1
#undef MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF2
#undef MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF2
#undef MATRIX_ACCUM_CASES_FOR_INNER_4V_OFF3
#undef MATRIX_ACCUM_CASES_FOR_INNER_2V_OFF3
#undef MATRIX_ACCUM_CASE_INNER_4V_O1
#undef MATRIX_ACCUM_CASE_INNER_2V_O1
#undef MATRIX_ACCUM_CASE_INNER_4V_OFF2
#undef MATRIX_ACCUM_CASE_INNER_2V_OFF2
#undef MATRIX_ACCUM_CASE_INNER_4V_OFF3
#undef MATRIX_ACCUM_CASE_INNER_2V_OFF3
#undef MATRIX_ACCUM_CASES_FOR_BASE
#undef MATRIX_ACCUM_CASE

    default:
      break;
  }
}
