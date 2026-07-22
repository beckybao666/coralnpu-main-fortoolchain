#!/usr/bin/env bash
set -euo pipefail

# ============================================================
# PHINE VU9P CoralNPU Chisel 子系统生成脚本
# ============================================================
#
# 这个脚本在 phine_vu9p/chisel_gen 这个独立 Bazel workspace 中运行，
# 完成五件事：
#   1. 同步 Chisel 生成所需的 Bazel 外部仓库；
#   2. 同步上板 Vivado 收源所需的第三方 RTL vendor 仓库；
#   3. 把 Bazel 展开的 vendor RTL 固定复制到 phine_vu9p/rtl/vendor；
#   4. 生成 CoralNPUChiselSubsystem.sv；
#   5. 把生成结果复制到 phine_vu9p/rtl/generated。
#
# 迁移原则：
#   - 不写死任何机器相关绝对路径；
#   - 所有工程路径都从本脚本所在位置推导；
#   - Bazel output_user_root、repository_cache、distdir 默认放在
#     phine_vu9p 内部，便于整目录迁移；
#   - 如果新服务器无外网，需要提前把所有 Bazel 下载归档放入
#     chisel_gen/bazel-distdir，或准备好 repository_cache/output_user_root。
#
# 可覆盖环境变量：
#   BAZEL_BIN              默认 bazel
#   BAZEL_OUTPUT_USER_ROOT 默认 phine_vu9p/.bazel_output_user_root
#   BAZEL_DISTDIR          默认 phine_vu9p/chisel_gen/bazel-distdir
#   BAZEL_REPOSITORY_CACHE 默认 phine_vu9p/chisel_gen/bazel-repository-cache
#   BAZEL_FETCH_MODE       online 或 nofetch，默认 online
#   BAZEL_EXTRA_ARGS       额外传给 bazel sync/build 的参数

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PHINE_VU9P_DIR="$(cd "${SCRIPT_DIR}/../.." && pwd)"

CHISEL_DIR="${PHINE_VU9P_DIR}/chisel_gen"
GENERATED_DIR="${PHINE_VU9P_DIR}/rtl/generated"
VENDOR_DIR="${PHINE_VU9P_DIR}/rtl/vendor"

OPENTITAN_VENDOR_DIR="${VENDOR_DIR}/opentitan"
ISPYOCTO_VENDOR_DIR="${VENDOR_DIR}/ispyocto"
COMMON_CELLS_VENDOR_DIR="${VENDOR_DIR}/common_cells"
CVFPU_VENDOR_DIR="${VENDOR_DIR}/cvfpu"
FPU_DIV_SQRT_VENDOR_DIR="${VENDOR_DIR}/fpu_div_sqrt_mvp"

BAZEL_BIN="${BAZEL_BIN:-bazel}"
BAZEL_OUTPUT_USER_ROOT="${BAZEL_OUTPUT_USER_ROOT:-${PHINE_VU9P_DIR}/.bazel_output_user_root}"
BAZEL_DISTDIR="${BAZEL_DISTDIR:-${CHISEL_DIR}/bazel-distdir}"
BAZEL_REPOSITORY_CACHE="${BAZEL_REPOSITORY_CACHE:-${CHISEL_DIR}/bazel-repository-cache}"
BAZEL_FETCH_MODE="${BAZEL_FETCH_MODE:-online}"
OFFLINE_EXTERNAL_DIR="${OFFLINE_EXTERNAL_DIR:-${CHISEL_DIR}/offline_external}"
BAZEL_AUTO_OFFLINE_OVERRIDES="${BAZEL_AUTO_OFFLINE_OVERRIDES:-1}"
BAZEL_EXTRA_ARGS="${BAZEL_EXTRA_ARGS:-}"
read -r -a BAZEL_EXTRA_ARGS_ARRAY <<< "${BAZEL_EXTRA_ARGS}"

AUTO_OFFLINE_REPOS=(
  rules_java
  rules_cc
  bazel_features
  bazel_skylib
  com_google_protobuf
  rules_proto
  io_bazel_rules_scala
  llvm_firtool
  chipsalliance_rocket_chip
  chipsalliance_diplomacy
  common_cells
  fpu_div_sqrt_mvp
  RVVI
  lowrisc_opentitan_gh
  ispyocto
  rules_python
  rules_python_internal
  pythons_hub
  rules_pkg
  com_google_absl
  remote_java_tools
  remotejdk11_linux
  remotejdk17_linux
  remotejdk21_linux
  cc_compatibility_proxy
  bazel_features_version
  bazel_features_globals
)

if [ "${BAZEL_AUTO_OFFLINE_OVERRIDES}" = "1" ] && [ -d "${OFFLINE_EXTERNAL_DIR}" ]; then
  for repo_name in "${AUTO_OFFLINE_REPOS[@]}"; do
    if [ -d "${OFFLINE_EXTERNAL_DIR}/${repo_name}" ]; then
      BAZEL_EXTRA_ARGS_ARRAY+=("--override_repository=${repo_name}=${OFFLINE_EXTERNAL_DIR}/${repo_name}")
    fi
  done
