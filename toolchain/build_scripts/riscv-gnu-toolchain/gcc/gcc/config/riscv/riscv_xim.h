/* Public intrinsic aliases for the RISC-V XIM matrix extension.
   Copyright (C) 2026 Free Software Foundation, Inc.

   This file is part of GCC.

   GCC is free software; you can redistribute it and/or modify it under
   the terms of the GNU General Public License as published by the Free
   Software Foundation; either version 3, or (at your option) any later
   version.  */

#ifndef _GCC_RISCV_XIM_H
#define _GCC_RISCV_XIM_H

#ifndef __riscv_xim
#error "riscv_xim.h requires the XIM extension (-march=..._xim)"
#endif

/* All arguments are compile-time constant encoded field values.  Narrow Z
   group fields are raw instruction fields: for example, a 4-bit Z group
   field is 0..15 and hardware appends its alignment bit.  This interface
   intentionally performs no implicit divide-by-2/divide-by-4 mapping.  */
enum
{
  __RISCV_XIM_BIT_MAX = 1,
  __RISCV_XIM_2BIT_MAX = 3,
  __RISCV_XIM_3BIT_MAX = 7,
  __RISCV_XIM_4BIT_MAX = 15,
  __RISCV_XIM_5BIT_MAX = 31,
  __RISCV_XIM_IMM12_MAX = 4095
};

#define __riscv_xim_addha(za, pn, pm, zn) \
  __builtin_riscv_addha (za, pn, pm, zn)
#define __riscv_xim_addva(za, pn, pm, zn) \
  __builtin_riscv_addva (za, pn, pm, zn)
#define __riscv_xim_fmopah(za, pn, pm, zn, zm) \
  __builtin_riscv_fmopah (za, pn, pm, zn, zm)
#define __riscv_xim_fmopas(za, pn, pm, zn, zm) \
  __builtin_riscv_fmopas (za, pn, pm, zn, zm)
#define __riscv_xim_fmopsh(za, pn, pm, zn, zm) \
  __builtin_riscv_fmopsh (za, pn, pm, zn, zm)
#define __riscv_xim_fmopss(za, pn, pm, zn, zm) \
  __builtin_riscv_fmopss (za, pn, pm, zn, zm)
#define __riscv_xim_fmopa(za, pn, pm, zn, zm) \
  __builtin_riscv_fmopa (za, pn, pm, zn, zm)
#define __riscv_xim_fmops(za, pn, pm, zn, zm) \
  __builtin_riscv_fmops (za, pn, pm, zn, zm)
#define __riscv_xim_bfmopa(za, pn, pm, zn, zm) \
  __builtin_riscv_bfmopa (za, pn, pm, zn, zm)
#define __riscv_xim_bfmops(za, pn, pm, zn, zm) \
  __builtin_riscv_bfmops (za, pn, pm, zn, zm)
#define __riscv_xim_smopa(za, pn, pm, zn, zm) \
  __builtin_riscv_smopa (za, pn, pm, zn, zm)
#define __riscv_xim_smops(za, pn, pm, zn, zm) \
  __builtin_riscv_smops (za, pn, pm, zn, zm)
#define __riscv_xim_sumopa(za, pn, pm, zn, zm) \
  __builtin_riscv_sumopa (za, pn, pm, zn, zm)
#define __riscv_xim_sumops(za, pn, pm, zn, zm) \
  __builtin_riscv_sumops (za, pn, pm, zn, zm)
#define __riscv_xim_umopa(za, pn, pm, zn, zm) \
  __builtin_riscv_umopa (za, pn, pm, zn, zm)
#define __riscv_xim_umops(za, pn, pm, zn, zm) \
  __builtin_riscv_umops (za, pn, pm, zn, zm)
#define __riscv_xim_usmopa(za, pn, pm, zn, zm) \
  __builtin_riscv_usmopa (za, pn, pm, zn, zm)
#define __riscv_xim_usmops(za, pn, pm, zn, zm) \
  __builtin_riscv_usmops (za, pn, pm, zn, zm)
#define __riscv_xim_fdot_2(rv, off, zn_group, zm_group) \
  __builtin_riscv_fdot_2 (rv, off, zn_group, zm_group)
#define __riscv_xim_fdot_4(rv, off, zn_group, zm_group) \
  __builtin_riscv_fdot_4 (rv, off, zn_group, zm_group)
#define __riscv_xim_sdot_2(rv, off, zn_group, zm_group) \
  __builtin_riscv_sdot_2 (rv, off, zn_group, zm_group)
#define __riscv_xim_sdot_4(rv, off, zn_group, zm_group) \
  __builtin_riscv_sdot_4 (rv, off, zn_group, zm_group)
#define __riscv_xim_udot_2(rv, off, zn_group, zm_group) \
  __builtin_riscv_udot_2 (rv, off, zn_group, zm_group)
#define __riscv_xim_udot_4(rv, off, zn_group, zm_group) \
  __builtin_riscv_udot_4 (rv, off, zn_group, zm_group)
