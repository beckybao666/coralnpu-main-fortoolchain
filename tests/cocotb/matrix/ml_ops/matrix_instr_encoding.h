#ifndef TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_ENCODING_H_
#define TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_ENCODING_H_

#include <stddef.h>
#include <stdint.h>

// #define 是 C/C++ 预处理宏：编译器真正编译前，会把宏名替换为右侧常量。
// 这里用十六进制常量喂给 .word；注释保留带下划线的二进制字段，便于人工对照编码表。
// SME 指令名称只作为注释使用；硬件判断必须以 RTL decode 的 opcode/funct 字段为准。
#define MATRIX_WORD_SMOPA_4WAY   0x162F462B  // 0b0001011_00010_111_101_00011_00_0101011
#define MATRIX_WORD_SMOPS_4WAY   0x184DCAAB  // 0b0001100_00100_110_111_00101_01_0101011
#define MATRIX_WORD_SUMOPA       0x1A6B8F2B  // 0b0001101_00110_101_110_00111_10_0101011
#define MATRIX_WORD_SUMOPS       0x1C8F13AB  // 0b0001110_01000_111_100_01001_11_0101011
#define MATRIX_WORD_UMOPA_4WAY   0x1EA9562B  // 0b0001111_01010_100_101_01011_00_0101011
#define MATRIX_WORD_UMOPS_4WAY   0x20CB1AAB  // 0b0010000_01100_101_100_01101_01_0101011
#define MATRIX_WORD_USMOPA       0x22ECDF2B  // 0b0010001_01110_110_011_01111_10_0101011
#define MATRIX_WORD_USMOPS       0x2507A3AB  // 0b0010010_10000_011_110_10001_11_0101011
#define MATRIX_WORD_FMOPAH       0x0724662B  // 0b0000011_10010_010_001_10011_00_0101011
#define MATRIX_WORD_FMOPAS       0x0942AAAB  // 0b0000100_10100_001_010_10101_01_0101011
#define MATRIX_WORD_FMOPSH       0x0B61EEAB  // 0b0000101_10110_000_111_10111_01_0101011
#define MATRIX_WORD_FMOPSS       0x0D8E332B  // 0b0000110_11000_111_000_11001_10_0101011
#define MATRIX_WORD_FMOPA_WIDE   0x0FA5B7AB  // 0b0000111_11010_010_110_11011_11_0101011
#define MATRIX_WORD_FMOPS_WIDE   0x11CCBA2B  // 0b0001000_11100_110_010_11101_00_0101011
#define MATRIX_WORD_BFMOPA       0x13EA7EAB  // 0b0001001_11110_101_001_11111_01_0101011
#define MATRIX_WORD_BFMOPS       0x1403432B  // 0b0001010_00000_001_101_00001_10_0101011
#define MATRIX_WORD_FDOT_2V       0x3B20822B
#define MATRIX_WORD_FDOT_4V       0x3CA0A42B
#define MATRIX_WORD_FMLA_FP32_2V  0x3F61C62B
#define MATRIX_WORD_FMLA_FP16_2V  0x4182682B
#define MATRIX_WORD_FMLA_FP32_4V  0x42C10A2B
#define MATRIX_WORD_FMLA_FP16_4V  0x44E1AC2B
#define MATRIX_WORD_FMLAL_2V      0x47A2C22B
#define MATRIX_WORD_FMLAL_4V      0x4880642B
#define MATRIX_WORD_SDOT_2V       0x4BC30E2B
#define MATRIX_WORD_SDOT_4V       0x4C02202B
#define MATRIX_WORD_UDOT_2V       0x4FE3C42B
#define MATRIX_WORD_UDOT_4V       0x5022E62B
#define MATRIX_WORD_SMLAL_2V      0x5204062B
#define MATRIX_WORD_SMLAL_4V      0x5443202B
#define MATRIX_WORD_SMLALL_2V     0x5624C02B
#define MATRIX_WORD_SMLALL_4V     0x5863F02B
#define MATRIX_WORD_UMLAL_2V      0x5A45022B
#define MATRIX_WORD_UMLAL_4V      0x5C80242B
#define MATRIX_WORD_UMLALL_2V     0x5E65D02B
#define MATRIX_WORD_UMLALL_4V     0x60A0E02B
#define MATRIX_WORD_MOVA_T2V_B_SINGLE  0x26038A2B
#define MATRIX_WORD_MOVA_T2V_H_SINGLE  0x281BACAB
#define MATRIX_WORD_MOVA_T2V_S_SINGLE  0x2A23C72B
#define MATRIX_WORD_MOVA_T2V_D_SINGLE  0x2C3BF2AB
#define MATRIX_WORD_MOVA_T2V_Q_SINGLE  0x2E4384AB
#define MATRIX_WORD_MOVA_V2T_B_SINGLE  0x31038A2B
#define MATRIX_WORD_MOVA_V2T_H_SINGLE  0x331BACAB
#define MATRIX_WORD_MOVA_V2T_S_SINGLE  0x3523C72B
#define MATRIX_WORD_MOVA_V2T_D_SINGLE  0x373BF2AB
#define MATRIX_WORD_MOVA_V2T_Q_SINGLE  0x394384AB
#define MATRIX_WORD_MOVA_T2V_B_4R      0x6220042B
#define MATRIX_WORD_MOVA_T2V_H_4R      0x643830AB
#define MATRIX_WORD_MOVA_T2V_S_4R      0x6640412B
#define MATRIX_WORD_MOVA_T2V_D_4R      0x685861AB
#define MATRIX_WORD_MOVA_V2T_B_4R      0x6A02842B
#define MATRIX_WORD_MOVA_V2T_H_4R      0x6C0B30AB
#define MATRIX_WORD_MOVA_V2T_S_4R      0x6E00C12B
#define MATRIX_WORD_MOVA_V2T_D_4R      0x700961AB
#define MATRIX_WORD_MOVA_A2V_4R        0x72600A2B
#define MATRIX_WORD_MOVA_V2A_4R        0x74018A2B

