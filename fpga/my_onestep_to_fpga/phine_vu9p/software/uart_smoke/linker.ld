/*
 * PHINE VU9P CoralNPU 最小串口测试链接脚本。
 *
 * 链接脚本的职责是告诉链接器：
 *   - 程序从哪个地址开始执行；
 *   - 代码、只读数据、可写数据、BSS、栈分别放到哪里；
 *   - ROM 镜像不能超过硬件中 prim_rom_adv 实例化的 32 KiB。
 */

OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
  /*
   * coralnpu_soc.sv 中 prim_rom_adv 的 Width=32、Depth=8192，
   * 总容量为 8192 * 4 = 32768 字节，即 32 KiB。
   * chip_phine_vu9p.sv 默认 BootAddr 也固定为 0x10000000。
   */
  ROM  (rx)  : ORIGIN = 0x10000000, LENGTH = 32K

  /*
   * DTCM 起始地址沿用原工程 rom_boot/rom.ld 的默认配置。
   * 当前最小测试只用少量 BSS 和栈，不依赖外部 DDR。
   */
  DTCM (rw)  : ORIGIN = 0x00010000, LENGTH = 32K
}

_stack_size = 1024;

SECTIONS
{
  . = ORIGIN(ROM);

  /*
   * KEEP 表示即使链接器开启 --gc-sections，也不能丢弃启动入口。
   */
  .init : ALIGN(4)
  {
    KEEP(*(.init))
    KEEP(*(._init))
  } > ROM

  .text : ALIGN(4)
  {
    *(.text)
    *(.text.*)
  } > ROM

  .rodata : ALIGN(4)
  {
    *(.srodata)
    *(.srodata.*)
    *(.rodata)
    *(.rodata.*)
  } > ROM

  /*
   * .data 的运行地址在 DTCM，但是初值要跟随 ROM 镜像保存。
   * AT > ROM 表示加载地址在 ROM，> DTCM 表示运行地址在 DTCM。
   */
  .data : ALIGN(4)
  {
    _data_start = .;
    *(.sdata)
    *(.sdata.*)
    *(.data)
    *(.data.*)
    . = ALIGN(4);
    _data_end = .;
  } > DTCM AT > ROM

  _data_load = LOADADDR(.data);

  .bss (NOLOAD) : ALIGN(4)
  {
    _bss_start = .;
    *(.sbss)
    *(.sbss.*)
    *(.bss)
    *(.bss.*)
    *(COMMON)
    . = ALIGN(4);
    _bss_end = .;
  } > DTCM

  .stack (NOLOAD) : ALIGN(16)
  {
    _stack_bottom = .;
    . = . + _stack_size;
    . = ALIGN(16);
    _stack_top = .;
  } > DTCM

  _heap_start = .;
  _heap_end = ORIGIN(DTCM) + LENGTH(DTCM);

  /DISCARD/ :
  {
    *(.comment)
    *(.eh_frame)
    *(.riscv.attributes)
  }
}

ASSERT(LOADADDR(.data) + SIZEOF(.data) <= ORIGIN(ROM) + LENGTH(ROM), "ROM image overflow")
ASSERT(_stack_top <= ORIGIN(DTCM) + LENGTH(DTCM), "DTCM overflow")