fi

require_file() {
  local path="$1"
  local purpose="$2"

  if [ ! -f "${path}" ]; then
    echo "ERROR: 缺少文件: ${path}" >&2
    echo "用途: ${purpose}" >&2
    exit 1
  fi
}

require_dir() {
  local path="$1"
  local purpose="$2"

  if [ ! -d "${path}" ]; then
    echo "ERROR: 缺少目录: ${path}" >&2
    echo "用途: ${purpose}" >&2
    exit 1
  fi
}

if ! command -v "${BAZEL_BIN}" >/dev/null 2>&1; then
  echo "ERROR: 当前 Linux 服务器找不到 Bazel 命令: ${BAZEL_BIN}" >&2
  echo "请先安装 Bazel，或通过 BAZEL_BIN 指定 Bazel 可执行文件。" >&2
  exit 1
fi

require_file "${CHISEL_DIR}/WORKSPACE" "Bazel workspace 入口"
require_file "${CHISEL_DIR}/rules/chisel_repos_minimal.bzl" "Chisel 外部仓库定义"
require_file "${CHISEL_DIR}/utils/get_workspace_status.sh" "Bazel workspace status 脚本"

chmod +x "${CHISEL_DIR}/utils/get_workspace_status.sh"

mkdir -p "${GENERATED_DIR}"
mkdir -p "${VENDOR_DIR}"
mkdir -p "${BAZEL_OUTPUT_USER_ROOT}"
mkdir -p "${BAZEL_DISTDIR}"
mkdir -p "${BAZEL_REPOSITORY_CACHE}"

case "${BAZEL_FETCH_MODE}" in
  online)
    ;;
  nofetch)
    ;;
  *)
    echo "ERROR: BAZEL_FETCH_MODE 只能是 online 或 nofetch，当前值: ${BAZEL_FETCH_MODE}" >&2
    exit 1
    ;;
esac

bazel_base_cmd() {
  "${BAZEL_BIN}" \
    --output_user_root="${BAZEL_OUTPUT_USER_ROOT}" \
    "$@"
}

bazel_cmd() {
  bazel_base_cmd \
    "$@" \
    --distdir="${BAZEL_DISTDIR}" \
    --repository_cache="${BAZEL_REPOSITORY_CACHE}" \
    "${BAZEL_EXTRA_ARGS_ARRAY[@]}"
}

cd "${CHISEL_DIR}"

echo "============================================================"
echo "PHINE VU9P CoralNPU Chisel subsystem generation"
echo "Project root           : ${PHINE_VU9P_DIR}"
echo "Chisel workspace       : ${CHISEL_DIR}"
echo "Generated RTL dir      : ${GENERATED_DIR}"
echo "Vendor RTL dir         : ${VENDOR_DIR}"
echo "Bazel command          : ${BAZEL_BIN}"
echo "Bazel output_user_root : ${BAZEL_OUTPUT_USER_ROOT}"
echo "Bazel distdir          : ${BAZEL_DISTDIR}"
echo "Bazel repository_cache : ${BAZEL_REPOSITORY_CACHE}"
echo "Bazel fetch mode       : ${BAZEL_FETCH_MODE}"
echo "Bazel offline external : ${OFFLINE_EXTERNAL_DIR}"
echo "Bazel auto overrides   : ${BAZEL_AUTO_OFFLINE_OVERRIDES}"
echo "Bazel extra arg count  : ${#BAZEL_EXTRA_ARGS_ARRAY[@]}"
echo "============================================================"

BAZEL_OUTPUT_BASE="$(bazel_base_cmd info output_base)"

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

  echo "ERROR: Bazel 同步后仍找不到外部仓库: ${repo_name}" >&2
  echo "检查过的位置:" >&2
  echo "  - ${BAZEL_OUTPUT_BASE}/external/${repo_name}" >&2
  echo "  - ${CHISEL_DIR}/bazel-*/external/${repo_name}" >&2
  exit 1
}

