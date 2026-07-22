#include <stddef.h>
#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_instr_asm.h"
#include "tests/cocotb/matrix/ml_ops/matrix_instr_encoding.h"

extern "C" volatile uint32_t matrix_step_status;

// asm volatile 是 GNU C/C++ 内联汇编语法：
//   asm(...) 把字符串里的汇编直接塞进指令流。
//   volatile 告诉编译器这段汇编有副作用，不能删除或重排。
//   "memory" clobber 告诉编译器内存状态可能变化，避免它跨矩阵指令乱优化访存。
#define MATRIX_EMIT_XIM_STATUS_AND_EBREAK(word, step_id) \
  do { \
    asm volatile(MATRIX_XIM_ASM_FOR_WORD(word) "\n" ::: "memory"); \
    matrix_step_status = 0x2000u | (step_id); \
    asm volatile("ebreak\n" ::: "memory"); \
  } while (0)

#define MATRIX_EMIT_XIM_ONLY(word) \
  do { \
    asm volatile(MATRIX_XIM_ASM_FOR_WORD(word) "\n" ::: "memory"); \
  } while (0)

// __attribute__((noinline)) 是 GCC/Clang 扩展语法，禁止内联。
// 每条 step 保留独立函数，波形和 objdump 里更容易定位当前执行的是哪条指令。
// 函数名使用 matrix_step_ + SME 原始名称，是为了让测试代码和指令表一眼能对上。
// matrix_step_smopa_4way() 只发射 SMOPA (4-way) 的机器码和紧随其后的 ebreak。
extern "C" __attribute__((noinline)) void matrix_step_smopa_4way() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SMOPA_4WAY, 1u);
}

// matrix_step_smops_4way() 只发射 SMOPS (4-way)，用于检查 subtract 外积通路。
extern "C" __attribute__((noinline)) void matrix_step_smops_4way() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SMOPS_4WAY, 2u);
}

// matrix_step_sumopa() 只发射 SUMOPA，用于检查 signed/unsigned 混合外积 add 通路。
extern "C" __attribute__((noinline)) void matrix_step_sumopa() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SUMOPA, 3u);
}

// matrix_step_sumops() 只发射 SUMOPS，用于检查 signed/unsigned 混合外积 subtract 通路。
extern "C" __attribute__((noinline)) void matrix_step_sumops() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SUMOPS, 4u);
}

// matrix_step_umopa_4way() 只发射 UMOPA (4-way)，用于检查 unsigned/unsigned add 通路。
extern "C" __attribute__((noinline)) void matrix_step_umopa_4way() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_UMOPA_4WAY, 5u);
}

// matrix_step_umops_4way() 只发射 UMOPS (4-way)，用于检查 unsigned/unsigned subtract 通路。
extern "C" __attribute__((noinline)) void matrix_step_umops_4way() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_UMOPS_4WAY, 6u);
}

// matrix_step_usmopa() 只发射 USMOPA，用于检查 unsigned/signed 混合外积 add 通路。
extern "C" __attribute__((noinline)) void matrix_step_usmopa() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_USMOPA, 7u);
}

// matrix_step_usmops() 只发射 USMOPS，用于检查 unsigned/signed 混合外积 subtract 通路。
extern "C" __attribute__((noinline)) void matrix_step_usmops() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_USMOPS, 8u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmopah() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMOPAH, 9u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmopas() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMOPAS, 10u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmopsh() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMOPSH, 11u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmopss() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMOPSS, 12u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmopa_wide() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMOPA_WIDE, 13u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmops_wide() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMOPS_WIDE, 14u);
}

extern "C" __attribute__((noinline)) void matrix_step_bfmopa() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_BFMOPA, 15u);
}

extern "C" __attribute__((noinline)) void matrix_step_bfmops() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_BFMOPS, 16u);
}

extern "C" __attribute__((noinline)) void matrix_step_fdot_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FDOT_2V, 17u);
}

extern "C" __attribute__((noinline)) void matrix_step_fdot_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FDOT_4V, 18u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmla_fp32_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMLA_FP32_2V, 19u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmla_fp16_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMLA_FP16_2V, 20u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmla_fp32_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMLA_FP32_4V, 21u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmla_fp16_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMLA_FP16_4V, 22u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmlal_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMLAL_2V, 23u);
}

extern "C" __attribute__((noinline)) void matrix_step_fmlal_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_FMLAL_4V, 24u);
}

extern "C" __attribute__((noinline)) void matrix_step_sdot_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SDOT_2V, 25u);
}

extern "C" __attribute__((noinline)) void matrix_step_sdot_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SDOT_4V, 26u);
}

