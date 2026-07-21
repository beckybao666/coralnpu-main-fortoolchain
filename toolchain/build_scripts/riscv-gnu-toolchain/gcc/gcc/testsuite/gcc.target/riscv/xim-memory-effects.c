/* { dg-do compile } */
/* { dg-options "-O2 -fdump-rtl-expand -march=rv32imf_zve32f_zicsr_zifencei_zbb_xim -mabi=ilp32" } */

#include <riscv_xim.h>

void
xim_unknown_memory_effect (void)
{
  __riscv_xim_zld1b (1, 2, 3, 4);
  __riscv_xim_zld1h (1, 2, 3, 4);
  __riscv_xim_zld1w (1, 2, 3, 4);
  __riscv_xim_zld1d (1, 2, 3, 4);
  __riscv_xim_zldr (1, 2, 3);
  __riscv_xim_pldr (1, 2, 3);
  __riscv_xim_zst1b (1, 2, 3, 4);
  __riscv_xim_zst1h (1, 2, 3, 4);
  __riscv_xim_zst1w (1, 2, 3, 4);
  __riscv_xim_zst1d (1, 2, 3, 4);
  __riscv_xim_zstr (1, 2, 3);
  __riscv_xim_pstr (1, 2, 3);
}

/* The matrix address is held in MSRF, so GCC cannot derive a C address.
   The first implementation therefore clobbers unknown memory.  */
/* { dg-final { scan-rtl-dump-times "(?n)clobber.*mem:BLK.*scratch" 12 "expand" } } */
/* { dg-final { scan-assembler-times "\\tzld1b\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzld1h\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzld1w\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzld1d\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzldr\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tpldr\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzst1b\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzst1h\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzst1w\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzst1d\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzstr\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tpstr\\t" 1 } } */
