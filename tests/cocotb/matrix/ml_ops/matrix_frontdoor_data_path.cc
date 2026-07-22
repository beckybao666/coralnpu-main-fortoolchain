#include <stdint.h>

#include "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h"

extern "C" {

#define MATRIX_FD_SECTION(name) \
  __attribute__((section(".matrix_frontdoor_data." name), used, aligned(32)))

volatile uint8_t matrix_fd_transport_input[256] MATRIX_FD_SECTION("transport_input") = {0};
volatile uint8_t matrix_fd_transport_output[256] MATRIX_FD_SECTION("transport_output") = {0};
volatile int8_t matrix_fd_lhs[512] MATRIX_FD_SECTION("lhs") = {0};
volatile int8_t matrix_fd_rhs[512] MATRIX_FD_SECTION("rhs") = {0};
volatile uint8_t matrix_fd_compute_output[256] MATRIX_FD_SECTION("compute_output") = {0};
volatile uint32_t matrix_fd_status MATRIX_FD_SECTION("status") = 0;
volatile uint32_t matrix_fd_checksum MATRIX_FD_SECTION("checksum") = 0;

}  // extern "C"

static void FillFrontdoorBuffers() {
  for (int i = 0; i < 256; ++i) {
    matrix_fd_transport_input[i] = static_cast<uint8_t>((i * 13 + 7) & 0xff);
    matrix_fd_transport_output[i] = 0;
    matrix_fd_compute_output[i] = 0;
  }

  for (int i = 0; i < 512; ++i) {
    matrix_fd_lhs[i] = static_cast<int8_t>((0x10 + i * 3) & 0xff);
    matrix_fd_rhs[i] = static_cast<int8_t>((0x30 + i * 5) & 0xff);
  }
}

static uint32_t ComputeTransportChecksum() {
  uint32_t checksum = 0;
  for (int i = 0; i < 256; ++i) {
    checksum = (checksum << 5) ^ (checksum >> 2) ^ matrix_fd_transport_output[i];
  }
  return checksum;
}

static void ProgramMsrfAndPrf() {
  asm volatile("lim 1, 21, 1\n" ::: "memory");
  asm volatile("lim 2, 0, 0\n" ::: "memory");
  asm volatile("lim 3, 21, 1\n" ::: "memory");
  asm volatile("lim 4, 256, 0\n" ::: "memory");
  asm volatile("lim 5, 21, 1\n" ::: "memory");
  asm volatile("lim 6, 512, 0\n" ::: "memory");
  asm volatile("lim 7, 21, 1\n" ::: "memory");
  asm volatile("lim 8, 1024, 0\n" ::: "memory");
  asm volatile("lim 9, 21, 1\n" ::: "memory");
  asm volatile("lim 10, 1536, 0\n" ::: "memory");
  asm volatile("lim 12, 0, 0\n" ::: "memory");
}

static void RunTransportPath() {
  asm volatile("zero\n" ::: "memory");
  asm volatile("ldr 1, 2, 0, 0\n" ::: "memory");
  asm volatile("str 3, 4, 0, 0\n" ::: "memory");
}

static void RunComputePath() {
  asm volatile("zero\n" ::: "memory");
  asm volatile("ld1b 5, 6, 0, 0, 0, 0\n" ::: "memory");
  asm volatile("mova.tvs8 0, 0, 0, 0, 0\n" ::: "memory");
  asm volatile("ld1b 7, 8, 0, 0, 0, 0\n" ::: "memory");
  asm volatile("mova.tvs8 1, 0, 0, 0, 0\n" ::: "memory");
  asm volatile("zero\n" ::: "memory");
  asm volatile("smopa 0, 1, 2, 0, 1\n" ::: "memory");
  asm volatile("st1w 0, 9, 10, 0, 3, 0, 0\n" ::: "memory");
}

extern "C" int main() {
  matrix_fd_status = 0x1000u;
  FillFrontdoorBuffers();

  matrix_fd_status = 0x1100u;
  ProgramMsrfAndPrf();

  matrix_fd_status = 0x1200u;
  RunTransportPath();
  matrix_fd_checksum = ComputeTransportChecksum();

  matrix_fd_status = 0x1300u;
  RunComputePath();

  matrix_fd_status = 0x2000u;
  asm volatile("ebreak\n" ::: "memory");
  return 0;
}
