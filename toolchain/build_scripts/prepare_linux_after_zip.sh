#!/bin/sh

set -eu

# Windows ZIP archives do not reliably preserve Unix executable bits.  The
# modified GNU toolchain keeps its Git indexes in the delivery tree, so those
# indexes remain the source of truth for every tracked 100755 file.
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_ROOT=$(CDPATH= cd -- "${SCRIPT_DIR}/../.." && pwd)
GNU_TOOLCHAIN_SRC=${GNU_TOOLCHAIN_SRC:-"${SCRIPT_DIR}/riscv-gnu-toolchain"}
QUIET=0

if [ "${1:-}" = "--quiet" ]; then
  QUIET=1
fi

fail() {
  echo "ERROR: $*" >&2
  exit 1
}

restore_git_executables() {
  repo=$1
  [ -e "${repo}/.git" ] || fail "missing Git metadata required for ZIP permission recovery: ${repo}/.git"

  git -c "safe.directory=${repo}" -C "${repo}" rev-parse --is-inside-work-tree \
    >/dev/null 2>&1 \
    || fail "invalid Git worktree metadata: ${repo}"

  git -c "safe.directory=${repo}" -c core.quotePath=false -C "${repo}" \
    ls-files --stage |
    gawk '$1 == "100755" { sub(/^[^\t]*\t/, ""); print }' |
    while IFS= read -r relative_path; do
      [ -f "${repo}/${relative_path}" ] \
        || fail "tracked executable is missing: ${repo}/${relative_path}"
      chmod u+x "${repo}/${relative_path}"
      [ -x "${repo}/${relative_path}" ] \
        || fail "failed to restore tracked executable: ${repo}/${relative_path}"
    done
}

list_shebang_files() {
  tree=$1
  [ -d "${tree}" ] || fail "missing bundled prerequisite directory: ${tree}"

  # These four prerequisite trees are unpacked source archives and therefore
  # have no Git indexes.  Scan in the C locale so binary MPFR test data cannot
  # trigger multibyte-locale warnings while gawk reads only each first line.
  LC_ALL=C find "${tree}" -type f -exec gawk '
    FNR == 1 {
      if (substr($0, 1, 2) == "#!") print FILENAME
      nextfile
    }
  ' {} +
}

command -v git >/dev/null 2>&1 || fail "git is required to restore executable bits after ZIP extraction"
command -v gawk >/dev/null 2>&1 || fail "gawk is required to restore executable bits after ZIP extraction"
command -v find >/dev/null 2>&1 || fail "find is required to restore executable bits after ZIP extraction"
command -v chmod >/dev/null 2>&1 || fail "chmod is required to restore executable bits after ZIP extraction"

# Restore the exact modes recorded by the modified toolchain and all four Git
# source trees used by the RV32 newlib build.  GDB is a separate repository;
# omitting it leaves gdb/configure non-executable after Windows ZIP extraction.
for repo in \
  "${GNU_TOOLCHAIN_SRC}" \
  "${GNU_TOOLCHAIN_SRC}/binutils" \
  "${GNU_TOOLCHAIN_SRC}/gcc" \
  "${GNU_TOOLCHAIN_SRC}/newlib" \
  "${GNU_TOOLCHAIN_SRC}/gdb"; do
  restore_git_executables "${repo}"
done