#define __riscv_xim_smlal_2(rv, off, zn_group, zm_group) \
  __builtin_riscv_smlal_2 (rv, off, zn_group, zm_group)
#define __riscv_xim_smlal_4(rv, off, zn_group, zm_group) \
  __builtin_riscv_smlal_4 (rv, off, zn_group, zm_group)
#define __riscv_xim_umlal_2(rv, off, zn_group, zm_group) \
  __builtin_riscv_umlal_2 (rv, off, zn_group, zm_group)
#define __riscv_xim_umlal_4(rv, off, zn_group, zm_group) \
  __builtin_riscv_umlal_4 (rv, off, zn_group, zm_group)
#define __riscv_xim_fmla_2s(rv, off, sz, zn_group, zm_group) \
  __builtin_riscv_fmla_2s (rv, off, sz, zn_group, zm_group)
#define __riscv_xim_fmla_2sh(rv, off, sz, zn_group, zm_group) \
  __builtin_riscv_fmla_2sh (rv, off, sz, zn_group, zm_group)
#define __riscv_xim_fmla_4s(rv, off, sz, zn_group, zm_group) \
  __builtin_riscv_fmla_4s (rv, off, sz, zn_group, zm_group)
#define __riscv_xim_fmla_4sh(rv, off, sz, zn_group, zm_group) \
  __builtin_riscv_fmla_4sh (rv, off, sz, zn_group, zm_group)
#define __riscv_xim_fmlal_2d(rv, off, sz, zn_group, zm_group) \
  __builtin_riscv_fmlal_2d (rv, off, sz, zn_group, zm_group)
#define __riscv_xim_fmlal_4d(rv, off, sz, zn_group, zm_group) \
  __builtin_riscv_fmlal_4d (rv, off, sz, zn_group, zm_group)
#define __riscv_xim_smlall_2(rv, sz, off, zn_group, zm_group) \
  __builtin_riscv_smlall_2 (rv, sz, off, zn_group, zm_group)
#define __riscv_xim_smlall_4(rv, sz, off, zn_group, zm_group) \
  __builtin_riscv_smlall_4 (rv, sz, off, zn_group, zm_group)
#define __riscv_xim_umlall_2(rv, sz, off, zn_group, zm_group) \
  __builtin_riscv_umlall_2 (rv, sz, off, zn_group, zm_group)
#define __riscv_xim_umlall_4(rv, sz, off, zn_group, zm_group) \
  __builtin_riscv_umlall_4 (rv, sz, off, zn_group, zm_group)
#define __riscv_xim_mova_tvs8(zd, pg, rs, off, v) \
  __builtin_riscv_mova_tvs8 (zd, pg, rs, off, v)
#define __riscv_xim_mova_tvs16(zat, zd, pg, rs, off, v) \
  __builtin_riscv_mova_tvs16 (zat, zd, pg, rs, off, v)
#define __riscv_xim_mova_tvs32(zat, zd, pg, rs, off, v) \
  __builtin_riscv_mova_tvs32 (zat, zd, pg, rs, off, v)
#define __riscv_xim_mova_tvs64(zat, zd, pg, rs, off, v) \
  __builtin_riscv_mova_tvs64 (zat, zd, pg, rs, off, v)
#define __riscv_xim_mova_tvs128(zat, zd, pg, rs, v) \
  __builtin_riscv_mova_tvs128 (zat, zd, pg, rs, v)
#define __riscv_xim_mova_vts8(zn, pg, rs, off, v) \
  __builtin_riscv_mova_vts8 (zn, pg, rs, off, v)
#define __riscv_xim_mova_vts16(zat, zn, pg, rs, off, v) \
  __builtin_riscv_mova_vts16 (zat, zn, pg, rs, off, v)
#define __riscv_xim_mova_vts32(zat, zn, pg, rs, off, v) \
  __builtin_riscv_mova_vts32 (zat, zn, pg, rs, off, v)
#define __riscv_xim_mova_vts64(zat, zn, pg, rs, off, v) \
  __builtin_riscv_mova_vts64 (zat, zn, pg, rs, off, v)
#define __riscv_xim_mova_vts128(zat, zn, pg, rs, v) \
  __builtin_riscv_mova_vts128 (zat, zn, pg, rs, v)
#define __riscv_xim_mova_tvr8(zd_group, rs, off, v) \
  __builtin_riscv_mova_tvr8 (zd_group, rs, off, v)
#define __riscv_xim_mova_tvr16(zd_group, rs, off, zat, v) \
  __builtin_riscv_mova_tvr16 (zd_group, rs, off, zat, v)
#define __riscv_xim_mova_tvr32(zd_group, rs, zat, v) \
  __builtin_riscv_mova_tvr32 (zd_group, rs, zat, v)
#define __riscv_xim_mova_tvr64(zd_group, rs, zat, v) \
  __builtin_riscv_mova_tvr64 (zd_group, rs, zat, v)
