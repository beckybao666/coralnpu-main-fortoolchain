#!/usr/bin/env bash

# 这个脚本在 Linux 服务器上执行，不在当前 Windows 主机上执行。
# 目的：
#   1. 进入 amd_vu9p/chisel_gen 这个独立 Bazel 子工作区；
#   2. 让 Bazel 下载外部 vendor 仓库，包括 OpenTitan 和 ISPYocto；
#   3. 把 Bazel 下载并打补丁后的 vendor RTL 固定同步到 amd_vu9p/rtl/vendor/；
#   4. 编译 Chisel/Scala，生成 CoralNPUChiselSubsystem.sv；
#   5. 把生成结果复制到 amd_vu9p/rtl/generated/，供后续 Vivado 工程引用。

set -euo pipefail

# BASH_SOURCE[0] 是当前脚本路径。
# dirname 取脚本所在目录，即 amd_vu9p/scripts。
# 再向上一层就是 amd_vu9p 根目录。
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AMD_VU9P_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

# chisel_gen 是专门用于 Bazel/Chisel 生成的子工作区。
# rtl/generated 是生成后的 SystemVerilog 输出目录。
# rtl/vendor 是 Vivado 上板工程实际消费 vendor RTL 的固定目录。
CHISEL_DIR="${AMD_VU9P_DIR}/chisel_gen"
GENERATED_DIR="${AMD_VU9P_DIR}/rtl/generated"
VENDOR_DIR="${AMD_VU9P_DIR}/rtl/vendor"
OPENTITAN_VENDOR_DIR="${VENDOR_DIR}/opentitan"
ISPYOCTO_VENDOR_DIR="${VENDOR_DIR}/ispyocto"
COMMON_CELLS_VENDOR_DIR="${VENDOR_DIR}/common_cells"
CVFPU_VENDOR_DIR="${VENDOR_DIR}/cvfpu"
FPU_DIV_SQRT_VENDOR_DIR="${VENDOR_DIR}/fpu_div_sqrt_mvp"

if ! command -v bazel >/dev/null 2>&1; then
  echo "错误：当前 Linux 服务器找不到 bazel 命令。"
  echo "请先安装 Bazel，或把 bazel 所在目录加入 PATH。"
  exit 1
fi

if [ ! -f "${CHISEL_DIR}/WORKSPACE" ]; then
  echo "错误：没有找到 ${CHISEL_DIR}/WORKSPACE。"
  echo "请确认整个 amd_vu9p 目录已经完整复制到 Linux 服务器。"
  exit 1
fi

WORKSPACE_STATUS_SCRIPT="${CHISEL_DIR}/utils/get_workspace_status.sh"
if [ ! -f "${WORKSPACE_STATUS_SCRIPT}" ]; then
  echo "错误：没有找到 Bazel workspace status 脚本：${WORKSPACE_STATUS_SCRIPT}"
  echo "该脚本由 chisel_gen/.bazelrc 通过 --workspace_status_command 调用。"
  exit 1
fi

# Windows 复制到 Linux 后，shell 脚本的可执行位可能丢失。
# 这里主动 chmod，保证后续 bazel build 调用 workspace_status_command 时不会
# 因 Permission denied 停在生成前。
chmod +x "${WORKSPACE_STATUS_SCRIPT}"

cd "${CHISEL_DIR}"

# Bazel 的 http_archive 外部仓库展开目录由 Bazel output_base 管理，
# 不能可靠地直接指定为工程内的 rtl/vendor/opentitan 或 rtl/vendor/ispyocto。
# 因此这里采用工程上更可控的路线：
#   1. bazel sync 负责下载、校验 sha256、strip_prefix、打 patch；
#   2. 本脚本立刻把已经处理好的外部仓库内容复制到 rtl/vendor/；
#   3. Vivado 后续只从 rtl/vendor/ 收源，不再依赖 bazel-* 符号链接或 output_base。
BAZEL_OUTPUT_BASE="$(bazel info output_base)"