require_vendor_content() {
  local repo_name="$1"
  local repo_dir="$2"

  case "${repo_name}" in
    lowrisc_opentitan_gh)
      require_dir "${repo_dir}/hw/ip/prim/rtl" "OpenTitan prim RTL"
      ;;
    ispyocto)
      if [ ! -d "${repo_dir}/ispyocto/rtl/ispyocto" ] && [ ! -d "${repo_dir}/rtl/ispyocto" ]; then
        echo "ERROR: ISPYocto vendor 内容不完整，缺少 ispyocto/rtl/ispyocto 或 rtl/ispyocto。" >&2
        echo "当前目录: ${repo_dir}" >&2
        exit 1
      fi
      ;;
    common_cells)
      require_dir "${repo_dir}/include" "common_cells include"
      require_dir "${repo_dir}/src" "common_cells src"
      ;;
    cvfpu)
      require_file "${repo_dir}/src/fpnew_pkg.sv" "cvfpu package"
      require_file "${repo_dir}/src/fpnew_top.sv" "cvfpu top"
      require_file "${repo_dir}/src/fpnew_divsqrt_th_64_multi.sv" "cvfpu THMULTI div/sqrt"
      require_file "${repo_dir}/vendor/openc910/C910_RTL_FACTORY/gen_rtl/vfdsu/rtl/ct_vfdsu_ctrl.v" "cvfpu C910 divider"
      require_file "${repo_dir}/vendor/openc910/C910_RTL_FACTORY/gen_rtl/vfdsu/rtl/ct_vfdsu_top.v" "cvfpu C910 divider top"
      ;;
    fpu_div_sqrt_mvp)
      require_file "${repo_dir}/hdl/div_sqrt_top_mvp.sv" "fpu_div_sqrt_mvp top"
      ;;
    *)
      echo "ERROR: 未知 vendor 仓库: ${repo_name}" >&2
      exit 1
      ;;
  esac
}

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
      echo "ERROR: vendor 目标目录不在 ${VENDOR_DIR} 下，拒绝同步: ${target_dir}" >&2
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
  echo "  工程落位目录: ${target_dir}"
}

bazel_sync_repo() {
  local repo_name="$1"
  echo "  sync ${repo_name}"
  bazel_cmd sync --only="${repo_name}"
}

echo "[1/5] 同步 Chisel 生成所需外部仓库"
if [ "${BAZEL_FETCH_MODE}" = "online" ]; then
  bazel_sync_repo rules_java
  bazel_sync_repo rules_cc
  bazel_sync_repo bazel_features
  bazel_sync_repo bazel_skylib
  bazel_sync_repo com_google_protobuf
  bazel_sync_repo rules_proto
  bazel_sync_repo io_bazel_rules_scala
  bazel_sync_repo llvm_firtool
  bazel_sync_repo chipsalliance_rocket_chip
  bazel_sync_repo chipsalliance_diplomacy
  bazel_sync_repo common_cells
  bazel_sync_repo cvfpu
  bazel_sync_repo fpu_div_sqrt_mvp
  bazel_sync_repo RVVI
else
  echo "  BAZEL_FETCH_MODE=nofetch: 跳过 bazel sync，要求外部仓库已经存在于 Bazel output_base。"
fi

echo "[2/5] 同步上板 RTL vendor 外部仓库"
if [ "${BAZEL_FETCH_MODE}" = "online" ]; then
  bazel_sync_repo lowrisc_opentitan_gh
  bazel_sync_repo ispyocto
else
  echo "  BAZEL_FETCH_MODE=nofetch: 跳过 vendor 仓库同步。"
fi

echo "[3/5] 将 Bazel vendor 固定落位到 rtl/vendor"
sync_vendor_to_rtl "common_cells" "${COMMON_CELLS_VENDOR_DIR}" "common_cells Chisel 外部 RTL 资源"
sync_vendor_to_rtl "cvfpu" "${CVFPU_VENDOR_DIR}" "cvfpu Chisel 外部 RTL 资源"
sync_vendor_to_rtl "fpu_div_sqrt_mvp" "${FPU_DIV_SQRT_VENDOR_DIR}" "fpu_div_sqrt_mvp Chisel 外部 RTL 资源"
sync_vendor_to_rtl "lowrisc_opentitan_gh" "${OPENTITAN_VENDOR_DIR}" "OpenTitan vendor RTL"
sync_vendor_to_rtl "ispyocto" "${ISPYOCTO_VENDOR_DIR}" "ISPYocto vendor RTL"

echo "[4/5] 生成 CoralNPUChiselSubsystem.sv"
if [ "${BAZEL_FETCH_MODE}" = "nofetch" ]; then
  bazel_cmd build --nofetch //fpga/ip/coralnpu_chisel_subsystem_default:coralnpu_chisel_subsystem_default_verilog
else
  bazel_cmd build //fpga/ip/coralnpu_chisel_subsystem_default:coralnpu_chisel_subsystem_default_verilog
fi

echo "[5/5] 复制生成结果到 rtl/generated"
require_file \
  "${CHISEL_DIR}/bazel-bin/fpga/ip/coralnpu_chisel_subsystem_default/CoralNPUChiselSubsystem.sv" \
  "Bazel 生成的 CoralNPUChiselSubsystem.sv"

cp -f \
  "${CHISEL_DIR}/bazel-bin/fpga/ip/coralnpu_chisel_subsystem_default/CoralNPUChiselSubsystem.sv" \
  "${GENERATED_DIR}/CoralNPUChiselSubsystem.sv"

echo "============================================================"
echo "完成: ${GENERATED_DIR}/CoralNPUChiselSubsystem.sv"
echo "完成: ${COMMON_CELLS_VENDOR_DIR}"
echo "完成: ${CVFPU_VENDOR_DIR}"
echo "完成: ${FPU_DIV_SQRT_VENDOR_DIR}"
echo "完成: ${OPENTITAN_VENDOR_DIR}"
echo "完成: ${ISPYOCTO_VENDOR_DIR}"
echo "============================================================"
