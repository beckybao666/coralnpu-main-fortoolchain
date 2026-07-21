#include <stddef.h>
#include <stdint.h>

#include "sw/utils/utils.h"
#include "tests/cocotb/matrix/ml_ops/matrix_instr_encoding.h"

// extern "C" 是 C++ 语法：要求下面这些符号按 C ABI 导出名字，
// 防止 C++ name mangling。这样 cocotb 用 ELF symbol table 查
// "matrix_step_id" 时能查到这个原始名字。
extern "C" {

#define MATRIX_COCOTB_ABI __attribute__((section(".data"), used))
#define MATRIX_COCOTB_ALIGNED_ABI __attribute__((section(".data"), used, aligned(32)))

// volatile 是 C/C++ 关键字：告诉编译器这些变量可能被硬件或 cocotb 改写，
// 不能把读写优化掉。这里 cocotb 会在 run_to_halt() 前写 matrix_step_id。
volatile uint32_t matrix_step_id MATRIX_COCOTB_ABI = 0xffffffffu;
volatile uint32_t matrix_step_go MATRIX_COCOTB_ABI = 0;
volatile uint32_t matrix_sequence_mode MATRIX_COCOTB_ABI = 0;
volatile uint32_t matrix_step_expected_word MATRIX_COCOTB_ABI = 0xeeeeeeeeu;
volatile uint32_t matrix_step_status MATRIX_COCOTB_ABI = 0xdead0000u;
volatile uint32_t matrix_step_cycle_start MATRIX_COCOTB_ABI = 0xccccccccu;

// alignas(32) 是 C++ 对齐说明。矩阵 LSU 是 256-bit，也就是 32 bytes；
// buffer 按 32 字节对齐，后续 LD1/ST1 bring-up 时波形更容易看。
volatile int8_t matrix_lhs_input[512] MATRIX_COCOTB_ALIGNED_ABI = {1};
volatile int8_t matrix_rhs_input[512] MATRIX_COCOTB_ALIGNED_ABI = {1};
volatile int32_t matrix_output[256] MATRIX_COCOTB_ALIGNED_ABI = {1};

// 这个 plan 只是把裸机程序里的 buffer 地址导出来，供 cocotb 和波形核对。
// Stage 1 定点外积直接 backdoor 写 ZRF/PRF/ZA，不依赖 LD/ST 指令取这些地址。
volatile MatrixMsrfAddressPlan matrix_msrf_address_plan MATRIX_COCOTB_ABI = {
    1,
    1,
    1,
    1,
    1,
};

}  // extern "C"

// 这个函数在 matrix_instr_steps.cc 中定义。
// 函数名 MatrixRunSelectedStep 表达的意思是：根据 matrix_step_id 运行当前被选择的 step。
extern "C" void MatrixRunSelectedStep(uint32_t step_id);
extern "C" void MatrixRunSelectedStepNoEbreak(uint32_t step_id);

static int RunMatrixSequenceMode() {
  matrix_step_go = 0;
  matrix_step_status = 0x50000000u;

  while (true) {
    while (matrix_step_go != (0x5a5a0000u | matrix_step_id)) {
      asm volatile("" ::: "memory");
    }

    uint32_t step_id = matrix_step_id;
    matrix_step_go = 0;

    if (step_id == 0) {
      matrix_step_status = 0x5fff0000u;
      asm volatile("ebreak\n" ::: "memory");
      return 0;
    }

    MatrixInstrStepDesc desc = matrix_step_desc(step_id);
    matrix_step_expected_word = desc.word;
    if (desc.step_id == 0) {
      matrix_step_status = 0xbad10000u | (step_id & 0xffffu);
      asm volatile("ebreak\n" ::: "memory");
      return 1;
    }

    matrix_step_status = 0x1200u | step_id;
    cycle_counter_reset();
    matrix_step_cycle_start = mcycle_read();
    MatrixRunSelectedStepNoEbreak(step_id);
    matrix_step_status = 0x2000u | step_id;
  }
}

// main() 是裸机 ELF 的入口函数。Fixture.run_to_halt() 会让 Core 从 ELF entry
// 开始执行，最终走到这里。它只负责准备测试 ABI，然后调用逐条指令发射函数。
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

  if (matrix_sequence_mode != 0) {
    return RunMatrixSequenceMode();
  }

  MatrixInstrStepDesc desc = matrix_step_desc(matrix_step_id);
  matrix_step_expected_word = desc.word;

  // status=0x1000 表示软件已经收到 cocotb 写入的 step_id，
  // 但还没有发射矩阵 .word。它不是完成标志。
  matrix_step_status = 0x1000u | matrix_step_id;

  matrix_step_status = 0x1100u | matrix_step_id;
  while (matrix_step_go != (0x5a5a0000u | matrix_step_id)) {
    asm volatile("" ::: "memory");
  }
  matrix_step_status = 0x1200u | matrix_step_id;

  cycle_counter_reset();
  matrix_step_cycle_start = mcycle_read();

  // 这里会执行一条矩阵 .word，然后立刻 ebreak。
  // ebreak 命中后 core 停住，所以正常情况下这个函数不会返回到下一行。
  MatrixRunSelectedStep(matrix_step_id);

  // 如果真的执行到这里，说明 ebreak/halt 没有按预期停住。
  // cocotb 应把它当作异常路径调查，而不是把它当成“完成标志”。
  matrix_step_status = 0xBAD00000u | matrix_step_id;
  return 1;
}