# find_bazel_external_repo <repo_name>
# 用途：
#   根据 Bazel 外部仓库名找到实际展开后的源码目录。
# 语法说明：
#   local 定义函数内部变量，避免污染脚本外层变量。
#   "$@" / "$1" 是 shell 函数的位置参数。
#   [ -d "$path" ] 判断路径是否为目录，且会跟随符号链接。
#   printf 比 echo 更适合输出可被命令替换捕获的纯文本。
find_bazel_external_repo() {
  local repo_name="$1"
  local candidate
  local bazel_link

  candidate="${BAZEL_OUTPUT_BASE}/external/${repo_name}"
  if [ -d "${candidate}" ]; then
    (
      cd "${candidate}"
      pwd -P
    )
    return 0
  fi

  # Bazel 通常会在工作区旁边创建 bazel-<workspace_name> 符号链接。
  # 不同机器上的 workspace 名称可能不同，所以这里不写死具体链接名。
  for bazel_link in "${CHISEL_DIR}"/bazel-*; do
    candidate="${bazel_link}/external/${repo_name}"
    if [ -d "${candidate}" ]; then
      (
        cd "${candidate}"
        pwd -P
      )
      return 0
    fi
  done

  echo "错误：Bazel 已同步后仍找不到外部仓库 ${repo_name}。" >&2
  echo "检查过的典型位置：" >&2
  echo "  - ${BAZEL_OUTPUT_BASE}/external/${repo_name}" >&2
  echo "  - ${CHISEL_DIR}/bazel-*/external/${repo_name}" >&2
  exit 1
}

# require_vendor_content <repo_name> <repo_dir>
# 用途：
#   防止把空目录、下载失败目录或仓库名写错后的目录同步到 rtl/vendor。
require_vendor_content() {
  local repo_name="$1"
  local repo_dir="$2"

  case "${repo_name}" in
    lowrisc_opentitan_gh)
      if [ ! -d "${repo_dir}/hw/ip/prim/rtl" ]; then
        echo "错误：OpenTitan vendor 内容不完整，缺少 hw/ip/prim/rtl。" >&2
        echo "当前目录：${repo_dir}" >&2
        exit 1
      fi
      ;;
    ispyocto)
      if [ ! -d "${repo_dir}/ispyocto/rtl/ispyocto" ] && [ ! -d "${repo_dir}/rtl/ispyocto" ]; then
        echo "错误：ISPYocto vendor 内容不完整，缺少 ispyocto/rtl/ispyocto 或 rtl/ispyocto。" >&2
        echo "当前目录：${repo_dir}" >&2
        exit 1
      fi
      ;;
    common_cells)
      if [ ! -d "${repo_dir}/include" ] || [ ! -d "${repo_dir}/src" ]; then
        echo "错误：common_cells vendor 内容不完整，缺少 include 或 src。" >&2
        echo "当前目录：${repo_dir}" >&2
        exit 1
      fi
      ;;
    cvfpu)
      if [ ! -f "${repo_dir}/src/fpnew_pkg.sv" ]; then
        echo "错误：cvfpu vendor 内容不完整，缺少 src/fpnew_pkg.sv。" >&2
        echo "当前目录：${repo_dir}" >&2
        exit 1
      fi
      ;;
    fpu_div_sqrt_mvp)
      if [ ! -f "${repo_dir}/hdl/div_sqrt_top_mvp.sv" ]; then
        echo "错误：fpu_div_sqrt_mvp vendor 内容不完整，缺少 hdl/div_sqrt_top_mvp.sv。" >&2
        echo "当前目录：${repo_dir}" >&2
        exit 1
      fi
      ;;
    *)
      echo "错误：未知 vendor 仓库 ${repo_name}。" >&2
      exit 1
      ;;
  esac
}

