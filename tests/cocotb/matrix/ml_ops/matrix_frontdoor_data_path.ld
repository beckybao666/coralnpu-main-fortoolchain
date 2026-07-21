/* Fixed-DTCM linker script for matrix frontdoor data-path tests. */

MEMORY {
    ITCM(rx): ORIGIN = 0x00000000, LENGTH = 8K
    DTCM(rw): ORIGIN = 0x00010000, LENGTH = 32K
    EXTMEM(rw): ORIGIN = 0x20000000, LENGTH = 4096K
    DDR(rw): ORIGIN = 0x80000000, LENGTH = 2048M
}

STACK_SIZE = DEFINED(__stack_size__) ? __stack_size__ : 128;
__stack_size = STACK_SIZE;
__stack_shift = 7;
__boot_hart = 0;

ENTRY(_start)

SECTIONS {
    . = ORIGIN(ITCM);
    .text : ALIGN(16) {
        *(._init)
        *(.text)
        *(.text.*)
        . = ALIGN(16);
    } > ITCM

    .init.array : ALIGN(16) {
      __init_array_start = .;
      __init_array_start__ = .;
      *(.init_array)
      *(.init_array.*)
      . = ALIGN(16);
      __init_array_end = .;
      __init_array_end__ = .;
    } > ITCM

    .fini.array : {
      __fini_array_start = .;
      __fini_array_start__ = .;
      KEEP(*(.fini_array))
      KEEP(*(.fini_array.*))
      __fini_array_end = .;
      __fini_array_end__ = .;
    } > ITCM

    .rodata : ALIGN(16) {
      *(.srodata)
      *(.srodata.*)
      *(.rodata)
      *(.rodata.*)
      *(.data.rel.ro)
      *(.data.rel.ro.*)
      . = ALIGN(16);
    } > ITCM

    .tdata : {
        PROVIDE_HIDDEN (__tdata_start = .);
        *(.tdata .tdata.*)
        *(.gnu.linkonce.td.*)
        PROVIDE_HIDDEN (__tdata_end = .);
    } > DTCM
    PROVIDE (__tdata_size = SIZEOF (.tdata));

    .tbss (NOLOAD) : {
        PROVIDE_HIDDEN (__tbss_start = .);
        PROVIDE_HIDDEN (__tbss_offset = ABSOLUTE (__tbss_start - __tdata_start));
        *(.tbss .tbss.*)
        *(.gnu.linkonce.tb.*)
        *(.tcommon)
        PROVIDE_HIDDEN (__tbss_end = .);
    } > DTCM
    PROVIDE (__tbss_size = SIZEOF (.tbss));

    .htif : ALIGN(16) {
      KEEP(*(.htif))
    } > DTCM

    .data : ALIGN(16) {
      __data_start__ = .;
      __data_start = .;
      _global_pointer = . + 0x800;
      __global_pointer$ = . + 0x800;
      *(.sdata)
      *(.sdata.*)
      *(.data)
      *(.data.*)
      . = ALIGN(4);
      _ret = .;
      . += 4;
      . = ALIGN(16);
      __data_end__ = .;
      _edata = .;
    } > DTCM

    .bss : ALIGN(16) {
      __bss_start__ = .;
      __bss_start = .;
      *(.sbss)
      *(.sbss.*)
      *(.bss)
      *(.bss.*)
      __bss_end__ = .;
      __bss_end = .;
    } > DTCM

    .noinit (NOLOAD) : ALIGN(16) {
      KEEP(*(.noinit))
      KEEP(*(.noinit.*))
    } > DTCM

    .matrix_frontdoor_data 0x00015000 : ALIGN(32) {
      __matrix_frontdoor_data_start = .;
      . = 0x00015000; KEEP(*(.matrix_frontdoor_data.transport_input))
      . = 0x00015100; KEEP(*(.matrix_frontdoor_data.transport_output))
      . = 0x00015200; KEEP(*(.matrix_frontdoor_data.lhs))
      . = 0x00015400; KEEP(*(.matrix_frontdoor_data.rhs))
      . = 0x00015600; KEEP(*(.matrix_frontdoor_data.compute_output))
      . = 0x00015700; KEEP(*(.matrix_frontdoor_data.status))
      . = 0x00015720; KEEP(*(.matrix_frontdoor_data.checksum))
      . = ALIGN(32);
      __matrix_frontdoor_data_end = .;
    } > DTCM

    . = ORIGIN(EXTMEM);
    .extdata : ALIGN(16) {
      __extdata_start__ = .;
      *(.extdata)
      *(.extdata.*)
      __extdata_end__ = .;
    } > EXTMEM

    .extbss (NOLOAD) : ALIGN(16) {
      __extbss_start__ = .;
      *(.extbss)
      *(.extbss.*)
      __extbss_end__ = .;
    } > EXTMEM

    .ddr_data : ALIGN(16) {
      __ddr_data_start__ = .;
      *(.ddr_data)
      *(.ddr_data.*)
      *(.cnidoom.wad)
      *(.cnidoom.weights)
      __ddr_data_end__ = .;
    } > DDR

    .ddr_bss (NOLOAD) : ALIGN(16) {
      __ddr_bss_start__ = .;
      *(.ddr_bss)
      *(.ddr_bss.*)
      __ddr_bss_end__ = .;
    } > DDR

    .heap : ALIGN(16) {
      __heap_start__ = .;
      __heap_start = .;
      . = ORIGIN(DTCM) + LENGTH(DTCM) - STACK_SIZE;
      __heap_end__ = .;
      __heap_end = .;
    } > DTCM

    .stack : ALIGN(16) {
      __stack_start__ = .;
      __stack_start = .;
      . += STACK_SIZE;
      __stack_end__ = .;
    } > DTCM

    _end = .;
}
