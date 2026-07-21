;; RISC-V XIM matrix extension.
;;
;; Every operand below is an explicit encoded field value.  Matrix-local
;; ZA, PRF, ZRF and MSRF state is deliberately not modeled as a GPR/FPR
;; value.  The first implementation is conservative: all XIM operations are
;; volatile, and matrix memory operations clobber unknown memory.

;; XIM instructions use matrix-local state that is deliberately outside GCC's
;; scalar and vector register models.  Give every XIM instruction a dedicated
;; DFA issue resource so that the scheduler has a valid reservation for every
;; -mtune pipeline.  Without this reservation, -O2 compilation reaches
;; riscv_sched_variable_issue and fails its insn_has_dfa_reservation_p assert.
(define_automaton "xim_automaton")
(define_cpu_unit "xim_unit" "xim_automaton")

(define_insn_reservation "xim_reservation" 1
  (eq_attr "type" "xim")
  "xim_unit")

(define_c_enum "unspec" [
  UNSPEC_XIM_ADDHA
  UNSPEC_XIM_ADDVA
  UNSPEC_XIM_FMOPAH
  UNSPEC_XIM_FMOPAS
  UNSPEC_XIM_FMOPSH
  UNSPEC_XIM_FMOPSS
  UNSPEC_XIM_FMOPA
  UNSPEC_XIM_FMOPS
  UNSPEC_XIM_BFMOPA
  UNSPEC_XIM_BFMOPS
  UNSPEC_XIM_SMOPA
  UNSPEC_XIM_SMOPS
  UNSPEC_XIM_SUMOPA
  UNSPEC_XIM_SUMOPS
  UNSPEC_XIM_UMOPA
  UNSPEC_XIM_UMOPS
  UNSPEC_XIM_USMOPA
  UNSPEC_XIM_USMOPS
  UNSPEC_XIM_FDOT_2
  UNSPEC_XIM_FDOT_4
  UNSPEC_XIM_SDOT_2
  UNSPEC_XIM_SDOT_4
  UNSPEC_XIM_UDOT_2
  UNSPEC_XIM_UDOT_4
  UNSPEC_XIM_SMLAL_2
  UNSPEC_XIM_SMLAL_4
  UNSPEC_XIM_UMLAL_2
  UNSPEC_XIM_UMLAL_4
  UNSPEC_XIM_FMLA_2S
  UNSPEC_XIM_FMLA_2SH
  UNSPEC_XIM_FMLA_4S
  UNSPEC_XIM_FMLA_4SH
  UNSPEC_XIM_FMLAL_2D
  UNSPEC_XIM_FMLAL_4D
  UNSPEC_XIM_SMLALL_2
  UNSPEC_XIM_SMLALL_4
  UNSPEC_XIM_UMLALL_2
  UNSPEC_XIM_UMLALL_4
  UNSPEC_XIM_MOVA_TVS8
  UNSPEC_XIM_MOVA_TVS16
  UNSPEC_XIM_MOVA_TVS32
  UNSPEC_XIM_MOVA_TVS64
  UNSPEC_XIM_MOVA_TVS128
  UNSPEC_XIM_MOVA_VTS8
  UNSPEC_XIM_MOVA_VTS16
  UNSPEC_XIM_MOVA_VTS32
  UNSPEC_XIM_MOVA_VTS64
  UNSPEC_XIM_MOVA_VTS128
  UNSPEC_XIM_MOVA_TVR8
  UNSPEC_XIM_MOVA_TVR16
  UNSPEC_XIM_MOVA_TVR32
  UNSPEC_XIM_MOVA_TVR64
  UNSPEC_XIM_MOVA_VTR8
  UNSPEC_XIM_MOVA_VTR16
  UNSPEC_XIM_MOVA_VTR32
  UNSPEC_XIM_MOVA_VTR64
  UNSPEC_XIM_MOVA_AV
  UNSPEC_XIM_MOVA_VA
  UNSPEC_XIM_LDR
  UNSPEC_XIM_STR
  UNSPEC_XIM_LD1B
  UNSPEC_XIM_ST1B
  UNSPEC_XIM_LD1Q
  UNSPEC_XIM_ST1Q
  UNSPEC_XIM_LD1D
  UNSPEC_XIM_ST1D
  UNSPEC_XIM_LD1H
  UNSPEC_XIM_ST1H
  UNSPEC_XIM_LD1W
  UNSPEC_XIM_ST1W
  UNSPEC_XIM_LIM
  UNSPEC_XIM_ZERO
  UNSPEC_XIM_ZLD1B
  UNSPEC_XIM_ZLD1H
  UNSPEC_XIM_ZLD1W
  UNSPEC_XIM_ZLD1D
  UNSPEC_XIM_ZLDR
  UNSPEC_XIM_PLDR
  UNSPEC_XIM_ZST1B
  UNSPEC_XIM_ZST1H
  UNSPEC_XIM_ZST1W
  UNSPEC_XIM_ZST1D
  UNSPEC_XIM_ZSTR
  UNSPEC_XIM_PSTR
])