// enum class 是 C++ 的强类型枚举。相比普通 enum，它不会隐式混到 int 里，
// 因此在代码里更容易看出 matrix_step_id 的合法取值范围。
enum class MatrixInstrStep : uint32_t {
  kSmopa4Way = 1,
  kSmops4Way = 2,
  kSumopa = 3,
  kSumops = 4,
  kUmopa4Way = 5,
  kUmops4Way = 6,
  kUsmopa = 7,
  kUsmops = 8,
  kFmopah = 9,
  kFmopas = 10,
  kFmopsh = 11,
  kFmopss = 12,
  kFmopaWide = 13,
  kFmopsWide = 14,
  kBfmopa = 15,
  kBfmops = 16,
  kFdot2V = 17,
  kFdot4V = 18,
  kFmlaFp322V = 19,
  kFmlaFp162V = 20,
  kFmlaFp324V = 21,
  kFmlaFp164V = 22,
  kFmlal2V = 23,
  kFmlal4V = 24,
  kSdot2V = 25,
  kSdot4V = 26,
  kUdot2V = 27,
  kUdot4V = 28,
  kSmlal2V = 29,
  kSmlal4V = 30,
  kSmlall2V = 31,
  kSmlall4V = 32,
  kUmlal2V = 33,
  kUmlal4V = 34,
  kUmlall2V = 35,
  kUmlall4V = 36,
  kMovaT2vBSingle = 37,
  kMovaT2vHSingle = 38,
  kMovaT2vSSingle = 39,
  kMovaT2vDSingle = 40,
  kMovaT2vQSingle = 41,
  kMovaV2tBSingle = 42,
  kMovaV2tHSingle = 43,
  kMovaV2tSSingle = 44,
  kMovaV2tDSingle = 45,
  kMovaV2tQSingle = 46,
  kMovaT2vB4R = 47,
  kMovaT2vH4R = 48,
  kMovaT2vS4R = 49,
  kMovaT2vD4R = 50,
  kMovaV2tB4R = 51,
  kMovaV2tH4R = 52,
  kMovaV2tS4R = 53,
  kMovaV2tD4R = 54,
  kMovaA2v4R = 55,
  kMovaV2a4R = 56,
};

// struct 是 C++ 结构体。这个类型描述“一条测试 step 的软件可见元数据”。
// cocotb 主要写 matrix_step_id；这些字段用于 C++ 侧记录期望机器码，方便波形和日志核对。
struct MatrixInstrStepDesc {
  uint32_t step_id;
  uint32_t word;
  uint8_t zada;
  uint8_t pm;
  uint8_t pn;
  uint8_t zn;
  uint8_t zm;
};

