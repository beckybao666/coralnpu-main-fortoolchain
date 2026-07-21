# Local CoralNPU XIM toolchain

Bazel resolves `@toolchain_coralnpu_v2` from `toolchain/local/xim`.  The
directory is intentionally local: the workspace must never silently download
the official prebuilt toolchain, because that package does not contain XIM.

On the Linux build server, run:

```sh
sh toolchain/build_scripts/coralnpu_v2_toolchain_build.sh
```

The script builds the modified GNU sources under
`riscv-gnu-toolchain.zip/riscv-gnu-toolchain` and installs them directly into
`toolchain/local/xim`.  Before running Bazel, these files must exist:

```text
toolchain/local/xim/bin/riscv32-unknown-elf-gcc
toolchain/local/xim/bin/riscv32-unknown-elf-g++
toolchain/local/xim/bin/riscv32-unknown-elf-as
toolchain/local/xim/bin/riscv32-unknown-elf-objdump
```

The canonical target is:

```text
-march=rv32imf_zve32f_zicsr_zifencei_zbb_xim -mabi=ilp32
```

The checked-in `.gitkeep` only keeps the repository path valid before the
server build.  It is not a usable toolchain artifact.

After building, run the one-command server smoke:

```sh
sh toolchain/build_scripts/xim_server_regression.sh
```

The Bazel C/C++ toolchain is GNU GCC/GAS.  Merely adding `_xim` to Clang flags
would not work: Clang's integrated assembler and builtin tables have not been
extended with XIM.
