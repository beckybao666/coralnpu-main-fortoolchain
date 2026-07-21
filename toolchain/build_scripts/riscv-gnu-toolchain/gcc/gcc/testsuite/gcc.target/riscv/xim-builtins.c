/* { dg-do compile } */
/* { dg-options "-O2 -march=rv32imf_zve32f_zicsr_zifencei_zbb_xim -mabi=ilp32" } */

#include <riscv_xim.h>

#ifndef __riscv_xim
#error "__riscv_xim must be defined when XIM is enabled"
#endif

void
xim_all_builtins (void)
{
  __riscv_xim_addha(3, 7, 7, 31);
  __riscv_xim_addva(3, 7, 7, 31);
  __riscv_xim_fmopah(3, 7, 7, 31, 31);
  __riscv_xim_fmopas(3, 7, 7, 31, 31);
  __riscv_xim_fmopsh(3, 7, 7, 31, 31);
  __riscv_xim_fmopss(3, 7, 7, 31, 31);
  __riscv_xim_fmopa(3, 7, 7, 31, 31);
  __riscv_xim_fmops(3, 7, 7, 31, 31);
  __riscv_xim_bfmopa(3, 7, 7, 31, 31);
  __riscv_xim_bfmops(3, 7, 7, 31, 31);
  __riscv_xim_smopa(3, 7, 7, 31, 31);
  __riscv_xim_smops(3, 7, 7, 31, 31);
  __riscv_xim_sumopa(3, 7, 7, 31, 31);
  __riscv_xim_sumops(3, 7, 7, 31, 31);
  __riscv_xim_umopa(3, 7, 7, 31, 31);
  __riscv_xim_umops(3, 7, 7, 31, 31);
  __riscv_xim_usmopa(3, 7, 7, 31, 31);
  __riscv_xim_usmops(3, 7, 7, 31, 31);
  __riscv_xim_fdot_2(3, 7, 15, 15);
  __riscv_xim_fdot_4(3, 7, 7, 7);
  __riscv_xim_sdot_2(3, 7, 15, 15);
  __riscv_xim_sdot_4(3, 7, 7, 7);
  __riscv_xim_udot_2(3, 7, 15, 15);
  __riscv_xim_udot_4(3, 7, 7, 7);
  __riscv_xim_smlal_2(3, 3, 15, 15);
  __riscv_xim_smlal_4(3, 3, 7, 7);
  __riscv_xim_umlal_2(3, 3, 15, 15);
  __riscv_xim_umlal_4(3, 3, 7, 7);
  __riscv_xim_fmla_2s(3, 7, 1, 15, 15);
  __riscv_xim_fmla_2sh(3, 7, 1, 15, 15);
  __riscv_xim_fmla_4s(3, 7, 1, 7, 7);
  __riscv_xim_fmla_4sh(3, 7, 1, 7, 7);
  __riscv_xim_fmlal_2d(3, 3, 1, 15, 15);
  __riscv_xim_fmlal_4d(3, 2, 0, 0, 4);
  __riscv_xim_smlall_2(3, 1, 1, 15, 15);
  __riscv_xim_smlall_4(3, 1, 1, 7, 7);
  __riscv_xim_umlall_2(3, 1, 1, 15, 15);
  __riscv_xim_umlall_4(3, 1, 1, 7, 7);
  __riscv_xim_mova_tvs8(31, 7, 3, 15, 1);
  __riscv_xim_mova_tvs16(1, 31, 7, 3, 7, 1);
  __riscv_xim_mova_tvs32(3, 31, 7, 3, 3, 1);
  __riscv_xim_mova_tvs64(7, 31, 7, 3, 1, 1);
  __riscv_xim_mova_tvs128(15, 31, 7, 3, 1);
  __riscv_xim_mova_vts8(31, 7, 3, 15, 1);
  __riscv_xim_mova_vts16(1, 31, 7, 3, 7, 1);
  __riscv_xim_mova_vts32(3, 31, 7, 3, 3, 1);
  __riscv_xim_mova_vts64(7, 31, 7, 3, 1, 1);
  __riscv_xim_mova_vts128(15, 31, 7, 3, 1);
  __riscv_xim_mova_tvr8(7, 3, 3, 1);
  __riscv_xim_mova_tvr16(7, 3, 1, 1, 1);
  __riscv_xim_mova_tvr32(7, 3, 3, 1);
  __riscv_xim_mova_tvr64(7, 3, 7, 1);
  __riscv_xim_mova_vtr8(7, 3, 3, 1);
  __riscv_xim_mova_vtr16(7, 3, 1, 1, 1);
  __riscv_xim_mova_vtr32(7, 3, 3, 1);
  __riscv_xim_mova_vtr64(7, 3, 7, 1);
  __riscv_xim_mova_av(7, 3, 7);
  __riscv_xim_mova_va(7, 3, 7);
  __riscv_xim_ldr(31, 31, 15, 3);
  __riscv_xim_str(31, 31, 15, 3);
  __riscv_xim_ld1b(31, 31, 15, 7, 3, 1);
  __riscv_xim_st1b(31, 31, 15, 7, 3, 1);
  __riscv_xim_ld1q(15, 31, 31, 7, 3, 1);
  __riscv_xim_st1q(15, 31, 31, 7, 3, 1);
  __riscv_xim_ld1d(7, 31, 31, 1, 7, 3, 1);
  __riscv_xim_st1d(7, 31, 31, 1, 7, 3, 1);
  __riscv_xim_ld1h(1, 31, 31, 7, 7, 3, 1);
  __riscv_xim_st1h(1, 31, 31, 7, 7, 3, 1);
  __riscv_xim_ld1w(3, 31, 31, 3, 7, 3, 1);
  __riscv_xim_st1w(3, 31, 31, 3, 7, 3, 1);
  __riscv_xim_lim(31, 4095, 1);
  __riscv_xim_zero();
  __riscv_xim_zld1b (31, 31, 31, 7);
  __riscv_xim_zld1h (31, 31, 31, 7);
  __riscv_xim_zld1w (31, 31, 31, 7);
  __riscv_xim_zld1d (31, 31, 31, 7);
  __riscv_xim_zldr (31, 511, 31);
  __riscv_xim_pldr (31, 511, 7);
  __riscv_xim_zst1b (31, 31, 31, 7);
  __riscv_xim_zst1h (31, 31, 31, 7);
  __riscv_xim_zst1w (31, 31, 31, 7);
  __riscv_xim_zst1d (31, 31, 31, 7);
  __riscv_xim_zstr (31, 511, 31);
  __riscv_xim_pstr (31, 511, 7);
}