#define __riscv_xim_mova_vtr8(zn_group, rs, off, v) \
  __builtin_riscv_mova_vtr8 (zn_group, rs, off, v)
#define __riscv_xim_mova_vtr16(zn_group, rs, off, zat, v) \
  __builtin_riscv_mova_vtr16 (zn_group, rs, off, zat, v)
#define __riscv_xim_mova_vtr32(zn_group, rs, zat, v) \
  __builtin_riscv_mova_vtr32 (zn_group, rs, zat, v)
/* MOVA.VTR64's ZAt selector is the full 3-bit instruction field [9:7].  */
#define __riscv_xim_mova_vtr64(zn_group, rs, zat, v) \
  __builtin_riscv_mova_vtr64 (zn_group, rs, zat, v)
#define __riscv_xim_mova_av(zd_group, rv, off) \
  __builtin_riscv_mova_av (zd_group, rv, off)
#define __riscv_xim_mova_va(zn_group, rv, off) \
  __builtin_riscv_mova_va (zn_group, rv, off)
#define __riscv_xim_ldr(rn, rm, slice, rs) \
  __builtin_riscv_ldr (rn, rm, slice, rs)
#define __riscv_xim_str(rn, rm, slice, rs) \
  __builtin_riscv_str (rn, rm, slice, rs)
#define __riscv_xim_ld1b(rn, rm, off, pg, rs, vl) \
  __builtin_riscv_ld1b (rn, rm, off, pg, rs, vl)
#define __riscv_xim_st1b(rn, rm, off, pg, rs, vl) \
  __builtin_riscv_st1b (rn, rm, off, pg, rs, vl)
#define __riscv_xim_ld1q(zat, rn, rm, pg, rs, vl) \
  __builtin_riscv_ld1q (zat, rn, rm, pg, rs, vl)
#define __riscv_xim_st1q(zat, rn, rm, pg, rs, vl) \
  __builtin_riscv_st1q (zat, rn, rm, pg, rs, vl)
#define __riscv_xim_ld1d(zat, rn, rm, off, pg, rs, vl) \
  __builtin_riscv_ld1d (zat, rn, rm, off, pg, rs, vl)
#define __riscv_xim_st1d(zat, rn, rm, off, pg, rs, vl) \
  __builtin_riscv_st1d (zat, rn, rm, off, pg, rs, vl)
#define __riscv_xim_ld1h(zat, rn, rm, off, pg, rs, vl) \
  __builtin_riscv_ld1h (zat, rn, rm, off, pg, rs, vl)
#define __riscv_xim_st1h(zat, rn, rm, off, pg, rs, vl) \
  __builtin_riscv_st1h (zat, rn, rm, off, pg, rs, vl)
#define __riscv_xim_ld1w(zat, rn, rm, off, pg, rs, vl) \
  __builtin_riscv_ld1w (zat, rn, rm, off, pg, rs, vl)
#define __riscv_xim_st1w(zat, rn, rm, off, pg, rs, vl) \
  __builtin_riscv_st1w (zat, rn, rm, off, pg, rs, vl)
#define __riscv_xim_lim(rd, imm12, hi) \
  __builtin_riscv_lim (rd, imm12, hi)
#define __riscv_xim_zero() \
  __builtin_riscv_zero ()
#define __riscv_xim_zld1b(rn, rm, zn, ps) \
  __builtin_riscv_zld1b (rn, rm, zn, ps)
#define __riscv_xim_zld1h(rn, rm, zn, ps) \
  __builtin_riscv_zld1h (rn, rm, zn, ps)
#define __riscv_xim_zld1w(rn, rm, zn, ps) \
  __builtin_riscv_zld1w (rn, rm, zn, ps)
#define __riscv_xim_zld1d(rn, rm, zn, ps) \
  __builtin_riscv_zld1d (rn, rm, zn, ps)
#define __riscv_xim_zldr(rn, imm9, zt) \
  __builtin_riscv_zldr (rn, imm9, zt)
#define __riscv_xim_pldr(rn, imm9, pt) \
  __builtin_riscv_pldr (rn, imm9, pt)
#define __riscv_xim_zst1b(rn, rm, zn, ps) \
  __builtin_riscv_zst1b (rn, rm, zn, ps)
#define __riscv_xim_zst1h(rn, rm, zn, ps) \
  __builtin_riscv_zst1h (rn, rm, zn, ps)
#define __riscv_xim_zst1w(rn, rm, zn, ps) \
  __builtin_riscv_zst1w (rn, rm, zn, ps)
#define __riscv_xim_zst1d(rn, rm, zn, ps) \
  __builtin_riscv_zst1d (rn, rm, zn, ps)
#define __riscv_xim_zstr(rn, imm9, zt) \
  __builtin_riscv_zstr (rn, imm9, zt)
#define __riscv_xim_pstr(rn, imm9, pt) \
  __builtin_riscv_pstr (rn, imm9, pt)

#endif /* _GCC_RISCV_XIM_H */
