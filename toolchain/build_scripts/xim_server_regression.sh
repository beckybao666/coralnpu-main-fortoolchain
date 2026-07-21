#!/bin/sh

set -eu

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_ROOT=$(CDPATH= cd -- "${SCRIPT_DIR}/../.." && pwd)

# Keep the one-command entry point safe when this tree arrived as a Windows
# ZIP.  This is idempotent; the builder also calls it when run directly.
sh "${SCRIPT_DIR}/prepare_linux_after_zip.sh" --quiet

TOOLCHAIN_OUT_DIR=${TOOLCHAIN_OUT_DIR:-"${PROJECT_ROOT}/toolchain/local/xim"}
GNU_TOOLCHAIN_BUILD_DIR=${GNU_TOOLCHAIN_BUILD_DIR:-"${PROJECT_ROOT}/toolchain/.build/riscv-gnu-toolchain-rv32-xim"}
CORAL_MARCH=${CORAL_MARCH:-rv32imf_zve32f_zicsr_zifencei_zbb_xim}
CORAL_MABI=${CORAL_MABI:-ilp32}
BAZEL=${BAZEL:-bazel}
PYTHON=${PYTHON:-python3}
BAZEL_TARGETS=${BAZEL_TARGETS:-"//tests/cocotb/matrix/ml_ops:matrix_instr_step.elf //tests/cocotb/matrix/ml_ops:matrix_instr_accum.elf //tests/cocotb/matrix/ml_ops:matrix_instr_sequence.elf //tests/cocotb/matrix/ml_ops:matrix_frontdoor_data_path.elf //tests/cocotb:matrix_nn_mobilenet_tflm_runner.elf"}
RUN_COCOTB_REGRESSION=${RUN_COCOTB_REGRESSION:-1}