/* { dg-final { scan-assembler-times "\\taddha\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\taddva\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmopah\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmopas\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmopsh\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmopss\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmopa\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmops\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tbfmopa\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tbfmops\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsmopa\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsmops\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsumopa\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsumops\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tumopa\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tumops\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tusmopa\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tusmops\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfdot\\.2\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfdot\\.4\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsdot\\.2\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsdot\\.4\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tudot\\.2\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tudot\\.4\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsmlal\\.2\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsmlal\\.4\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tumlal\\.2\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tumlal\\.4\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmla\\.2s\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmla\\.2sh\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmla\\.4s\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmla\\.4sh\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmlal\\.2d\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tfmlal\\.4d\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsmlall\\.2\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tsmlall\\.4\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tumlall\\.2\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tumlall\\.4\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.tvs8\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.tvs16\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.tvs32\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.tvs64\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.tvs128\\t" 1 } } */
/* { dg-final { scan-assembler "\\tmova\\.tvs128\\t15, 31, 7, 3, 1" } } */
/* { dg-final { scan-assembler-times "\\tmova\\.vts8\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.vts16\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.vts32\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.vts64\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.vts128\\t" 1 } } */
/* { dg-final { scan-assembler "\\tmova\\.vts128\\t15, 31, 7, 3, 1" } } */
/* { dg-final { scan-assembler-times "\\tmova\\.tvr8\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.tvr16\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.tvr32\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.tvr64\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.vtr8\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.vtr16\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.vtr32\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.vtr64\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.av\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tmova\\.va\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tldr\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tstr\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tld1b\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tst1b\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tld1q\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tst1q\\t" 1 } } */
/* { dg-final { scan-assembler "\\tld1q\\t15, 31, 31, 7, 3, 1" } } */
/* { dg-final { scan-assembler "\\tst1q\\t15, 31, 31, 7, 3, 1" } } */
/* { dg-final { scan-assembler-times "\\tld1d\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tst1d\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tld1h\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tst1h\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tld1w\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tst1w\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tlim\\t" 1 } } */
/* { dg-final { scan-assembler-times "\\tzero" 1 } } */
/* { dg-final { scan-assembler "\\tzld1b\\t31, 31, 31, 7" } } */
/* { dg-final { scan-assembler "\\tzld1h\\t31, 31, 31, 7" } } */
/* { dg-final { scan-assembler "\\tzld1w\\t31, 31, 31, 7" } } */
/* { dg-final { scan-assembler "\\tzld1d\\t31, 31, 31, 7" } } */
/* { dg-final { scan-assembler "\\tzldr\\t31, 511, 31" } } */
/* { dg-final { scan-assembler "\\tpldr\\t31, 511, 7" } } */
/* { dg-final { scan-assembler "\\tzst1b\\t31, 31, 31, 7" } } */
/* { dg-final { scan-assembler "\\tzst1h\\t31, 31, 31, 7" } } */
/* { dg-final { scan-assembler "\\tzst1w\\t31, 31, 31, 7" } } */
/* { dg-final { scan-assembler "\\tzst1d\\t31, 31, 31, 7" } } */
/* { dg-final { scan-assembler "\\tzstr\\t31, 511, 31" } } */
/* { dg-final { scan-assembler "\\tpstr\\t31, 511, 7" } } */
/* { dg-final { scan-assembler-not "\\tpset\\t" } } */
/* Representative checks prove that C values, rather than allocated GPR/FPR
   numbers, are printed as the encoded fields.  */
/* { dg-final { scan-assembler "\\tsmopa\\t3, 7, 7, 31, 31" } } */
/* { dg-final { scan-assembler "\\tfdot\\.2\\t3, 7, 15, 15" } } */
/* { dg-final { scan-assembler "\\tfmlal\\.4d\\t3, 2, 0, 0, 4" } } */
/* { dg-final { scan-assembler "\\tmova\\.vtr64\\t7, 3, 7, 1" } } */
/* { dg-final { scan-assembler "\\tldr\\t31, 31, 15, 3" } } */
/* { dg-final { scan-assembler "\\tstr\\t31, 31, 15, 3" } } */
/* { dg-final { scan-assembler "\\tlim\\t31, 4095, 1" } } */
/* { dg-final { scan-assembler-not "\\.word" } } */