# sync_vendor_to_rtl <repo_name> <target_dir> <display_name>
# 用途：
#   把 Bazel 已下载、已展开、已打补丁的 vendor 仓库复制到 rtl/vendor 下。
# 语法说明：
#   case ... esac 用来做安全边界检查，确保后续 rm -rf 只作用于 rtl/vendor 的子目录。
#   cp -a "${src}/." "${tmp}/" 表示复制目录内容本身，而不是再套一层源目录名。
sync_vendor_to_rtl() {
  local repo_name="$1"
  local target_dir="$2"
  local display_name="$3"
  local source_dir
  local temp_dir

  source_dir="$(find_bazel_external_repo "${repo_name}")"
  require_vendor_content "${repo_name}" "${source_dir}"

  case "${target_dir}" in
    "${VENDOR_DIR}/"*) ;;
    *)
      echo "错误：vendor 目标目录不在 ${VENDOR_DIR} 下，拒绝同步：${target_dir}" >&2
      exit 1
      ;;
  esac

  temp_dir="${target_dir}.tmp"
  rm -rf "${temp_dir}"
  mkdir -p "${temp_dir}"
  cp -a "${source_dir}/." "${temp_dir}/"

  rm -rf "${target_dir}"
  mv "${temp_dir}" "${target_dir}"

  echo "已同步 ${display_name}:"
  echo "  Bazel 源目录 : ${source_dir}"
  echo "  工程落位目录 : ${target_dir}"
}

echo "[1/5] 同步 Chisel 生成所需外部仓库"
bazel sync --only=rules_java
bazel sync --only=rules_cc
bazel sync --only=bazel_features
bazel sync --only=bazel_skylib
bazel sync --only=com_google_protobuf
bazel sync --only=rules_proto
bazel sync --only=io_bazel_rules_scala
bazel sync --only=llvm_firtool
bazel sync --only=chipsalliance_rocket_chip
bazel sync --only=chipsalliance_diplomacy
bazel sync --only=common_cells
bazel sync --only=cvfpu
bazel sync --only=fpu_div_sqrt_mvp
bazel sync --only=RVVI

echo "[2/5] 同步上板 RTL vendor 外部仓库"
bazel sync --only=lowrisc_opentitan_gh
bazel sync --only=ispyocto

echo "[3/5] 将 Bazel vendor 固定落位到 rtl/vendor"
mkdir -p "${VENDOR_DIR}"
sync_vendor_to_rtl "common_cells" "${COMMON_CELLS_VENDOR_DIR}" "common_cells Chisel 外部 RTL 资源"
sync_vendor_to_rtl "cvfpu" "${CVFPU_VENDOR_DIR}" "cvfpu Chisel 外部 RTL 资源"
sync_vendor_to_rtl "fpu_div_sqrt_mvp" "${FPU_DIV_SQRT_VENDOR_DIR}" "fpu_div_sqrt_mvp Chisel 外部 RTL 资源"
sync_vendor_to_rtl "lowrisc_opentitan_gh" "${OPENTITAN_VENDOR_DIR}" "OpenTitan vendor RTL"
sync_vendor_to_rtl "ispyocto" "${ISPYOCTO_VENDOR_DIR}" "ISPYocto vendor RTL"

echo "[4/5] 生成 CoralNPUChiselSubsystem.sv"
bazel build //fpga/ip/coralnpu_chisel_subsystem_default:coralnpu_chisel_subsystem_default_verilog

echo "[5/5] 复制生成结果到 rtl/generated"
mkdir -p "${GENERATED_DIR}"
cp -f \
  "${CHISEL_DIR}/bazel-bin/fpga/ip/coralnpu_chisel_subsystem_default/CoralNPUChiselSubsystem.sv" \
  "${GENERATED_DIR}/CoralNPUChiselSubsystem.sv"

echo "完成：${GENERATED_DIR}/CoralNPUChiselSubsystem.sv"
echo "完成：${COMMON_CELLS_VENDOR_DIR}"
echo "完成：${CVFPU_VENDOR_DIR}"
echo "完成：${FPU_DIV_SQRT_VENDOR_DIR}"
echo "完成：${OPENTITAN_VENDOR_DIR}"
echo "完成：${ISPYOCTO_VENDOR_DIR}"