(define_insn "addha"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ADDHA)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)"
  "addha\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "addva"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ADDVA)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)"
  "addva\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmopah"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMOPAH)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "fmopah\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmopas"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMOPAS)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "fmopas\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmopsh"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMOPSH)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "fmopsh\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmopss"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMOPSS)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "fmopss\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmopa"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMOPA)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "fmopa\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmops"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMOPS)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "fmops\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "bfmopa"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_BFMOPA)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "bfmopa\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "bfmops"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_BFMOPS)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "bfmops\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "smopa"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_SMOPA)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "smopa\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "smops"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_SMOPS)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "smops\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "sumopa"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_SUMOPA)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "sumopa\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "sumops"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_SUMOPS)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "sumops\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "umopa"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_UMOPA)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "umopa\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "umops"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_UMOPS)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "umops\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "usmopa"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_USMOPA)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "usmopa\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "usmops"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_USMOPS)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 31)
   && IN_RANGE (INTVAL (operands[4]), 0, 31)"
  "usmops\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fdot_2"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_FDOT_2)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 15)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)"
  "fdot.2\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fdot_4"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_FDOT_4)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "fdot.4\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "sdot_2"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_SDOT_2)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 15)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)"
  "sdot.2\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "sdot_4"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_SDOT_4)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "sdot.4\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "udot_2"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_UDOT_2)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 15)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)"
  "udot.2\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "udot_4"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_UDOT_4)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "udot.4\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "smlal_2"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_SMLAL_2)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 15)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)"
  "smlal.2\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "smlal_4"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_SMLAL_4)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "smlal.4\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "umlal_2"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_UMLAL_2)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 15)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)"
  "umlal.2\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "umlal_4"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_UMLAL_4)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "umlal.4\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmla_2s"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMLA_2S)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)
   && IN_RANGE (INTVAL (operands[4]), 0, 15)"
  "fmla.2s\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmla_2sh"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMLA_2SH)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)
   && IN_RANGE (INTVAL (operands[4]), 0, 15)"
  "fmla.2sh\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmla_4s"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMLA_4S)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)"
  "fmla.4s\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmla_4sh"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMLA_4SH)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)"
  "fmla.4sh\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmlal_2d"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMLAL_2D)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)
   && IN_RANGE (INTVAL (operands[4]), 0, 15)"
  "fmlal.2d\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "fmlal_4d"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_FMLAL_4D)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)"
  "fmlal.4d\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "smlall_2"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_SMLALL_2)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 1)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)
   && IN_RANGE (INTVAL (operands[4]), 0, 15)"
  "smlall.2\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "smlall_4"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_SMLALL_4)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 1)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)"
  "smlall.4\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "umlall_2"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_UMLALL_2)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 1)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)
   && IN_RANGE (INTVAL (operands[4]), 0, 15)"
  "umlall.2\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "umlall_4"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_UMLALL_4)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 1)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)"
  "umlall.4\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_tvs8"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_TVS8)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 3)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)
   && IN_RANGE (INTVAL (operands[4]), 0, 1)"
  "mova.tvs8\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_tvs16"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_TVS16)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 1)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "mova.tvs16\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_tvs32"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_TVS32)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 3)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "mova.tvs32\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_tvs64"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_TVS64)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 1)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "mova.tvs64\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_tvs128"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_TVS128)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 15)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 1)"
  "mova.tvs128\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_vts8"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VTS8)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 7)
   && IN_RANGE (INTVAL (operands[2]), 0, 3)
   && IN_RANGE (INTVAL (operands[3]), 0, 15)
   && IN_RANGE (INTVAL (operands[4]), 0, 1)"
  "mova.vts8\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_vts16"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VTS16)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 1)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "mova.vts16\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_vts32"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VTS32)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 3)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "mova.vts32\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_vts64"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VTS64)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 1)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "mova.vts64\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_vts128"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VTS128)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 15)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 1)"
  "mova.vts128\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_tvr8"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_TVR8)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 3)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)"
  "mova.tvr8\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_tvr16"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_TVR16)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)
   && IN_RANGE (INTVAL (operands[4]), 0, 1)"
  "mova.tvr16\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_tvr32"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_TVR32)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 3)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)"
  "mova.tvr32\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_tvr64"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_TVR64)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)"
  "mova.tvr64\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_vtr8"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VTR8)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 3)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)"
  "mova.vtr8\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_vtr16"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VTR16)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)
   && IN_RANGE (INTVAL (operands[4]), 0, 1)"
  "mova.vtr16\t%0, %1, %2, %3, %4"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_vtr32"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VTR32)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 3)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)"
  "mova.vtr32\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_vtr64"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VTR64)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)"
  "mova.vtr64\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_av"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_AV)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)"
  "mova.av\t%0, %1, %2"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "mova_va"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")]
                    UNSPEC_XIM_MOVA_VA)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 3)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)"
  "mova.va\t%0, %1, %2"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "ldr"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_LDR)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 15)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)"
  "ldr\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "str"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_STR)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 15)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)"
  "str\t%0, %1, %2, %3"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "ld1b"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_LD1B)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 15)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 3)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "ld1b\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "st1b"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_ST1B)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 15)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 3)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "st1b\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "ld1q"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_LD1Q)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 15)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 3)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "ld1q\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "st1q"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")]
                    UNSPEC_XIM_ST1Q)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 15)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 3)
   && IN_RANGE (INTVAL (operands[5]), 0, 1)"
  "st1q\t%0, %1, %2, %3, %4, %5"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "ld1d"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")
                     (match_operand:SI 6 "const_int_operand" "n")]
                    UNSPEC_XIM_LD1D)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)
   && IN_RANGE (INTVAL (operands[5]), 0, 3)
   && IN_RANGE (INTVAL (operands[6]), 0, 1)"
  "ld1d\t%0, %1, %2, %3, %4, %5, %6"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "st1d"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")
                     (match_operand:SI 6 "const_int_operand" "n")]
                    UNSPEC_XIM_ST1D)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 7)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 1)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)
   && IN_RANGE (INTVAL (operands[5]), 0, 3)
   && IN_RANGE (INTVAL (operands[6]), 0, 1)"
  "st1d\t%0, %1, %2, %3, %4, %5, %6"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "ld1h"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")
                     (match_operand:SI 6 "const_int_operand" "n")]
                    UNSPEC_XIM_LD1H)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 1)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)
   && IN_RANGE (INTVAL (operands[5]), 0, 3)
   && IN_RANGE (INTVAL (operands[6]), 0, 1)"
  "ld1h\t%0, %1, %2, %3, %4, %5, %6"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "st1h"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")
                     (match_operand:SI 6 "const_int_operand" "n")]
                    UNSPEC_XIM_ST1H)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 1)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)
   && IN_RANGE (INTVAL (operands[5]), 0, 3)
   && IN_RANGE (INTVAL (operands[6]), 0, 1)"
  "st1h\t%0, %1, %2, %3, %4, %5, %6"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "ld1w"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")
                     (match_operand:SI 6 "const_int_operand" "n")]
                    UNSPEC_XIM_LD1W)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)
   && IN_RANGE (INTVAL (operands[5]), 0, 3)
   && IN_RANGE (INTVAL (operands[6]), 0, 1)"
  "ld1w\t%0, %1, %2, %3, %4, %5, %6"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "st1w"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")
                     (match_operand:SI 4 "const_int_operand" "n")
                     (match_operand:SI 5 "const_int_operand" "n")
                     (match_operand:SI 6 "const_int_operand" "n")]
                    UNSPEC_XIM_ST1W)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 3)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 3)
   && IN_RANGE (INTVAL (operands[4]), 0, 7)
   && IN_RANGE (INTVAL (operands[5]), 0, 3)
   && IN_RANGE (INTVAL (operands[6]), 0, 1)"
  "st1w\t%0, %1, %2, %3, %4, %5, %6"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "lim"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")]
                    UNSPEC_XIM_LIM)]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 4095)
   && IN_RANGE (INTVAL (operands[2]), 0, 1)"
  "lim\t%0, %1, %2"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "zero"
  [(unspec_volatile [(const_int 0)] UNSPEC_XIM_ZERO)]
  "TARGET_XIM"
  "zero"
  [(set_attr "type" "xim")
   (set_attr "mode" "SI")])

