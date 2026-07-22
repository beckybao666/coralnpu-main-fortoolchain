/*
 * PHINE VU9P CoralNPU 最小上板串口测试启动文件。
 *
 * 这个文件只做裸机程序进入 main() 前必须完成的三件事：
 *   1. 设置栈指针 sp；
 *   2. 把 .data 段从 ROM 搬到 DTCM；
 *   3. 清零 .bss 段。
 *
 * 它不依赖仿真环境、不依赖操作系统，也不依赖标准 C 运行库。
 */

  .section .init, "ax", @progbits
  .global _start
  .type _start, @function

_start:
  /*
   * la 是 RISC-V 汇编伪指令，含义是 load address。
   * 链接脚本会定义 _stack_top 符号，这里把栈顶地址写入 sp。
   */
  la sp, _stack_top

  /*
   * .data 段的初值存放在 ROM 中，运行时地址在 DTCM 中。
   * _data_load 是 ROM 中的加载地址；
   * _data_start / _data_end 是 DTCM 中的运行地址范围。
   */
  la a0, _data_load
  la a1, _data_start
  la a2, _data_end
  bgeu a1, a2, .L_copy_data_done

.L_copy_data_loop:
  lw t0, 0(a0)
  sw t0, 0(a1)
  addi a0, a0, 4
  addi a1, a1, 4
  bltu a1, a2, .L_copy_data_loop

.L_copy_data_done:
  /*
   * .bss 段保存未显式初始化的全局变量。
   * C 语言要求这些变量启动后为 0，因此这里逐字清零。
   */
  la a0, _bss_start
  la a1, _bss_end
  bgeu a0, a1, .L_zero_bss_done

.L_zero_bss_loop:
  sw zero, 0(a0)
  addi a0, a0, 4
  bltu a0, a1, .L_zero_bss_loop

.L_zero_bss_done:
  /*
   * call main 会跳转到 C 程序入口，并把返回地址写入 ra。
   * 如果 main 意外返回，下面进入死循环，避免 CPU 继续执行未知 ROM 内容。
   */
  call main

.L_hang:
  nop
  j .L_hang

  .size _start, . - _start