# Keep a relative override stable when this script is invoked from outside the
# checkout, and pass the same absolute install tree to the builder child.
case "${TOOLCHAIN_OUT_DIR}" in
  /*) ;;
  *) TOOLCHAIN_OUT_DIR="${PROJECT_ROOT}/${TOOLCHAIN_OUT_DIR}" ;;
esac
export TOOLCHAIN_OUT_DIR
BAZEL_TOOLCHAIN_OVERRIDE="--override_repository=toolchain_coralnpu_v2=${TOOLCHAIN_OUT_DIR}"

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

expect_fixed_text() {
  pattern=$1
  file=$2
  grep -Fq -- "${pattern}" "${file}" || fail "missing '${pattern}' in ${file}"
}

# Every Bazel command in this script goes through this wrapper.  WORKSPACE
# supplies the default local XIM install, while --override_repository also
# keeps an explicitly selected TOOLCHAIN_OUT_DIR from diverging from Bazel.
bazel_with_xim() {
  bazel_subcommand=$1
  shift
  "${BAZEL}" "${bazel_subcommand}" "${BAZEL_TOOLCHAIN_OVERRIDE}" "$@"
}

if [ "${SKIP_TOOLCHAIN_BUILD:-0}" != "1" ]; then
  sh "${SCRIPT_DIR}/coralnpu_v2_toolchain_build.sh"
fi

command -v "${PYTHON}" >/dev/null 2>&1 || fail "Python command not found: ${PYTHON}"
"${PYTHON}" "${SCRIPT_DIR}/verify_xim_source_contract.py" --root "${PROJECT_ROOT}"

GCC="${TOOLCHAIN_OUT_DIR}/bin/riscv32-unknown-elf-gcc"
OBJDUMP="${TOOLCHAIN_OUT_DIR}/bin/riscv32-unknown-elf-objdump"
for required_tool in "${GCC}" "${OBJDUMP}"; do
  [ -x "${required_tool}" ] || fail "missing executable ${required_tool}"
done

# Static integration contract: Bazel must select the local GNU XIM toolchain,
# and the normal MobileNet program must exercise mnemonics rather than .word.
expect_fixed_text 'path = "toolchain/local/xim"' "${PROJECT_ROOT}/WORKSPACE"
expect_fixed_text 'rv32imf_zve32f_zicsr_zifencei_zbb_xim' \
  "${PROJECT_ROOT}/toolchain/cc_toolchain_config.bzl"
expect_fixed_text 'compiler = "gcc"' \
  "${PROJECT_ROOT}/toolchain/cc_toolchain_config.bzl"
expect_fixed_text 'asm volatile("zero\n"' \
  "${PROJECT_ROOT}/tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.cc"
expect_fixed_text 'asm volatile("smopa 0, 5, 7, 2, 3\n"' \
  "${PROJECT_ROOT}/tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.cc"

SMOKE_DIR="${GNU_TOOLCHAIN_BUILD_DIR}/xim-server-regression"
mkdir -p "${SMOKE_DIR}"

# GCC builtin smoke.  This checks builtin registration/lowering and then lets
# the modified GNU assembler encode all four phase-1 control/compute examples.
printf '%s\n' \
  '__attribute__((noinline)) void xim_builtin_smoke(void) {' \
  '  __builtin_riscv_zero();' \
  '  __builtin_riscv_smopa(0, 5, 7, 2, 3);' \
  '  __builtin_riscv_lim(1, 0x015, 1);' \
  '  __builtin_riscv_zld1b(31, 31, 31, 7);' \
  '  __builtin_riscv_zld1h(31, 31, 31, 7);' \
  '  __builtin_riscv_zld1w(31, 31, 31, 7);' \
  '  __builtin_riscv_zld1d(31, 31, 31, 7);' \
  '  __builtin_riscv_zldr(31, 511, 31);' \
  '  __builtin_riscv_pldr(31, 511, 7);' \
  '  __builtin_riscv_zst1b(31, 31, 31, 7);' \
  '  __builtin_riscv_zst1h(31, 31, 31, 7);' \
  '  __builtin_riscv_zst1w(31, 31, 31, 7);' \
  '  __builtin_riscv_zst1d(31, 31, 31, 7);' \
  '  __builtin_riscv_zstr(31, 511, 31);' \
  '  __builtin_riscv_pstr(31, 511, 7);' \
  '}' > "${SMOKE_DIR}/xim_builtin_smoke.c"

"${GCC}" \
  -O2 \
  -march="${CORAL_MARCH}" \
  -mabi="${CORAL_MABI}" \
  -c "${SMOKE_DIR}/xim_builtin_smoke.c" \
  -o "${SMOKE_DIR}/xim_builtin_smoke.o"

"${OBJDUMP}" -d "${SMOKE_DIR}/xim_builtin_smoke.o" \
  > "${SMOKE_DIR}/xim_builtin_smoke.objdump"

grep -Eiq '7600002b[[:space:]]+zero' \
  "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZERO builtin mismatch"
grep -Eiq '162f462b[[:space:]]+smopa[[:space:]]+0,5,7,2,3' \
  "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC SMOPA builtin mismatch"
grep -Eiq '7802b0ab[[:space:]]+lim[[:space:]]+1,21,1' \
  "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC LIM builtin mismatch"
grep -Eiq '6ffe7fdb[[:space:]]+zld1b[[:space:]]+31,31,31,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZLD1B builtin mismatch"
grep -Eiq '77fe7fdb[[:space:]]+zld1h[[:space:]]+31,31,31,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZLD1H builtin mismatch"
grep -Eiq '7ffe7fdb[[:space:]]+zld1w[[:space:]]+31,31,31,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZLD1W builtin mismatch"
grep -Eiq '87fe7fdb[[:space:]]+zld1d[[:space:]]+31,31,31,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZLD1D builtin mismatch"
grep -Eiq '8ffdffdb[[:space:]]+zldr[[:space:]]+31,511,31' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZLDR builtin mismatch"
grep -Eiq '97fc7fdb[[:space:]]+pldr[[:space:]]+31,511,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC PLDR builtin mismatch"
grep -Eiq '9ffe7fdb[[:space:]]+zst1b[[:space:]]+31,31,31,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZST1B builtin mismatch"
grep -Eiq 'a7fe7fdb[[:space:]]+zst1h[[:space:]]+31,31,31,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZST1H builtin mismatch"
grep -Eiq 'affe7fdb[[:space:]]+zst1w[[:space:]]+31,31,31,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZST1W builtin mismatch"
grep -Eiq 'b7fe7fdb[[:space:]]+zst1d[[:space:]]+31,31,31,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZST1D builtin mismatch"
grep -Eiq 'bffdffdb[[:space:]]+zstr[[:space:]]+31,511,31' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC ZSTR builtin mismatch"
grep -Eiq 'c7fc7fdb[[:space:]]+pstr[[:space:]]+31,511,7' "${SMOKE_DIR}/xim_builtin_smoke.objdump" || fail "GCC PSTR builtin mismatch"

if grep -Eiq '[[:space:]]pset[[:space:]]' "${SMOKE_DIR}/xim_builtin_smoke.objdump"; then
  fail "deprecated PSET unexpectedly remains in GCC output"
fi

# The focused DejaGNU suites are optional because some build servers do not
# have runtest/a target simulator installed.  When enabled, they exercise the
# checked-in GAS/objdump and GCC XIM regression cases rather than only this
# front-door smoke.
if [ "${RUN_TOOLCHAIN_TESTSUITES:-0}" = "1" ]; then
  [ -d "${GNU_TOOLCHAIN_BUILD_DIR}/build-binutils-newlib" ] \
    || fail "missing binutils build directory"
  [ -d "${GNU_TOOLCHAIN_BUILD_DIR}/build-gcc-newlib-stage2" ] \
    || fail "missing GCC stage2 build directory"
  make -C "${GNU_TOOLCHAIN_BUILD_DIR}/build-binutils-newlib" \
    check-gas 'RUNTESTFLAGS=riscv/xim*'
  make -C "${GNU_TOOLCHAIN_BUILD_DIR}/build-gcc-newlib-stage2" \
    check-gcc 'RUNTESTFLAGS=gcc.target/riscv/xim*.c'
fi

command -v "${BAZEL}" >/dev/null 2>&1 || fail "Bazel command not found: ${BAZEL}"
(
  cd "${PROJECT_ROOT}"
  # Intentional word splitting: BAZEL_TARGETS is a whitespace-separated list
  # of labels and lets a server add more ELF checks without editing this file.
  bazel_with_xim build ${BAZEL_TARGETS}
)

BAZEL_ELFS=""
for bazel_target in ${BAZEL_TARGETS}; do
  bazel_elf=$(
    cd "${PROJECT_ROOT}"
    bazel_with_xim cquery --output=files "${bazel_target}" | tail -n 1
  )
  [ -n "${bazel_elf}" ] || fail "Bazel did not report an output for ${bazel_target}"
  case "${bazel_elf}" in
    /*) ;;
    *) bazel_elf="${PROJECT_ROOT}/${bazel_elf}" ;;
  esac
  [ -f "${bazel_elf}" ] || fail "Bazel output does not exist: ${bazel_elf}"
  dump_name=$(basename "${bazel_elf}")
  "${OBJDUMP}" -d "${bazel_elf}" > "${SMOKE_DIR}/${dump_name}.objdump"
  BAZEL_ELFS="${BAZEL_ELFS}\n    ${bazel_target}: ${bazel_elf}"
done

grep -Eiq '162f462b[[:space:]]+smopa[[:space:]]+0,5,7,2,3' \
  "${SMOKE_DIR}/matrix_instr_step.elf.objdump" \
  || fail "Bazel single-instruction ELF SMOPA encoding mismatch"
grep -Eiq '[[:space:]](fmopah|fmopas|smopa)[[:space:]]' \
  "${SMOKE_DIR}/matrix_instr_accum.elf.objdump" \
  || fail "Bazel accumulate ELF has no decoded XIM mnemonic"
grep -Eiq '162f462b[[:space:]]+smopa[[:space:]]+0,5,7,2,3' \
  "${SMOKE_DIR}/matrix_instr_sequence.elf.objdump" \
  || fail "Bazel sequence ELF SMOPA encoding mismatch"
grep -Eiq '7600002b[[:space:]]+zero' \
  "${SMOKE_DIR}/matrix_frontdoor_data_path.elf.objdump" \
  || fail "Bazel frontdoor ELF ZERO encoding mismatch"
grep -Eiq '7600002b[[:space:]]+zero' \
  "${SMOKE_DIR}/matrix_nn_mobilenet_tflm_runner.elf.objdump" \
  || fail "Bazel MobileNet ELF ZERO encoding mismatch"
grep -Eiq '162f462b[[:space:]]+smopa[[:space:]]+0,5,7,2,3' \
  "${SMOKE_DIR}/matrix_nn_mobilenet_tflm_runner.elf.objdump" \
  || fail "Bazel MobileNet ELF SMOPA encoding mismatch"

COCOTB_STATUS="skipped (RUN_COCOTB_REGRESSION=0)"
if [ "${RUN_COCOTB_REGRESSION}" = "1" ]; then
  (
    cd "${PROJECT_ROOT}"
    # Preserve the original cocotb targets and selector semantics.  The first
    # four commands cover all normal single/accumulate/sequence/frontdoor
    # programs; the fifth preserves the explicit malformed-instruction trap
    # checks whose five raw .word encodings are intentional.
    bazel_with_xim test --test_env=MATRIX_STEP_GROUP=all_matrix \
      //tests/cocotb:matrix_ml_ops_cocotb_test_core_mini_matrix_instr_step_smoke
    bazel_with_xim test \
      //tests/cocotb:matrix_ml_ops_accumulate_cocotb_test_core_mini_matrix_instr_accumulate_sequence_smoke
    bazel_with_xim test --test_env=MATRIX_SEQUENCE_GROUP=all \
      //tests/cocotb:matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke
    bazel_with_xim test \
      //tests/cocotb:matrix_frontdoor_data_path_cocotb_test_core_mini_matrix_frontdoor_data_path_smoke
    bazel_with_xim test --test_env=MATRIX_SEQUENCE_GROUP=trap_debug \
      --test_env=MATRIX_SEQUENCE_ENABLE_FAULT_CASES=1 \
      //tests/cocotb:matrix_ml_ops_sequence_cocotb_test_core_mini_matrix_instr_sequence_smoke
  )
  COCOTB_STATUS="passed: single, accumulate, sequence, frontdoor, trap injection"
fi

cat <<EOF
CoralNPU XIM server regression PASS
  toolchain: ${TOOLCHAIN_OUT_DIR}
  bazel override: ${BAZEL_TOOLCHAIN_OVERRIDE}
  arch:      ${CORAL_MARCH}
  abi:       ${CORAL_MABI}
  bazel ELF targets:${BAZEL_ELFS}
  cocotb:    ${COCOTB_STATUS}
  logs:      ${SMOKE_DIR}
EOF
