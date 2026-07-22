#!/bin/sh

set -eu

# Build the checked-out, modified GNU toolchain.  Do not clone the official
# repository here: doing so would silently discard the local XIM binutils/GCC
# changes that this project is intended to validate.
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_ROOT=$(CDPATH= cd -- "${SCRIPT_DIR}/../.." && pwd)

# A Windows-created ZIP normally extracts scripts as non-executable files on
# Linux.  Repair modes from the checked-in Git indexes before configure or any
# generated build rule tries to execute them.
sh "${SCRIPT_DIR}/prepare_linux_after_zip.sh" --quiet

GNU_TOOLCHAIN_SRC=${GNU_TOOLCHAIN_SRC:-"${SCRIPT_DIR}/riscv-gnu-toolchain"}
GNU_TOOLCHAIN_BUILD_DIR=${GNU_TOOLCHAIN_BUILD_DIR:-"${PROJECT_ROOT}/toolchain/.build/riscv-gnu-toolchain-rv32-xim"}
TOOLCHAIN_OUT_DIR=${TOOLCHAIN_OUT_DIR:-"${PROJECT_ROOT}/toolchain/local/xim"}

# A relative override must have the same meaning for this script and for the
# Bazel regression wrapper: relative to the project root, not to configure's
# temporary build directory.
case "${TOOLCHAIN_OUT_DIR}" in
  /*) ;;
  *) TOOLCHAIN_OUT_DIR="${PROJECT_ROOT}/${TOOLCHAIN_OUT_DIR}" ;;
esac

CORAL_MARCH=${CORAL_MARCH:-rv32imf_zve32f_zicsr_zifencei_zbb_xim}
CORAL_MABI=${CORAL_MABI:-ilp32}
JOBS=${JOBS:-8}

# --override_repository replaces WORKSPACE's new_local_repository rule.  Make
# the install tree self-contained so a custom TOOLCHAIN_OUT_DIR still exports
# the :all_files label consumed by toolchain/cc_toolchain_config.bzl.
write_bazel_repository_files() {
  cat > "${TOOLCHAIN_OUT_DIR}/WORKSPACE" <<'EOF'
workspace(name = "toolchain_coralnpu_v2")
EOF
  cat > "${TOOLCHAIN_OUT_DIR}/BUILD.bazel" <<'EOF'
licenses(["notice"])
exports_files(glob(["**"]))
package(default_visibility = ["//visibility:public"])
filegroup(
    name = "all_files",
    srcs = glob(["**"]),
)
EOF
}

for required_dir in binutils gcc newlib; do
  if [ ! -d "${GNU_TOOLCHAIN_SRC}/${required_dir}" ]; then
    echo "ERROR: missing ${GNU_TOOLCHAIN_SRC}/${required_dir}" >&2
    echo "Initialize/copy the modified toolchain source tree before building." >&2
    exit 1
  fi
done

mkdir -p "${GNU_TOOLCHAIN_BUILD_DIR}" "${TOOLCHAIN_OUT_DIR}"

if [ ! -f "${GNU_TOOLCHAIN_BUILD_DIR}/Makefile" ]; then
  (
    cd "${GNU_TOOLCHAIN_BUILD_DIR}"
    "${GNU_TOOLCHAIN_SRC}/configure" \
      --prefix="${TOOLCHAIN_OUT_DIR}" \
      --with-arch="${CORAL_MARCH}" \
      --with-abi="${CORAL_MABI}" \
      --with-cmodel=medany \
      --disable-multilib
  )
fi

make -C "${GNU_TOOLCHAIN_BUILD_DIR}" -j "${JOBS}" newlib

GCC="${TOOLCHAIN_OUT_DIR}/bin/riscv32-unknown-elf-gcc"
GXX="${TOOLCHAIN_OUT_DIR}/bin/riscv32-unknown-elf-g++"
AS="${TOOLCHAIN_OUT_DIR}/bin/riscv32-unknown-elf-as"
OBJDUMP="${TOOLCHAIN_OUT_DIR}/bin/riscv32-unknown-elf-objdump"

for required_tool in "${GCC}" "${GXX}" "${AS}" "${OBJDUMP}"; do
  if [ ! -x "${required_tool}" ]; then
    echo "ERROR: expected tool was not installed: ${required_tool}" >&2
    exit 1
  fi
done

write_bazel_repository_files

# Front-door smoke test: the compiler driver must pass the XIM architecture to
# the modified GNU assembler, which must encode ZERO as 0x7600002b.  This test
# intentionally uses the mnemonic rather than .word.
SMOKE_DIR="${GNU_TOOLCHAIN_BUILD_DIR}/xim-smoke"
mkdir -p "${SMOKE_DIR}"
printf '%s\n' \
  '.text' \
  '.globl xim_zero_smoke' \
  'xim_zero_smoke:' \
  '  zero' > "${SMOKE_DIR}/xim_zero_smoke.S"

"${GCC}" \
  -march="${CORAL_MARCH}" \
  -mabi="${CORAL_MABI}" \
  -c "${SMOKE_DIR}/xim_zero_smoke.S" \
  -o "${SMOKE_DIR}/xim_zero_smoke.o"

"${OBJDUMP}" -d "${SMOKE_DIR}/xim_zero_smoke.o" \
  > "${SMOKE_DIR}/xim_zero_smoke.objdump"

if ! grep -Eiq '7600002b[[:space:]]+zero' "${SMOKE_DIR}/xim_zero_smoke.objdump"; then
  echo "ERROR: XIM ZERO mnemonic did not assemble/disassemble as 0x7600002b." >&2
  cat "${SMOKE_DIR}/xim_zero_smoke.objdump" >&2
  exit 1
fi

cat <<EOF
CoralNPU XIM GNU toolchain build completed.
  source:  ${GNU_TOOLCHAIN_SRC}
  build:   ${GNU_TOOLCHAIN_BUILD_DIR}
  install: ${TOOLCHAIN_OUT_DIR}
  arch:    ${CORAL_MARCH}
  abi:     ${CORAL_MABI}

Bazel regression must resolve this install tree as @toolchain_coralnpu_v2.
EOF