(define_insn "zld1b"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ZLD1B)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "zld1b\t%0, %1, %2, %3"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "zld1h"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ZLD1H)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "zld1h\t%0, %1, %2, %3"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "zld1w"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ZLD1W)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "zld1w\t%0, %1, %2, %3"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "zld1d"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ZLD1D)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "zld1d\t%0, %1, %2, %3"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "zldr"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")]
                    UNSPEC_XIM_ZLDR)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 511)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)"
  "zldr\t%0, %1, %2"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "pldr"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")]
                    UNSPEC_XIM_PLDR)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 511)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)"
  "pldr\t%0, %1, %2"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "zst1b"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ZST1B)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "zst1b\t%0, %1, %2, %3"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "zst1h"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ZST1H)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "zst1h\t%0, %1, %2, %3"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "zst1w"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ZST1W)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "zst1w\t%0, %1, %2, %3"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "zst1d"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")
                     (match_operand:SI 3 "const_int_operand" "n")]
                    UNSPEC_XIM_ZST1D)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 31)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)
   && IN_RANGE (INTVAL (operands[3]), 0, 7)"
  "zst1d\t%0, %1, %2, %3"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "zstr"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")]
                    UNSPEC_XIM_ZSTR)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 511)
   && IN_RANGE (INTVAL (operands[2]), 0, 31)"
  "zstr\t%0, %1, %2"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])

(define_insn "pstr"
  [(unspec_volatile [(match_operand:SI 0 "const_int_operand" "n")
                     (match_operand:SI 1 "const_int_operand" "n")
                     (match_operand:SI 2 "const_int_operand" "n")]
                    UNSPEC_XIM_PSTR)
   (clobber (mem:BLK (scratch)))]
  "TARGET_XIM
   && IN_RANGE (INTVAL (operands[0]), 0, 31)
   && IN_RANGE (INTVAL (operands[1]), 0, 511)
   && IN_RANGE (INTVAL (operands[2]), 0, 7)"
  "pstr\t%0, %1, %2"
  [(set_attr "type" "xim") (set_attr "mode" "SI")])
