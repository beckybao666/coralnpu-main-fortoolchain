#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_instr_asm.h"
#include "tests/cocotb/matrix/ml_ops/matrix_instr_sequence_encoding.h"

#define MATRIX_STRINGIFY_IMPL(x) #x
#define MATRIX_STRINGIFY(x) MATRIX_STRINGIFY_IMPL(x)

#define MATRIX_EMIT_XIM_ONLY(word) \
  do { \
    asm volatile(MATRIX_XIM_ASM_FOR_WORD(word) "\n" ::: "memory"); \
  } while (0)

// Raw words are intentional only for malformed trap-injection cases.
#define MATRIX_EMIT_ILLEGAL_WORD_ONLY(word) \
  do { \
    asm volatile(".word " MATRIX_STRINGIFY(word) "\n" ::: "memory"); \
  } while (0)

extern "C" void MatrixRunSequenceOpNoEbreak(uint32_t op_id) {
  switch (op_id) {
    case 1:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SMOPA_4WAY);
      break;
    case 2:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SMOPS_4WAY);
      break;
    case 3:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SUMOPA);
      break;
    case 4:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SUMOPS);
      break;
    case 5:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UMOPA_4WAY);
      break;
    case 6:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UMOPS_4WAY);
      break;
    case 7:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_USMOPA);
      break;
    case 8:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_USMOPS);
      break;
    case 9:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPAS);
      break;
    case 10:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPSS);
      break;
    case 11:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPA_WIDE);
      break;
    case 12:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPS_WIDE);
      break;
    case 13:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_BFMOPA);
      break;
    case 14:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_BFMOPS);
      break;
    case 15:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FDOT_2V);
      break;
    case 16:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FDOT_4V);
      break;
    case 17:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLA_FP32_2V);
      break;
    case 18:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLA_FP32_4V);
      break;
    case 19:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLAL_2V);
      break;
    case 20:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLAL_4V);
      break;
    case 21:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SDOT_2V);
      break;
    case 22:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SDOT_4V);
      break;
    case 23:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UDOT_2V);
      break;
    case 24:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UDOT_4V);
      break;
    case 25:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SMLAL_4V);
      break;
    case 26:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SMLALL_2V);
      break;
    case 27:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SMLALL_4V);
      break;
    case 28:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UMLAL_2V);
      break;
    case 29:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UMLALL_2V);
      break;
    case 30:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UMLALL_4V);
      break;
    case 31:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_S_SINGLE);
      break;
    case 32:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_D_SINGLE);
      break;
    case 33:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_Q_SINGLE);
      break;
    case 34:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_B_SINGLE);
      break;
    case 35:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_B_4R);
      break;
    case 36:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_H_4R);
      break;
    case 37:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_S_4R);
      break;
    case 38:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_D_4R);
      break;
    case 39:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_B_4R);
      break;
    case 40:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_H_4R);
      break;
    case 41:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2A_4R);
      break;
    case 42:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_A2V_4R);
      break;
    case 43:
      MATRIX_EMIT_ILLEGAL_WORD_ONLY(MATRIX_WORD_ILLEGAL_CUSTOM1);
      break;
    case 44:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLA_FP16_4V);
      break;
    case 45:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPAH);
      break;
    case 46:
      MATRIX_EMIT_ILLEGAL_WORD_ONLY(MATRIX_WORD_ILLEGAL_CUSTOM1_FUNCT00);
      break;
    case 47:
      MATRIX_EMIT_ILLEGAL_WORD_ONLY(MATRIX_WORD_ILLEGAL_CUSTOM1_FUNCT7F);
      break;
    case 48:
      MATRIX_EMIT_ILLEGAL_WORD_ONLY(MATRIX_WORD_ILLEGAL_CUSTOM2_RESERVED);
      break;
    case 49:
      MATRIX_EMIT_ILLEGAL_WORD_ONLY(MATRIX_WORD_ILLEGAL_CUSTOM2_ZERO_BAD);
      break;
    default:
      break;
  }
}
