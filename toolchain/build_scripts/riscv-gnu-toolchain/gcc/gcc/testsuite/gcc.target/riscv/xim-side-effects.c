/* { dg-do compile } */
/* { dg-options "-O3 -march=rv32imf_zve32f_zicsr_zifencei_zbb_xim -mabi=ilp32" } */

#include <riscv_xim.h>

void
xim_state_side_effects (void)
{
  __riscv_xim_lim (1, 0x15, 0);
  __riscv_xim_smopa (0, 1, 2, 3, 4);
  __riscv_xim_smopa (0, 1, 2, 3, 4);
  __riscv_xim_zero ();
}

/* { dg-final { scan-assembler-times "\\tlim\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsmopa\\t" 2 } } */
/* { dg-final { scan-assembler-times "\\tzero" 1 } } */
