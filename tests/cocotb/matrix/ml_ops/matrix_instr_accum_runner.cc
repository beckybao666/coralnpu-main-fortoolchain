#include <stddef.h>
#include <stdint.h>

#include "sw/utils/utils.h"
#include "tests/cocotb/matrix/ml_ops/matrix_instr_accum_encoding.h"

extern "C" {

#define MATRIX_COCOTB_ABI __attribute__((section(".data"), used))
#define MATRIX_COCOTB_ALIGNED_ABI __attribute__((section(".data"), used, aligned(32)))

volatile uint32_t matrix_accum_step_id MATRIX_COCOTB_ABI = 0xffffffffu;
volatile uint32_t matrix_accum_step_go MATRIX_COCOTB_ABI = 0;
volatile uint32_t matrix_accum_step_expected_word MATRIX_COCOTB_ABI = 0xeeeeeeeeu;
volatile uint32_t matrix_accum_step_status MATRIX_COCOTB_ABI = 0xdead0000u;
volatile uint32_t matrix_accum_step_cycle_start MATRIX_COCOTB_ABI = 0xccccccccu;

volatile int8_t matrix_lhs_input[512] MATRIX_COCOTB_ALIGNED_ABI = {1};
volatile int8_t matrix_rhs_input[512] MATRIX_COCOTB_ALIGNED_ABI = {1};
volatile int32_t matrix_output[256] MATRIX_COCOTB_ALIGNED_ABI = {1};

volatile MatrixMsrfAddressPlan matrix_msrf_address_plan MATRIX_COCOTB_ABI = {
    1,
    1,
    1,
    1,
    1,
};

}  // extern "C"

extern "C" void MatrixRunSelectedAccumStepNoEbreak(uint32_t step_id);

static int RunMatrixAccumSequence() {
  matrix_accum_step_go = 0;
  matrix_accum_step_status = 0x50000000u;

  while (true) {
    while (matrix_accum_step_go != (0x5a5a0000u | matrix_accum_step_id)) {
      asm volatile("" ::: "memory");
    }

    const uint32_t step_id = matrix_accum_step_id;
    matrix_accum_step_go = 0;

    if (step_id == 0u) {
      matrix_accum_step_status = 0x5fff0000u;
      asm volatile("ebreak\n" ::: "memory");
      return 0;
    }

    const MatrixAccumStepDesc desc = matrix_accum_step_desc(step_id);
    matrix_accum_step_expected_word = desc.word;
    if (desc.step_id == 0u) {
      matrix_accum_step_status = 0xbad10000u | (step_id & 0xffffu);
      asm volatile("ebreak\n" ::: "memory");
      return 1;
    }

    matrix_accum_step_status = 0x1200u | step_id;
    cycle_counter_reset();
    matrix_accum_step_cycle_start = mcycle_read();
    MatrixRunSelectedAccumStepNoEbreak(step_id);
    matrix_accum_step_status = 0x2000u | step_id;
  }
}

extern "C" int main() {
  MatrixMsrfAddressPlan plan = matrix_make_msrf_address_plan(
      matrix_lhs_input,
      matrix_rhs_input,
      matrix_output);
  matrix_msrf_address_plan.lhs_addr = plan.lhs_addr;
  matrix_msrf_address_plan.rhs_addr = plan.rhs_addr;
  matrix_msrf_address_plan.out_addr = plan.out_addr;
  matrix_msrf_address_plan.msrf_offset_zero = plan.msrf_offset_zero;
  matrix_msrf_address_plan.msrf_slice_base_zero = plan.msrf_slice_base_zero;

  return RunMatrixAccumSequence();
}
