/*
 * PHINE VU9P CoralNPU 最小上板串口打印程序。
 *
 * 当前测试目标很小：
 *   - CPU 从片上 ROM 的 0x10000000 启动；
 *   - 裸机启动代码完成栈、data、bss 初始化；
 *   - C 程序初始化 UART1；
 *   - UART1 周期性打印 alive 信息。
 *
 * 注意：CoralNPU 在 FPGA 顶层中是完整例化的；这个软件只选择最小可观测路径
 * UART1 作为第一阶段 bring-up 的外部现象。
 */

#include <stdint.h>

#define UART1_BASE 0x40010000u
#define UART_CTRL_OFFSET 0x10u
#define UART_STATUS_OFFSET 0x14u
#define UART_WDATA_OFFSET 0x1cu

#define UART_STATUS_TX_FULL_MASK 0x00000001u

/*
 * OpenTitan UART 的 ctrl 寄存器中，原工程 uart.c 使用：
 *   ctrl = (nco << 16) | 3
 *
 * 这里的 3 表示打开 TX/RX；nco 决定波特率。
 * chip_phine_vu9p.sv 默认 ClockFrequencyMhz=50，因此：
 *   nco = floor((115200 << 20) / 50_000_000) = 2415 = 0x096f
 *
 * 这样可以避免在裸机程序中引入 64-bit 除法和 libgcc 依赖。
 */
#define UART_NCO_115200_ON_50MHZ 0x096fu
#define UART_CTRL_TX_RX_ENABLE 0x00000003u

#define BOOT_ADDR 0x10000000u
#define DTCM_ADDR 0x00010000u

static volatile uint32_t scratch_words[4];

static inline void mmio_write32(uint32_t addr, uint32_t value) {
  *(volatile uint32_t *)(uintptr_t)addr = value;
}

static inline uint32_t mmio_read32(uint32_t addr) {
  return *(volatile uint32_t *)(uintptr_t)addr;
}

static void uart_init(void) {
  const uint32_t ctrl =
      (UART_NCO_115200_ON_50MHZ << 16) | UART_CTRL_TX_RX_ENABLE;
  mmio_write32(UART1_BASE + UART_CTRL_OFFSET, ctrl);
}

static void uart_putc(char ch) {
  while ((mmio_read32(UART1_BASE + UART_STATUS_OFFSET) &
          UART_STATUS_TX_FULL_MASK) != 0u) {
    asm volatile("nop");
  }

  mmio_write32(UART1_BASE + UART_WDATA_OFFSET, (uint32_t)ch);
}

static void uart_puts(const char *text) {
  while (*text != '\0') {
    uart_putc(*text);
    ++text;
  }
}

static void uart_put_hex32(uint32_t value) {
  static const char hex[] = "0123456789ABCDEF";

  for (int shift = 28; shift >= 0; shift -= 4) {
    uart_putc(hex[(value >> shift) & 0x0fu]);
  }
}

static void delay_loop(uint32_t rounds) {
  for (volatile uint32_t i = 0; i < rounds; ++i) {
    asm volatile("nop");
  }
}

static void run_dtcm_smoke_check(void) {
  scratch_words[0] = 0x434f5241u; /* "CORA" */
  scratch_words[1] = 0x4c4e5055u; /* "LNPU" */
  scratch_words[2] = scratch_words[0] ^ scratch_words[1];
  scratch_words[3] = scratch_words[2] + 0x12345678u;

  uart_puts("dtcm_check=0x");
  uart_put_hex32(scratch_words[3]);
  uart_puts("\r\n");
}

int main(void) {
  uint32_t heartbeat = 0;

  uart_init();

  uart_puts("\r\n");
  uart_puts("coralnpu_vu9p_uart_smoke_start\r\n");
  uart_puts("boot_addr=0x");
  uart_put_hex32(BOOT_ADDR);
  uart_puts("\r\n");
  uart_puts("uart1_base=0x");
  uart_put_hex32(UART1_BASE);
  uart_puts("\r\n");
  uart_puts("dtcm_base=0x");
  uart_put_hex32(DTCM_ADDR);
  uart_puts("\r\n");

  run_dtcm_smoke_check();

  for (;;) {
    uart_puts("alive=0x");
    uart_put_hex32(heartbeat);
    uart_puts("\r\n");
    ++heartbeat;
    delay_loop(500000u);
  }

  return 0;
}