# GCC's bundled GMP, MPFR, MPC and ISL sources are not tracked by the GCC Git
# index.  Restore every shebang script explicitly.  The fixed counts are an
# integrity gate for this pinned source delivery and prevent a partial archive
# from being accepted silently.
GCC_PREREQ_TOTAL=0
for spec in gmp:23 mpfr:17 mpc:12 isl:24; do
  prereq_name=${spec%%:*}
  expected_count=${spec##*:}
  prereq_tree="${GNU_TOOLCHAIN_SRC}/gcc/${prereq_name}"
  actual_count=$(list_shebang_files "${prereq_tree}" | gawk 'END { print NR + 0 }')

  [ "${actual_count}" -eq "${expected_count}" ] \
    || fail "unexpected shebang count in ${prereq_tree}: expected ${expected_count}, got ${actual_count}"

  list_shebang_files "${prereq_tree}" |
    while IFS= read -r script_path; do
      chmod u+x "${script_path}"
      [ -x "${script_path}" ] \
        || fail "failed to restore bundled prerequisite executable: ${script_path}"
    done

  GCC_PREREQ_TOTAL=$((GCC_PREREQ_TOTAL + actual_count))
done

[ "${GCC_PREREQ_TOTAL}" -eq 76 ] \
  || fail "unexpected total bundled prerequisite shebang count: ${GCC_PREREQ_TOTAL}"

# The CoralNPU project root in this Windows workspace has no usable Git index.
# Restore the project-owned scripts that Bazel invokes directly and make all
# ordinary script files executable.  Adding an execute bit to an interpreter-
# driven source file is harmless and makes the ZIP handoff deterministic.
find "${PROJECT_ROOT}" \
  \( \
    -path "${GNU_TOOLCHAIN_SRC}" -o \
    -path "${PROJECT_ROOT}/backup20260712_1009_coralnpu-main-forfpga" -o \
    -path "${PROJECT_ROOT}/bazel-bin" -o \
    -path "${PROJECT_ROOT}/bazel-coralnpu-main" -o \
    -path "${PROJECT_ROOT}/bazel-testlogs" -o \
    -path "${PROJECT_ROOT}/xsim.dir" -o \
    -path "${PROJECT_ROOT}/verdiLog" \
  \) -prune -o \
  -type f \( \
    -name '*.sh' -o -name '*.bash' -o -name '*.pl' -o -name '*.tcl' \
  \) -exec chmod u+x {} +

if [ -d "${PROJECT_ROOT}/toolchain/wrappers" ]; then
  find "${PROJECT_ROOT}/toolchain/wrappers" -maxdepth 1 -type f \
    ! -name BUILD -exec chmod u+x {} +
fi

for required_executable in \
  "${GNU_TOOLCHAIN_SRC}/configure" \
  "${GNU_TOOLCHAIN_SRC}/binutils/configure" \
  "${GNU_TOOLCHAIN_SRC}/gcc/configure" \
  "${GNU_TOOLCHAIN_SRC}/gcc/gcc/config/riscv/arch-canonicalize" \
  "${GNU_TOOLCHAIN_SRC}/gcc/gcc/config/riscv/multilib-generator" \
  "${GNU_TOOLCHAIN_SRC}/gcc/mpfr/tools/get_patches.sh" \
  "${GNU_TOOLCHAIN_SRC}/gdb/configure" \
  "${GNU_TOOLCHAIN_SRC}/newlib/configure" \
  "${PROJECT_ROOT}/toolchain/wrappers/gcc" \
  "${PROJECT_ROOT}/toolchain/wrappers/ld" \
  "${PROJECT_ROOT}/toolchain/wrappers/ar" \
  "${PROJECT_ROOT}/toolchain/wrappers/cpp" \
  "${PROJECT_ROOT}/toolchain/wrappers/objdump" \
  "${PROJECT_ROOT}/toolchain/wrappers/objcopy" \
  "${PROJECT_ROOT}/utils/get_workspace_status.sh"; do
  [ -x "${required_executable}" ] \
    || fail "executable-bit recovery failed: ${required_executable}"
done

if [ "${QUIET}" != "1" ]; then
  cat <<EOF
Linux executable permissions restored after ZIP extraction.
  project:   ${PROJECT_ROOT}
  toolchain: ${GNU_TOOLCHAIN_SRC}
  coverage:  Git 100755 files in top/binutils/gcc/newlib/gdb
  coverage:  ${GCC_PREREQ_TOTAL} shebang files in gcc/{gmp,mpfr,mpc,isl}
EOF
fi