// static inline 是头文件里定义小函数的常用写法：
//   static 表示这个函数只在当前编译单元内部可见，避免多个 .cc include 后链接重定义。
//   inline 允许编译器把函数体展开到调用点，也表达“这个 helper 很短，可以放在头文件”。
// 函数命名为 matrix_step_desc，是因为它返回的是 matrix 指令逐条测试 step 的描述信息。
static inline MatrixInstrStepDesc matrix_step_desc(uint32_t step_id) {
  switch (step_id) {
    case 1:
      return {1, MATRIX_WORD_SMOPA_4WAY, 0, 7, 5, 2, 3};
    case 2:
      return {2, MATRIX_WORD_SMOPS_4WAY, 1, 6, 7, 4, 5};
    case 3:
      return {3, MATRIX_WORD_SUMOPA, 2, 5, 6, 6, 7};
    case 4:
      return {4, MATRIX_WORD_SUMOPS, 3, 7, 4, 8, 9};
    case 5:
      return {5, MATRIX_WORD_UMOPA_4WAY, 0, 4, 5, 10, 11};
    case 6:
      return {6, MATRIX_WORD_UMOPS_4WAY, 1, 5, 4, 12, 13};
    case 7:
      return {7, MATRIX_WORD_USMOPA, 2, 6, 3, 14, 15};
    case 8:
      return {8, MATRIX_WORD_USMOPS, 3, 3, 6, 16, 17};
    case 9:
      return {9, MATRIX_WORD_FMOPAH, 0, 2, 1, 18, 19};
    case 10:
      return {10, MATRIX_WORD_FMOPAS, 1, 1, 2, 20, 21};
    case 11:
      return {11, MATRIX_WORD_FMOPSH, 1, 0, 7, 22, 23};
    case 12:
      return {12, MATRIX_WORD_FMOPSS, 2, 7, 0, 24, 25};
    case 13:
      return {13, MATRIX_WORD_FMOPA_WIDE, 3, 2, 6, 26, 27};
    case 14:
      return {14, MATRIX_WORD_FMOPS_WIDE, 0, 6, 2, 28, 29};
    case 15:
      return {15, MATRIX_WORD_BFMOPA, 1, 5, 1, 30, 31};
    case 16:
      return {16, MATRIX_WORD_BFMOPS, 2, 1, 5, 0, 1};
    case 17:
      return {17, MATRIX_WORD_FDOT_2V, 0, 0, 0, 0, 0};
    case 18:
      return {18, MATRIX_WORD_FDOT_4V, 0, 0, 0, 0, 0};
    case 19:
      return {19, MATRIX_WORD_FMLA_FP32_2V, 0, 0, 0, 0, 0};
    case 20:
      return {20, MATRIX_WORD_FMLA_FP16_2V, 0, 0, 0, 0, 0};
    case 21:
      return {21, MATRIX_WORD_FMLA_FP32_4V, 0, 0, 0, 0, 0};
    case 22:
      return {22, MATRIX_WORD_FMLA_FP16_4V, 0, 0, 0, 0, 0};
    case 23:
      return {23, MATRIX_WORD_FMLAL_2V, 0, 0, 0, 0, 0};
    case 24:
      return {24, MATRIX_WORD_FMLAL_4V, 0, 0, 0, 0, 0};
    case 25:
      return {25, MATRIX_WORD_SDOT_2V, 0, 0, 0, 0, 0};
    case 26:
      return {26, MATRIX_WORD_SDOT_4V, 0, 0, 0, 0, 0};
    case 27:
      return {27, MATRIX_WORD_UDOT_2V, 0, 0, 0, 0, 0};
    case 28:
      return {28, MATRIX_WORD_UDOT_4V, 0, 0, 0, 0, 0};
    case 29:
      return {29, MATRIX_WORD_SMLAL_2V, 0, 0, 0, 0, 0};
    case 30:
      return {30, MATRIX_WORD_SMLAL_4V, 0, 0, 0, 0, 0};
    case 31:
      return {31, MATRIX_WORD_SMLALL_2V, 0, 0, 0, 0, 0};
    case 32:
      return {32, MATRIX_WORD_SMLALL_4V, 0, 0, 0, 0, 0};
    case 33:
      return {33, MATRIX_WORD_UMLAL_2V, 0, 0, 0, 0, 0};
    case 34:
      return {34, MATRIX_WORD_UMLAL_4V, 0, 0, 0, 0, 0};
    case 35:
      return {35, MATRIX_WORD_UMLALL_2V, 0, 0, 0, 0, 0};
    case 36:
      return {36, MATRIX_WORD_UMLALL_4V, 0, 0, 0, 0, 0};
    case 37:
      return {37, MATRIX_WORD_MOVA_T2V_B_SINGLE, 0, 0, 0, 0, 0};
    case 38:
      return {38, MATRIX_WORD_MOVA_T2V_H_SINGLE, 0, 0, 0, 0, 0};
    case 39:
      return {39, MATRIX_WORD_MOVA_T2V_S_SINGLE, 0, 0, 0, 0, 0};
    case 40:
      return {40, MATRIX_WORD_MOVA_T2V_D_SINGLE, 0, 0, 0, 0, 0};
    case 41:
      return {41, MATRIX_WORD_MOVA_T2V_Q_SINGLE, 0, 0, 0, 0, 0};
    case 42:
      return {42, MATRIX_WORD_MOVA_V2T_B_SINGLE, 0, 0, 0, 0, 0};
    case 43:
      return {43, MATRIX_WORD_MOVA_V2T_H_SINGLE, 0, 0, 0, 0, 0};
    case 44:
      return {44, MATRIX_WORD_MOVA_V2T_S_SINGLE, 0, 0, 0, 0, 0};
    case 45:
      return {45, MATRIX_WORD_MOVA_V2T_D_SINGLE, 0, 0, 0, 0, 0};
    case 46:
      return {46, MATRIX_WORD_MOVA_V2T_Q_SINGLE, 0, 0, 0, 0, 0};
    case 47:
      return {47, MATRIX_WORD_MOVA_T2V_B_4R, 0, 0, 0, 0, 0};
    case 48:
      return {48, MATRIX_WORD_MOVA_T2V_H_4R, 0, 0, 0, 0, 0};
    case 49:
      return {49, MATRIX_WORD_MOVA_T2V_S_4R, 0, 0, 0, 0, 0};
    case 50:
      return {50, MATRIX_WORD_MOVA_T2V_D_4R, 0, 0, 0, 0, 0};
    case 51:
      return {51, MATRIX_WORD_MOVA_V2T_B_4R, 0, 0, 0, 0, 0};
    case 52:
      return {52, MATRIX_WORD_MOVA_V2T_H_4R, 0, 0, 0, 0, 0};
    case 53:
      return {53, MATRIX_WORD_MOVA_V2T_S_4R, 0, 0, 0, 0, 0};
    case 54:
      return {54, MATRIX_WORD_MOVA_V2T_D_4R, 0, 0, 0, 0, 0};
    case 55:
      return {55, MATRIX_WORD_MOVA_A2V_4R, 0, 0, 0, 0, 0};
    case 56:
      return {56, MATRIX_WORD_MOVA_V2A_4R, 0, 0, 0, 0, 0};
    default:
      return {0, 0, 0, 0, 0, 0, 0};
  }
}