extern "C" __attribute__((noinline)) void matrix_step_udot_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_UDOT_2V, 27u);
}

extern "C" __attribute__((noinline)) void matrix_step_udot_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_UDOT_4V, 28u);
}

extern "C" __attribute__((noinline)) void matrix_step_smlal_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SMLAL_2V, 29u);
}

extern "C" __attribute__((noinline)) void matrix_step_smlal_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SMLAL_4V, 30u);
}

extern "C" __attribute__((noinline)) void matrix_step_smlall_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SMLALL_2V, 31u);
}

extern "C" __attribute__((noinline)) void matrix_step_smlall_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_SMLALL_4V, 32u);
}

extern "C" __attribute__((noinline)) void matrix_step_umlal_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_UMLAL_2V, 33u);
}

extern "C" __attribute__((noinline)) void matrix_step_umlal_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_UMLAL_4V, 34u);
}

extern "C" __attribute__((noinline)) void matrix_step_umlall_2v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_UMLALL_2V, 35u);
}

extern "C" __attribute__((noinline)) void matrix_step_umlall_4v() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_UMLALL_4V, 36u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_t2v_b_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_T2V_B_SINGLE, 37u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_t2v_h_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_T2V_H_SINGLE, 38u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_t2v_s_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_T2V_S_SINGLE, 39u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_t2v_d_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_T2V_D_SINGLE, 40u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_t2v_q_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_T2V_Q_SINGLE, 41u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2t_b_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2T_B_SINGLE, 42u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2t_h_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2T_H_SINGLE, 43u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2t_s_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2T_S_SINGLE, 44u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2t_d_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2T_D_SINGLE, 45u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2t_q_single() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2T_Q_SINGLE, 46u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_t2v_b_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_T2V_B_4R, 47u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_t2v_h_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_T2V_H_4R, 48u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_t2v_s_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_T2V_S_4R, 49u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_t2v_d_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_T2V_D_4R, 50u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2t_b_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2T_B_4R, 51u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2t_h_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2T_H_4R, 52u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2t_s_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2T_S_4R, 53u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2t_d_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2T_D_4R, 54u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_a2v_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_A2V_4R, 55u);
}

extern "C" __attribute__((noinline)) void matrix_step_mova_v2a_4r() {
  MATRIX_EMIT_XIM_STATUS_AND_EBREAK(MATRIX_WORD_MOVA_V2A_4R, 56u);
}

// MatrixRunSelectedStep() 是 step_id 到具体 SME 指令函数的分发入口。
// 它这样命名是为了强调：C++ 只根据 cocotb 写入的 step_id 选择一条指令，
// 不在这里写矩阵算法循环。
extern "C" void MatrixRunSelectedStep(uint32_t step_id) {
  // 这个 switch 是 C/C++ 多路分支语法。每个 case 只调用一个 step 函数，
  // 因此一次 run_to_halt() 只会执行一条矩阵指令。
  switch (step_id) {
    case 1:
      matrix_step_smopa_4way();
      break;
    case 2:
      matrix_step_smops_4way();
      break;
    case 3:
      matrix_step_sumopa();
      break;
    case 4:
      matrix_step_sumops();
      break;
    case 5:
      matrix_step_umopa_4way();
      break;
    case 6:
      matrix_step_umops_4way();
      break;
    case 7:
      matrix_step_usmopa();
      break;
    case 8:
      matrix_step_usmops();
      break;
    case 9:
      matrix_step_fmopah();
      break;
    case 10:
      matrix_step_fmopas();
      break;
    case 11:
      matrix_step_fmopsh();
      break;
    case 12:
      matrix_step_fmopss();
      break;
    case 13:
      matrix_step_fmopa_wide();
      break;
    case 14:
      matrix_step_fmops_wide();
      break;
    case 15:
      matrix_step_bfmopa();
      break;
    case 16:
      matrix_step_bfmops();
      break;
    case 17:
      matrix_step_fdot_2v();
      break;
    case 18:
      matrix_step_fdot_4v();
      break;
    case 19:
      matrix_step_fmla_fp32_2v();
      break;
    case 20:
      matrix_step_fmla_fp16_2v();
      break;
    case 21:
      matrix_step_fmla_fp32_4v();
      break;
    case 22:
      matrix_step_fmla_fp16_4v();
      break;
    case 23:
      matrix_step_fmlal_2v();
      break;
    case 24:
      matrix_step_fmlal_4v();
      break;
    case 25:
      matrix_step_sdot_2v();
      break;
    case 26:
      matrix_step_sdot_4v();
      break;
    case 27:
      matrix_step_udot_2v();
      break;
    case 28:
      matrix_step_udot_4v();
      break;
    case 29:
      matrix_step_smlal_2v();
      break;
    case 30:
      matrix_step_smlal_4v();
      break;
    case 31:
      matrix_step_smlall_2v();
      break;
    case 32:
      matrix_step_smlall_4v();
      break;
    case 33:
      matrix_step_umlal_2v();
      break;
    case 34:
      matrix_step_umlal_4v();
      break;
    case 35:
      matrix_step_umlall_2v();
      break;
    case 36:
      matrix_step_umlall_4v();
      break;
    case 37:
      matrix_step_mova_t2v_b_single();
      break;
    case 38:
      matrix_step_mova_t2v_h_single();
      break;
    case 39:
      matrix_step_mova_t2v_s_single();
      break;
    case 40:
      matrix_step_mova_t2v_d_single();
      break;
    case 41:
      matrix_step_mova_t2v_q_single();
      break;
    case 42:
      matrix_step_mova_v2t_b_single();
      break;
    case 43:
      matrix_step_mova_v2t_h_single();
      break;
    case 44:
      matrix_step_mova_v2t_s_single();
      break;
    case 45:
      matrix_step_mova_v2t_d_single();
      break;
    case 46:
      matrix_step_mova_v2t_q_single();
      break;
    case 47:
      matrix_step_mova_t2v_b_4r();
      break;
    case 48:
      matrix_step_mova_t2v_h_4r();
      break;
    case 49:
      matrix_step_mova_t2v_s_4r();
      break;
    case 50:
      matrix_step_mova_t2v_d_4r();
      break;
    case 51:
      matrix_step_mova_v2t_b_4r();
      break;
    case 52:
      matrix_step_mova_v2t_h_4r();
      break;
    case 53:
      matrix_step_mova_v2t_s_4r();
      break;
    case 54:
      matrix_step_mova_v2t_d_4r();
      break;
    case 55:
      matrix_step_mova_a2v_4r();
      break;
    case 56:
      matrix_step_mova_v2a_4r();
      break;
    default:
      // 非法 step_id 不发矩阵指令，直接断点停住，方便 cocotb 报清楚配置错误。
      asm volatile("ebreak\n" ::: "memory");
      break;
  }
}

