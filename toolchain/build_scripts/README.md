# Build the CoralNPU GNU XIM toolchain

Run this script on the Linux build server from any working directory:

```sh
sh toolchain/build_scripts/coralnpu_v2_toolchain_build.sh
```

If the project was packed on Windows as a ZIP, Unix executable bits are not
reliable.  Both the build and regression entry points automatically run:

```sh
sh toolchain/build_scripts/prepare_linux_after_zip.sh
```

The recovery script restores the exact tracked `100755` modes from the
modified toolchain Git indexes and checks the CoralNPU Bazel wrappers.  Keep
the modified tree's `.git` directory and its submodule `.git` files in the
ZIP; `xxx_ori` is not required in the server delivery.

It builds the modified source tree already present at:

```text
toolchain/build_scripts/riscv-gnu-toolchain
```

It does **not** clone the official RISC-V toolchain.  Cloning the official tree
would lose the local XIM changes.

The defaults are:

```text
source:  toolchain/build_scripts/riscv-gnu-toolchain
build:   toolchain/.build/riscv-gnu-toolchain-rv32-xim
install: toolchain/local/xim
arch:    rv32imf_zve32f_zicsr_zifencei_zbb_xim
abi:     ilp32
```

Optional environment overrides are `GNU_TOOLCHAIN_SRC`,
`GNU_TOOLCHAIN_BUILD_DIR`, `TOOLCHAIN_OUT_DIR`, `CORAL_MARCH`, `CORAL_MABI`,
and `JOBS`.

After installation the script compiles an assembly file containing the `zero`
mnemonic and checks that GNU objdump reports `7600002b zero`.  Bazel's
`@toolchain_coralnpu_v2` repository points at the default install directory.

Run the complete phase-1 server smoke with one command:

```sh
sh toolchain/build_scripts/xim_server_regression.sh
```

By default it calls the build script, checks the Bazel/local-toolchain contract,
compiles ZERO/SMOPA/LIM/PSET GCC builtins, validates their objdump output, builds
the single, accumulate, sequence, frontdoor, and MobileNet ELF targets, checks
their XIM encodings, and runs the single/accumulate/sequence/frontdoor/trap
cocotb acceptance paths.  Set `SKIP_TOOLCHAIN_BUILD=1` to reuse an already
installed toolchain, or override `BAZEL`/`BAZEL_TARGETS` when needed.
Set `RUN_TOOLCHAIN_TESTSUITES=1` to additionally run the focused DejaGNU
`gas/riscv/xim*` and `gcc.target/riscv/xim*.c` regression cases; this requires
`runtest` and the normal RISC-V testsuite prerequisites on the server.

This build intentionally selects GNU GCC/GAS.  The XIM work in this project
does not modify Clang's builtin tables or integrated assembler, so switching
the Bazel compiler back to Clang would require a separate LLVM XIM port or an
explicit, tested external-GNU-assembler flow.

The normal non-semihosting toolchain uses newlib/nano.specs from this build.
If `htif_nano.specs` and `libsemihost` are required, install the pinned
`libgloss-htif` output into the same prefix before building semihosting Bazel
targets.  This script deliberately does not download that external repository.