// 这个结构描述后续 LD/ST 类指令会用到的 MSRF 地址寄存器规划。
// Stage 1 外积通路暂不依赖它，但提前暴露符号能让 cocotb 初始化内存地址时保持同一套 ABI。
struct MatrixMsrfAddressPlan {
  uintptr_t lhs_addr;
  uintptr_t rhs_addr;
  uintptr_t out_addr;
  uint32_t msrf_offset_zero;
  uint32_t msrf_slice_base_zero;
};

// 函数名 matrix_make_msrf_address_plan 的含义：
//   matrix: 矩阵扩展测试相关。
//   make: 根据输入指针构造一个返回值。
//   msrf_address_plan: 返回值是 MSRF 地址寄存器应该写入的计划。
static inline MatrixMsrfAddressPlan matrix_make_msrf_address_plan(
    volatile const int8_t* lhs,
    volatile const int8_t* rhs,
    volatile int32_t* out) {
  MatrixMsrfAddressPlan plan = {
      // reinterpret_cast<uintptr_t>(lhs) 是 C++ 显式类型转换：
      // 把指针值按整数地址保存，便于 cocotb 或裸机程序检查 MSRF 应写入的地址。
      reinterpret_cast<uintptr_t>(lhs),
      reinterpret_cast<uintptr_t>(rhs),
      reinterpret_cast<uintptr_t>(out),
      0,
      0,
  };
  return plan;
}

#endif  // TESTS_COCOTB_MATRIX_ML_OPS_MATRIX_INSTR_ENCODING_H_