extern "C" void MatrixRunSelectedStepNoEbreak(uint32_t step_id) {
  switch (step_id) {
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
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPAH);
      break;
    case 10:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPAS);
      break;
    case 11:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPSH);
      break;
    case 12:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPSS);
      break;
    case 13:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPA_WIDE);
      break;
    case 14:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMOPS_WIDE);
      break;
    case 15:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_BFMOPA);
      break;
    case 16:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_BFMOPS);
      break;
    case 17:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FDOT_2V);
      break;
    case 18:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FDOT_4V);
      break;
    case 19:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLA_FP32_2V);
      break;
    case 20:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLA_FP16_2V);
      break;
    case 21:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLA_FP32_4V);
      break;
    case 22:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLA_FP16_4V);
      break;
    case 23:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLAL_2V);
      break;
    case 24:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_FMLAL_4V);
      break;
    case 25:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SDOT_2V);
      break;
    case 26:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SDOT_4V);
      break;
    case 27:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UDOT_2V);
      break;
    case 28:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UDOT_4V);
      break;
    case 29:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SMLAL_2V);
      break;
    case 30:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SMLAL_4V);
      break;
    case 31:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SMLALL_2V);
      break;
    case 32:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_SMLALL_4V);
      break;
    case 33:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UMLAL_2V);
      break;
    case 34:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UMLAL_4V);
      break;
    case 35:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UMLALL_2V);
      break;
    case 36:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_UMLALL_4V);
      break;
    case 37:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_B_SINGLE);
      break;
    case 38:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_H_SINGLE);
      break;
    case 39:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_S_SINGLE);
      break;
    case 40:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_D_SINGLE);
      break;
    case 41:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_Q_SINGLE);
      break;
    case 42:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_B_SINGLE);
      break;
    case 43:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_H_SINGLE);
      break;
    case 44:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_S_SINGLE);
      break;
    case 45:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_D_SINGLE);
      break;
    case 46:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_Q_SINGLE);
      break;
    case 47:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_B_4R);
      break;
    case 48:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_H_4R);
      break;
    case 49:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_S_4R);
      break;
    case 50:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_T2V_D_4R);
      break;
    case 51:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_B_4R);
      break;
    case 52:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_H_4R);
      break;
    case 53:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_S_4R);
      break;
    case 54:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2T_D_4R);
      break;
    case 55:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_A2V_4R);
      break;
    case 56:
      MATRIX_EMIT_XIM_ONLY(MATRIX_WORD_MOVA_V2A_4R);
      break;
    default:
      break;
  }
}
