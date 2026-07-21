#ifndef TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_SEQUENCE_ENCODING_H_
#define TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_SEQUENCE_ENCODING_H_

#include <stdint.h>

#define MATRIX_WORD_SMOPA_4WAY   0x162F462B
#define MATRIX_WORD_SMOPS_4WAY   0x184DCAAB
#define MATRIX_WORD_SUMOPA       0x1A6B8F2B
#define MATRIX_WORD_SUMOPS       0x1C8F13AB
#define MATRIX_WORD_UMOPA_4WAY   0x1EA9562B
#define MATRIX_WORD_UMOPS_4WAY   0x20CB1AAB
#define MATRIX_WORD_USMOPA       0x22ECDF2B
#define MATRIX_WORD_USMOPS       0x2507A3AB
#define MATRIX_WORD_FMOPAS       0x0942AAAB
#define MATRIX_WORD_FMOPSS       0x0D8E332B
#define MATRIX_WORD_FMOPA_WIDE   0x0FA5B7AB
#define MATRIX_WORD_FMOPS_WIDE   0x11CCBA2B
#define MATRIX_WORD_BFMOPA       0x13EA7EAB
#define MATRIX_WORD_BFMOPS       0x1403432B
#define MATRIX_WORD_FDOT_2V       0x3B20822B
#define MATRIX_WORD_FDOT_4V       0x3CA0A42B
#define MATRIX_WORD_FMLA_FP32_2V  0x3F61C62B
#define MATRIX_WORD_FMLA_FP32_4V  0x42C10A2B
#define MATRIX_WORD_FMLA_FP16_4V  0x44E1AC2B
#define MATRIX_WORD_FMLAL_2V      0x47A2C22B
#define MATRIX_WORD_FMLAL_4V      0x4880642B
#define MATRIX_WORD_SDOT_2V       0x4BC30E2B
#define MATRIX_WORD_SDOT_4V       0x4C02202B
#define MATRIX_WORD_UDOT_2V       0x4FE3C42B
#define MATRIX_WORD_UDOT_4V       0x5022E62B
#define MATRIX_WORD_SMLAL_4V      0x5443202B
#define MATRIX_WORD_SMLALL_2V     0x5624C02B
#define MATRIX_WORD_SMLALL_4V     0x5863F02B
#define MATRIX_WORD_UMLAL_2V      0x5A45022B
#define MATRIX_WORD_UMLALL_2V     0x5E65D02B
#define MATRIX_WORD_UMLALL_4V     0x60A0E02B
#define MATRIX_WORD_MOVA_T2V_S_SINGLE  0x2A23C72B
#define MATRIX_WORD_MOVA_T2V_D_SINGLE  0x2C3BF2AB
#define MATRIX_WORD_MOVA_T2V_Q_SINGLE  0x2E4384AB
#define MATRIX_WORD_MOVA_V2T_B_SINGLE  0x31038A2B
#define MATRIX_WORD_MOVA_T2V_B_4R      0x6220042B
#define MATRIX_WORD_MOVA_T2V_H_4R      0x643830AB
#define MATRIX_WORD_MOVA_T2V_S_4R      0x6640412B
#define MATRIX_WORD_MOVA_T2V_D_4R      0x685861AB
#define MATRIX_WORD_MOVA_V2T_B_4R      0x6A02842B
#define MATRIX_WORD_MOVA_V2T_H_4R      0x6C0B30AB
#define MATRIX_WORD_MOVA_A2V_4R        0x72600A2B
#define MATRIX_WORD_MOVA_V2A_4R        0x74018A2B
#define MATRIX_WORD_ILLEGAL_CUSTOM1    0x7C00002B
#define MATRIX_WORD_FMOPAH             0x0724662B
#define MATRIX_WORD_ILLEGAL_CUSTOM1_FUNCT00   0x0000002B
#define MATRIX_WORD_ILLEGAL_CUSTOM1_FUNCT7F   0xFE00002B
#define MATRIX_WORD_ILLEGAL_CUSTOM2_RESERVED  0xF800005B
#define MATRIX_WORD_ILLEGAL_CUSTOM2_ZERO_BAD  0x760000DB

// Sequence op IDs are a runner-local namespace for MATRIX_SEQUENCE_ID tests.
// They do not extend MatrixInstrStep and are not user-facing single-step IDs.
enum class MatrixSequenceOp : uint32_t {
  kSmopaS32 = 1,
  kSmopsS32 = 2,
  kSumopa = 3,
  kSumops = 4,
  kUmopaU32 = 5,
  kUmopsU32 = 6,
  kUsmopa = 7,
  kUsmops = 8,
  kFmopasFp32 = 9,
  kFmopssFp32 = 10,
  kFmopaWide = 11,
  kFmopsWide = 12,
  kBfmopa = 13,
  kBfmops = 14,
  kFdot2V = 15,
  kFdot4V = 16,
  kFmlaFp322V = 17,
  kFmlaFp324V = 18,
  kFmlal2V = 19,
  kFmlal4V = 20,
  kSdot2V = 21,
  kSdot4V = 22,
  kUdot2V = 23,
  kUdot4V = 24,
  kSmlal4V = 25,
  kSmlall2V = 26,
  kSmlall4V = 27,
  kUmlal2V = 28,
  kUmlall2V = 29,
  kUmlall4V = 30,
  kMovaT2vSSingle = 31,
  kMovaT2vDSingle = 32,
  kMovaT2vQSingle = 33,
  kMovaV2tBSingle = 34,
  kMovaT2vB4R = 35,
  kMovaT2vH4R = 36,
  kMovaT2vS4R = 37,
  kMovaT2vD4R = 38,
  kMovaV2tB4R = 39,
  kMovaV2tH4R = 40,
  kMovaV2a4R = 41,
  kMovaA2v4R = 42,
  kIllegalCustom1 = 43,
  kFmlaFp164V = 44,
  kFmopah = 45,
  kIllegalCustom1Funct00 = 46,
  kIllegalCustom1Funct7f = 47,
  kIllegalCustom2Reserved = 48,
  kIllegalCustom2ZeroBad = 49,
};

static constexpr uint32_t kMatrixSequenceOpMax = 49;

#endif  // TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_SEQUENCE_ENCODING_H_
