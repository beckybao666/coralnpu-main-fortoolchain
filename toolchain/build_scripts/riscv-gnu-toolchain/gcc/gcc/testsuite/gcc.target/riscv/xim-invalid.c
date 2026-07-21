/* { dg-do compile } */
/* { dg-options "-O2 -march=rv32imf_zve32f_zicsr_zifencei_zbb_xim -mabi=ilp32" } */

void
xim_nonconstant (int z)
{
  __builtin_riscv_smopa (0, 1, 2, 3, z); /* { dg-error "invalid argument to built-in function" } */
}

void
xim_out_of_range (void)
{
  __builtin_riscv_smopa (4, 1, 2, 3, 4); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_fmlal_4d (0, 0, 0, 8, 0); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_mova_vtr64 (0, 0, 8, 0); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_mova_tvs128 (16, 31, 7, 3, 1); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_mova_vts128 (16, 31, 7, 3, 1); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_ldr (0, 32, 0, 0);     /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_str (0, 0, 16, 0);     /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_ld1q (16, 31, 31, 7, 3, 1); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_st1q (16, 31, 31, 7, 3, 1); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_lim (1, 4096, 0);       /* { dg-error "invalid argument to built-in function" } */
}

void
xim_new_memory_nonconstant (int value)
{
  __builtin_riscv_zldr (0, value, 0); /* { dg-error "invalid argument to built-in function" } */
}

void
xim_new_memory_out_of_range (void)
{
  __builtin_riscv_zld1b (32, 0, 0, 0); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_zld1b (0, 32, 0, 0); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_zld1b (0, 0, 32, 0); /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_zld1b (0, 0, 0, 8);  /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_zldr (0, 512, 0);     /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_zldr (0, 0, 32);      /* { dg-error "invalid argument to built-in function" } */
  __builtin_riscv_pldr (0, 0, 8);       /* { dg-error "invalid argument to built-in function" } */
}
