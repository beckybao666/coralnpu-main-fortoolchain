#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# AMD VU9P CoralNPU 最小 UART 上板程序构建脚本
# ============================================================
#
# 本脚本的作用：
#   1. 调用 RISC-V 裸机 GCC，把 software/uart_smoke 下的 crt0.S 和 main.c
#      链接成从 0x10000000 启动的 ELF；
#   2. 用 objcopy 从 ELF 提取 raw binary；
#   3. 用 make_vmem.py 把 binary 转成 prim_rom_adv / $readmemh 可读取的 vmem；
#   4. 把生成结果固定放在 software/uart_smoke/build/ 下，供 Vivado 的
#      MemInitFile generic 加载。
#
# 运行位置：
#   可以从 amd_vu9p 根目录运行：
#     bash scripts/build_uart_smoke.sh
#   也可以从其他目录运行，因为脚本会根据自身路径推导工程根目录。
#
# 工具链要求：
#   - riscv32-unknown-elf-gcc
#   - riscv32-unknown-elf-objcopy
#   - riscv32-unknown-elf-objdump
#   - python3
#
# 可覆盖环境变量：
#   RISCV_PREFIX       默认 riscv32-unknown-elf-
#   RISCV_CC           默认 ${RISCV_PREFIX}gcc
#   RISCV_OBJCOPY      默认 ${RISCV_PREFIX}objcopy
#   RISCV_OBJDUMP      默认 ${RISCV_PREFIX}objdump
#   RISCV_MARCH        默认 rv32im_zicsr
#   RISCV_MABI         默认 ilp32
#   UART_SMOKE_BUILD_DIR 默认 software/uart_smoke/build
#
# Bash 语法说明：
#   set -e：任意命令失败就退出；
#   set -u：使用未定义变量就退出；
#   set -o pipefail：管道中任意一级失败都算失败。

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
project_root="$(cd "${script_dir}/.." && pwd)"

software_dir="${project_root}/software/uart_smoke"
build_dir="${UART_SMOKE_BUILD_DIR:-${software_dir}/build}"

crt0_file="${software_dir}/crt0.S"
main_file="${software_dir}/main.c"
linker_script="${software_dir}/linker.ld"
make_vmem_py="${software_dir}/make_vmem.py"

elf_file="${build_dir}/uart_smoke.elf"
bin_file="${build_dir}/uart_smoke.bin"
vmem_file="${build_dir}/uart_smoke.vmem"
map_file="${build_dir}/uart_smoke.map"
dis_file="${build_dir}/uart_smoke.dis"

riscv_prefix="${RISCV_PREFIX:-riscv32-unknown-elf-}"
cc="${RISCV_CC:-${riscv_prefix}gcc}"
objcopy="${RISCV_OBJCOPY:-${riscv_prefix}objcopy}"
objdump="${RISCV_OBJDUMP:-${riscv_prefix}objdump}"
march="${RISCV_MARCH:-rv32im_zicsr}"
mabi="${RISCV_MABI:-ilp32}"

require_file() {
  local path="$1"
  local purpose="$2"

  if [[ ! -f "${path}" ]]; then
    echo "ERROR: 缺少文件: ${path}" >&2
    echo "用途: ${purpose}" >&2
    exit 1
  fi
}

require_tool() {
  local tool="$1"
  local purpose="$2"

  if ! command -v "${tool}" >/dev/null 2>&1; then
    echo "ERROR: 找不到工具: ${tool}" >&2
    echo "用途: ${purpose}" >&2
    echo "可以通过 RISCV_PREFIX/RISCV_CC/RISCV_OBJCOPY/RISCV_OBJDUMP 指定工具链。" >&2
    exit 1
  fi
}

echo "============================================================"
echo "AMD VU9P CoralNPU UART smoke 软件构建"
echo "脚本目录      : ${script_dir}"
echo "工程根目录    : ${project_root}"
echo "软件目录      : ${software_dir}"
echo "输出目录      : ${build_dir}"
echo "CC            : ${cc}"
echo "OBJCOPY       : ${objcopy}"
echo "OBJDUMP       : ${objdump}"
echo "RISCV_MARCH   : ${march}"
echo "RISCV_MABI    : ${mabi}"
echo "============================================================"

require_file "${crt0_file}" "RISC-V 裸机启动文件"
require_file "${main_file}" "最小 UART 打印 C 程序"
require_file "${linker_script}" "ROM/DTCM 地址布局链接脚本"
require_file "${make_vmem_py}" "binary 到 vmem 的转换脚本"

require_tool "${cc}" "编译和链接 RISC-V 裸机程序"
require_tool "${objcopy}" "从 ELF 生成 raw binary"
require_tool "${objdump}" "生成反汇编文件，便于检查启动地址和指令"
require_tool "python3" "执行 make_vmem.py"

mkdir -p "${build_dir}"

# 编译参数说明：
#   -march/-mabi：指定 CoralNPU scalar core 使用的 RISC-V ISA 和 ABI；
#   -nostdlib/-nostartfiles：不链接系统启动文件和 libc；
#   -ffreestanding：告诉编译器这是裸机环境；
#   -fno-builtin：避免编译器把函数替换为 libc 内建调用；
#   -Wl,-T：把链接脚本传给链接器；
#   -Wl,--gc-sections：丢弃未使用函数和数据，控制 ROM 镜像大小。
cflags=(
  "-march=${march}"
  "-mabi=${mabi}"
  "-mcmodel=medany"
  "-ffreestanding"
  "-fno-builtin"
  "-fno-common"
  "-fdata-sections"
  "-ffunction-sections"
  "-Os"
  "-Wall"
  "-Wextra"
  "-I${software_dir}"
)

ldflags=(
  "-nostdlib"
  "-nostartfiles"
  "-static"
  "-Wl,-T,${linker_script}"
  "-Wl,-Map,${map_file}"
  "-Wl,--gc-sections"
)

"${cc}" "${cflags[@]}" "${crt0_file}" "${main_file}" "${ldflags[@]}" -o "${elf_file}"

"${objcopy}" -O binary "${elf_file}" "${bin_file}"
"${objdump}" -d -S "${elf_file}" > "${dis_file}"

python3 "${make_vmem_py}" \
  --input "${bin_file}" \
  --output "${vmem_file}" \
  --depth-words 8192 \
  --fill-word ffffffff

echo "============================================================"
echo "UART smoke 软件构建完成"
echo "ELF : ${elf_file}"
echo "BIN : ${bin_file}"
echo "VMEM: ${vmem_file}"
echo "MAP : ${map_file}"
echo "DIS : ${dis_file}"
echo "下一步 Vivado 收源时会把 VMEM 作为 MemInitFile 传给 chip_vu9p。"
echo "============================================================"
