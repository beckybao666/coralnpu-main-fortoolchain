#ifndef TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_ASM_H_
#define TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_ASM_H_

// Normal test programs must pass through GAS mnemonic parsing.  Existing
// MATRIX_WORD_* constants remain the independent expected-code oracle.  This
// two-level macro maps each expected word to the mnemonic that must encode it.
#define MATRIX_XIM_ASM_FOR_WORD_IMPL(word) MATRIX_XIM_ASM_##word
#define MATRIX_XIM_ASM_FOR_WORD(word) MATRIX_XIM_ASM_FOR_WORD_IMPL(word)

#define MATRIX_XIM_ASM_0x162F462B "smopa 0, 5, 7, 2, 3"
#define MATRIX_XIM_ASM_0x184DCAAB "smops 1, 7, 6, 4, 5"
#define MATRIX_XIM_ASM_0x1A6B8F2B "sumopa 2, 6, 5, 6, 7"
#define MATRIX_XIM_ASM_0x1C8F13AB "sumops 3, 4, 7, 8, 9"
#define MATRIX_XIM_ASM_0x1EA9562B "umopa 0, 5, 4, 10, 11"
#define MATRIX_XIM_ASM_0x20CB1AAB "umops 1, 4, 5, 12, 13"
#define MATRIX_XIM_ASM_0x22ECDF2B "usmopa 2, 3, 6, 14, 15"
#define MATRIX_XIM_ASM_0x2507A3AB "usmops 3, 6, 3, 16, 17"
#define MATRIX_XIM_ASM_0x0724662B "fmopah 0, 1, 2, 18, 19"
#define MATRIX_XIM_ASM_0x0942AAAB "fmopas 1, 2, 1, 20, 21"
#define MATRIX_XIM_ASM_0x0B61EEAB "fmopsh 1, 7, 0, 22, 23"
#define MATRIX_XIM_ASM_0x0D8E332B "fmopss 2, 0, 7, 24, 25"
#define MATRIX_XIM_ASM_0x0FA5B7AB "fmopa 3, 6, 2, 26, 27"
#define MATRIX_XIM_ASM_0x11CCBA2B "fmops 0, 2, 6, 28, 29"
#define MATRIX_XIM_ASM_0x13EA7EAB "bfmopa 1, 1, 5, 30, 31"
#define MATRIX_XIM_ASM_0x1403432B "bfmops 2, 5, 1, 0, 1"

#define MATRIX_XIM_ASM_0x3B20822B "fdot.2 0, 1, 1, 9"
#define MATRIX_XIM_ASM_0x3CA0A42B "fdot.4 1, 2, 1, 5"
#define MATRIX_XIM_ASM_0x3F61C62B "fmla.2s 2, 3, 0, 3, 11"
#define MATRIX_XIM_ASM_0x4182682B "fmla.2sh 3, 4, 0, 4, 12"
#define MATRIX_XIM_ASM_0x42C10A2B "fmla.4s 0, 5, 0, 2, 6"
#define MATRIX_XIM_ASM_0x44E1AC2B "fmla.4sh 1, 6, 0, 3, 7"
#define MATRIX_XIM_ASM_0x47A2C22B "fmlal.2d 2, 1, 0, 5, 13"
#define MATRIX_XIM_ASM_0x4880642B "fmlal.4d 3, 2, 0, 0, 4"
#define MATRIX_XIM_ASM_0x4BC30E2B "sdot.2 0, 7, 6, 14"
#define MATRIX_XIM_ASM_0x4C02202B "sdot.4 1, 0, 4, 0"
#define MATRIX_XIM_ASM_0x4FE3C42B "udot.2 2, 2, 7, 15"
#define MATRIX_XIM_ASM_0x5022E62B "udot.4 3, 3, 5, 1"
#define MATRIX_XIM_ASM_0x5204062B "smlal.2 0, 3, 8, 0"
#define MATRIX_XIM_ASM_0x5443202B "smlal.4 1, 0, 6, 2"
#define MATRIX_XIM_ASM_0x5624C02B "smlall.2 2, 0, 0, 9, 1"
#define MATRIX_XIM_ASM_0x5863F02B "smlall.4 3, 0, 1, 7, 3"
#define MATRIX_XIM_ASM_0x5A45022B "umlal.2 0, 1, 10, 2"
#define MATRIX_XIM_ASM_0x5C80242B "umlal.4 1, 2, 0, 4"
#define MATRIX_XIM_ASM_0x5E65D02B "umlall.2 2, 0, 1, 11, 3"
#define MATRIX_XIM_ASM_0x60A0E02B "umlall.4 3, 0, 0, 1, 5"

#define MATRIX_XIM_ASM_0x26038A2B "mova.tvs8 0, 7, 0, 5, 0"
#define MATRIX_XIM_ASM_0x281BACAB "mova.tvs16 1, 1, 7, 1, 6, 1"
#define MATRIX_XIM_ASM_0x2A23C72B "mova.tvs32 2, 2, 7, 2, 3, 0"
#define MATRIX_XIM_ASM_0x2C3BF2AB "mova.tvs64 5, 3, 7, 3, 1, 1"
#define MATRIX_XIM_ASM_0x2E4384AB "mova.tvs128 9, 4, 7, 0, 0"
#define MATRIX_XIM_ASM_0x31038A2B "mova.vts8 16, 7, 0, 5, 0"
#define MATRIX_XIM_ASM_0x331BACAB "mova.vts16 1, 17, 7, 1, 6, 1"
#define MATRIX_XIM_ASM_0x3523C72B "mova.vts32 2, 18, 7, 2, 3, 0"
#define MATRIX_XIM_ASM_0x373BF2AB "mova.vts64 5, 19, 7, 3, 1, 1"
#define MATRIX_XIM_ASM_0x394384AB "mova.vts128 9, 20, 7, 0, 0"
#define MATRIX_XIM_ASM_0x6220042B "mova.tvr8 2, 0, 2, 0"
#define MATRIX_XIM_ASM_0x643830AB "mova.tvr16 3, 1, 1, 1, 1"
#define MATRIX_XIM_ASM_0x6640412B "mova.tvr32 4, 2, 2, 0"
#define MATRIX_XIM_ASM_0x685861AB "mova.tvr64 5, 3, 3, 1"
#define MATRIX_XIM_ASM_0x6A02842B "mova.vtr8 5, 0, 2, 0"
#define MATRIX_XIM_ASM_0x6C0B30AB "mova.vtr16 6, 1, 1, 1, 1"
#define MATRIX_XIM_ASM_0x6E00C12B "mova.vtr32 1, 2, 2, 0"
#define MATRIX_XIM_ASM_0x700961AB "mova.vtr64 2, 3, 3, 1"
#define MATRIX_XIM_ASM_0x72600A2B "mova.av 6, 0, 5"
#define MATRIX_XIM_ASM_0x74018A2B "mova.va 3, 0, 5"

#endif  // TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_ASM_H_
