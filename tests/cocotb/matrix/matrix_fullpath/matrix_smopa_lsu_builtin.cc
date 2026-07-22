#include <stdint.h>

#include <riscv_xim.h>

namespace {

// Fixed addresses inside the default 32 KiB DTCM window [0x10000, 0x18000).
constexpr uintptr_t kZ0InputAddress = 0x00015000u;
constexpr uintptr_t kOutputAddress = 0x00015400u;
constexpr uintptr_t kZ1InputAddress = 0x00016000u;
constexpr uintptr_t kPredicateAddress = 0x00017000u;
constexpr uintptr_t kStatusAddress = 0x00017100u;
constexpr uintptr_t kFailureDetailAddress = 0x00017104u;

constexpr uint32_t kOutputRowStride = 64u;
constexpr uint32_t kOutputBytes = 4u * kOutputRowStride;
constexpr uint8_t kOutputCanary = 0xA5u;

constexpr uint32_t kStatusStarted = 0x00001000u;
constexpr uint32_t kStatusMemoryReady = 0x00001100u;
constexpr uint32_t kStatusKernelStarted = 0x00001200u;
constexpr uint32_t kStatusPassed = 0x00002000u;
constexpr uint32_t kStatusFailed = 0xE0000000u;

// A is packed row-major into the low 16 bytes of Z0.
constexpr int8_t kZ0Input[16] = {
    1, 2, 3, 4,
    -1, 0, 1, 2,
    2, -2, 3, -3,
    7, 6, 5, 4,
};

// B is packed by column into the low 16 bytes of Z1.
constexpr int8_t kZ1Input[16] = {
    1, 5, -1, 2,
    2, 6, -2, 1,
    3, 7, -3, 0,
    4, 8, -4, -1,
};

constexpr int32_t kExpected[4][4] = {
    {16, 12, 8, 4},
    {2, -2, -6, -10},
    {-17, -17, -17, -17},
    {40, 44, 48, 52},
};

inline volatile uint8_t* BytePointer(uintptr_t address) {
  return reinterpret_cast<volatile uint8_t*>(address);
}

inline volatile uint32_t* WordPointer(uintptr_t address) {
  return reinterpret_cast<volatile uint32_t*>(address);
}

inline void MemoryFence() {
  asm volatile("fence rw, rw" ::: "memory");
}

void WriteStatus(uint32_t status, uint32_t detail) {
  *WordPointer(kFailureDetailAddress) = detail;
  *WordPointer(kStatusAddress) = status;
}

void InitializeTestMemory() {
  volatile uint8_t* const z0 = BytePointer(kZ0InputAddress);
  volatile uint8_t* const z1 = BytePointer(kZ1InputAddress);
  volatile uint8_t* const predicate = BytePointer(kPredicateAddress);
  volatile uint8_t* const output = BytePointer(kOutputAddress);

  for (uint32_t i = 0; i < 64u; ++i) {
    z0[i] = 0u;
    z1[i] = 0u;
    predicate[i] = 0u;
  }

  for (uint32_t i = 0; i < 16u; ++i) {
    z0[i] = static_cast<uint8_t>(kZ0Input[i]);
    z1[i] = static_cast<uint8_t>(kZ1Input[i]);
  }

  // P0 and P1 both load the same predicate image: low 16 bits active.
  predicate[0] = 0xFFu;
  predicate[1] = 0xFFu;

  for (uint32_t i = 0; i < kOutputBytes; ++i) {
    output[i] = kOutputCanary;
  }
}

uint32_t VerifyOutput() {
  for (uint32_t row = 0; row < 4u; ++row) {
    volatile uint32_t* const row_words =
        WordPointer(kOutputAddress + row * kOutputRowStride);
    for (uint32_t column = 0; column < 4u; ++column) {
      const int32_t actual = static_cast<int32_t>(row_words[column]);
      if (actual != kExpected[row][column]) {
        return 1u + row * 4u + column;
      }
    }

    volatile uint8_t* const row_bytes =
        BytePointer(kOutputAddress + row * kOutputRowStride);
    for (uint32_t byte = 16u; byte < kOutputRowStride; ++byte) {
      if (row_bytes[byte] != kOutputCanary) {
        return 0x100u + row * kOutputRowStride + byte;
      }
    }
  }
  return 0u;
}

}  // namespace

extern "C" int main() {
  WriteStatus(kStatusStarted, 0u);
  InitializeTestMemory();
  MemoryFence();
  WriteStatus(kStatusMemoryReady, 0u);
  WriteStatus(kStatusKernelStarted, 0u);
  MemoryFence();

  // Keep all 19 XIM instructions directly inside <main> and consecutive.
  __riscv_xim_lim(1, 0x015, 1);   // 0x7802B0AB: MSRF1  = 0x15000
  __riscv_xim_lim(2, 0x016, 1);   // 0x7802D12B: MSRF2  = 0x16000
  __riscv_xim_lim(3, 0x017, 1);   // 0x7802F1AB: MSRF3  = 0x17000
  __riscv_xim_lim(4, 0x015, 1);   // 0x7802B22B: MSRF4  = 0x15000
  __riscv_xim_lim(5, 0x400, 0);   // 0x788002AB: MSRF5  = 0x00400
  __riscv_xim_lim(6, 0x440, 0);   // 0x7888032B: MSRF6  = 0x00440
  __riscv_xim_lim(7, 0x480, 0);   // 0x789003AB: MSRF7  = 0x00480
  __riscv_xim_lim(8, 0x4C0, 0);   // 0x7898042B: MSRF8  = 0x004C0
  __riscv_xim_lim(12, 0, 0);      // 0x7800062B: MSRF12 = 0

  __riscv_xim_zldr(1, 0, 0);                 // 0x880000DB
  __riscv_xim_zldr(2, 0, 1);                 // 0x8800115B
  __riscv_xim_pldr(3, 0, 0);                 // 0x900001DB
  __riscv_xim_pldr(3, 0, 1);                 // 0x900011DB
  __riscv_xim_zero();                         // 0x7600002B
  __riscv_xim_smopa(0, 0, 1, 0, 1);         // 0x1602022B
  __riscv_xim_st1w(0, 4, 5, 0, 0, 0, 0);   // 0x5940025B
  __riscv_xim_st1w(0, 4, 6, 1, 0, 0, 0);   // 0x5984025B
  __riscv_xim_st1w(0, 4, 7, 2, 0, 0, 0);   // 0x59C8025B
  __riscv_xim_st1w(0, 4, 8, 3, 0, 0, 0);   // 0x5A0C025B
  MemoryFence();

  const uint32_t failure = VerifyOutput();
  if (failure == 0u) {
    WriteStatus(kStatusPassed, 0u);
  } else {
    WriteStatus(kStatusFailed | failure, failure);
  }

  MemoryFence();
  asm volatile("ebreak" ::: "memory");
  return failure == 0u ? 0 : 1;
}
