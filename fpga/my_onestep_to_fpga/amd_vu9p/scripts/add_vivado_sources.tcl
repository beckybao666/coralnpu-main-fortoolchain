# ============================================================
# AMD VU9P CoralNPU Vivado 收源脚本
# ============================================================
#
# 本脚本的作用相当于把原工程中 FuseSoC 递归解析 .core 文件后的结果，
# 用显式 Vivado Tcl 方式加入到当前 Vivado project。
#
# 原工程的收源路线是：
#   fpga/BUILD
#     -> fusesoc_build
#       -> chip_nexus.core
#         -> coralnpu_soc.core
#           -> OpenTitan / ISPYocto / i2c_master / Chisel subsystem
#
# 当前 amd_vu9p 工程不直接复用这条完整 FuseSoC 工程生成链路，因此本脚本
# 手工完成同等职责：
#   1. 找到 amd_vu9p 工程根目录；
#   2. 找到 Linux/Bazel 生成的 CoralNPUChiselSubsystem.sv；
#   3. 找到已经由 Bazel 同步落位到 rtl/vendor/ 的 vendor RTL 仓库；
#   4. 按包、vendor、IP、SoC、板级顶层的顺序加入 Vivado sources；
#   5. 加入 vu9p.xdc；
#   6. 设置 SystemVerilog 宏、include 路径和综合顶层 chip_vu9p。
#
# 使用方式：
#   先打开或创建 Vivado 工程，然后在 Vivado Tcl Console 中执行：
#     source scripts/add_vivado_sources.tcl
#
# 注意：
#   本脚本不生成 Chisel，也不下载 vendor。运行本脚本前，应先在 Linux 上执行：
#     ./scripts/linux_generate_chisel_subsystem.sh
#
# 这样做的原因：
#   - Chisel 生成和 vendor 下载由 Bazel 管理；
#   - Bazel 下载后的 vendor RTL 会由 linux_generate_chisel_subsystem.sh 固定同步到 rtl/vendor/；
#   - Vivado 收源只消费已经存在的 RTL 文件；
#   - 两段流程边界清楚，后续移植到其他 VU9P 板卡时更容易定位问题。

# ------------------------------------------------------------
# 1. 路径推导
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - [info script] 返回当前正在 source 的 Tcl 文件路径。
# - file dirname 取文件所在目录。
# - file join 用平台无关的方式拼接路径。
# - file normalize 把路径整理成 Vivado 更容易处理的规范形式。
#
# 这里不能写死 Windows 或 Linux 绝对路径。整个 amd_vu9p 目录复制到 Linux
# 服务器后，脚本仍应从自身位置推导工程根目录。
set script_dir   [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ".."]]

set rtl_dir         [file join $project_root "rtl"]
set generated_dir   [file join $rtl_dir "generated"]
set vendor_dir      [file join $rtl_dir "vendor"]
set constraints_dir [file join $project_root "constraints"]
set chisel_dir      [file join $project_root "chisel_gen"]

puts "============================================================"
puts "AMD VU9P CoralNPU Vivado 收源"
puts "脚本目录       : $script_dir"
puts "工程根目录     : $project_root"
puts "RTL 目录       : $rtl_dir"
puts "vendor 目录    : $vendor_dir"
puts "Chisel/Bazel目录: $chisel_dir"
puts "============================================================"

# ------------------------------------------------------------
# 2. Vivado 工程状态检查
# ------------------------------------------------------------
#
# current_project 是 Vivado 命令，只在 Vivado Tcl 环境中存在。
# 如果用户直接用普通 tclsh 执行本脚本，这一步会报错。
if {[catch {current_project} vivado_project]} {
  error "没有检测到已打开的 Vivado project。请先创建/打开工程，再 source 本脚本。"
}

set sources_1 [get_filesets sources_1]
set constrs_1 [get_filesets constrs_1]

# ------------------------------------------------------------
# 3. 通用辅助过程
# ------------------------------------------------------------
#
# proc 是 Tcl 的函数定义语法：
#   proc 过程名 {参数列表} {过程体}
#
# error 会让脚本停止，并把错误信息打印到 Vivado Tcl Console。
proc amd_vu9p_fail {message} {
  error "AMD_VU9P_SOURCE_ERROR: $message"
}

proc amd_vu9p_require_file {path purpose} {
  set normalized [file normalize $path]
  if {![file exists $normalized]} {
    amd_vu9p_fail "缺少文件：$normalized\n用途：$purpose"
  }
  return $normalized
}

proc amd_vu9p_require_dir {path purpose} {
  set normalized [file normalize $path]
  if {![file isdirectory $normalized]} {
    amd_vu9p_fail "缺少目录：$normalized\n用途：$purpose"
  }
  return $normalized
}

proc amd_vu9p_append_unique {var_name value} {
  upvar 1 $var_name values
  if {[lsearch -exact $values $value] < 0} {
    lappend values $value
  }
}

proc amd_vu9p_add_include_dirs {dir_list} {
  set existing [get_property include_dirs [get_filesets sources_1]]
  foreach dir $dir_list {
    set normalized [file normalize $dir]
    if {[file isdirectory $normalized]} {
      amd_vu9p_append_unique existing $normalized
      puts "加入 include 目录: $normalized"
    }
  }
  set_property include_dirs $existing [get_filesets sources_1]
}

proc amd_vu9p_add_defines {define_list} {
  set existing [get_property verilog_define [get_filesets sources_1]]
  foreach define $define_list {
    amd_vu9p_append_unique existing $define
  }
  set_property verilog_define $existing [get_filesets sources_1]
  puts "设置 Verilog/SystemVerilog 宏: $existing"
}

proc amd_vu9p_file_type_from_extension {path} {
  set ext [string tolower [file extension $path]]
  if {$ext eq ".sv" || $ext eq ".v"} {
    return "SystemVerilog"
  }
  if {$ext eq ".svh" || $ext eq ".vh"} {
    return "Verilog Header"
  }
  return ""
}

proc amd_vu9p_add_hdl_file {path purpose} {
  set normalized [amd_vu9p_require_file $path $purpose]

  # get_files -quiet 用来检查该文件是否已经在工程里。
  # 重复 source 本脚本时，不重复加入同一个源文件。
  if {[llength [get_files -quiet $normalized]] == 0} {
    add_files -norecurse -fileset sources_1 $normalized
    puts "加入 RTL: $normalized"
  } else {
    puts "已存在，跳过重复加入: $normalized"
  }

  set file_type [amd_vu9p_file_type_from_extension $normalized]
  if {$file_type ne ""} {
    set objs [get_files -quiet $normalized]
    if {[llength $objs] > 0} {
      set_property file_type $file_type $objs
    }
  }
}

proc amd_vu9p_add_hdl_files {file_list purpose} {
  foreach path $file_list {
    amd_vu9p_add_hdl_file $path $purpose
  }
}

proc amd_vu9p_sorted_glob {dir pattern_list} {
  set results {}
  if {![file isdirectory $dir]} {
    return $results
  }
  foreach pattern $pattern_list {
    foreach path [glob -nocomplain -types f -directory $dir $pattern] {
      amd_vu9p_append_unique results [file normalize $path]
    }
  }
  return [lsort -dictionary $results]
}

proc amd_vu9p_sorted_recursive_glob {dir pattern_list} {
  set results {}
  if {![file isdirectory $dir]} {
    return $results
  }

  foreach pattern $pattern_list {
    foreach path [glob -nocomplain -types f -directory $dir $pattern] {
      amd_vu9p_append_unique results [file normalize $path]
    }
  }

  foreach child_dir [glob -nocomplain -types d -directory $dir *] {
    foreach path [amd_vu9p_sorted_recursive_glob $child_dir $pattern_list] {
      amd_vu9p_append_unique results $path
    }
  }

  return [lsort -dictionary $results]
}

proc amd_vu9p_add_sv_dir_pkg_first {dir purpose} {
  set package_files {}
  set normal_files  {}

  foreach path [amd_vu9p_sorted_glob $dir [list "*.sv" "*.v"]] {
    set tail [file tail $path]
    if {[string match "*_pkg.sv" $tail] || [string match "*pkg.sv" $tail]} {
      amd_vu9p_append_unique package_files $path
    } else {
      amd_vu9p_append_unique normal_files $path
    }
  }

  amd_vu9p_add_hdl_files [lsort -dictionary $package_files] "$purpose 的 package 文件"
  amd_vu9p_add_hdl_files [lsort -dictionary $normal_files]  "$purpose 的 RTL 文件"
}

proc amd_vu9p_repo_candidate_valid {candidate repo_name} {
  if {$repo_name eq "lowrisc_opentitan_gh"} {
    return [file isdirectory [file join $candidate "hw" "ip" "prim" "rtl"]]
  }

  if {$repo_name eq "ispyocto"} {
    if {[file isdirectory [file join $candidate "ispyocto" "rtl" "ispyocto"]]} {
      return 1
    }
    if {[file isdirectory [file join $candidate "rtl" "ispyocto"]]} {
      return 1
    }
    return 0
  }

  if {$repo_name eq "common_cells"} {
    return [expr {[file isdirectory [file join $candidate "include"]] && [file isdirectory [file join $candidate "src"]]}]
  }

  if {$repo_name eq "cvfpu"} {
    return [file exists [file join $candidate "src" "fpnew_pkg.sv"]]
  }

  if {$repo_name eq "fpu_div_sqrt_mvp"} {
    return [file exists [file join $candidate "hdl" "div_sqrt_top_mvp.sv"]]
  }

  return [file isdirectory $candidate]
}

proc amd_vu9p_require_vendor_repo {candidate repo_name purpose} {
  set normalized [file normalize $candidate]

  if {[file isdirectory $normalized] && [amd_vu9p_repo_candidate_valid $normalized $repo_name]} {
    puts "找到 $purpose: $normalized"
    return $normalized
  }

  set message "没有找到可用的 $purpose。\n"
  append message "期望目录：$normalized\n"
  append message "本工程约定 Vivado 只从 rtl/vendor/ 消费 vendor RTL，"
  append message "不直接从 chisel_gen/bazel-*/external/ 收源。\n"
  append message "请先在 Linux 上运行 ./scripts/linux_generate_chisel_subsystem.sh，"
  append message "该脚本会让 Bazel 下载 vendor，并同步到 rtl/vendor/ 下的对应子目录。"
  amd_vu9p_fail $message
}

proc amd_vu9p_add_xdc {path} {
  set normalized [amd_vu9p_require_file $path "VU9P 板级 XDC 约束"]
  if {[llength [get_files -quiet $normalized]] == 0} {
    add_files -norecurse -fileset constrs_1 $normalized
    puts "加入 XDC: $normalized"
  } else {
    puts "XDC 已存在，跳过重复加入: $normalized"
  }
}

proc amd_vu9p_set_generic {generic_name generic_value} {
  set fileset [get_filesets sources_1]
  set old_generics [get_property generic $fileset]
  set new_generics [list]

  # regexp 用来判断当前 generic 是否已经设置过。
  # ^${generic_name}= 表示从字符串开头匹配 "参数名="。
  foreach item $old_generics {
    if {![regexp "^${generic_name}=" $item]} {
      lappend new_generics $item
    }
  }

  lappend new_generics "${generic_name}=${generic_value}"
  set_property generic $new_generics $fileset
  puts "设置顶层 generic: ${generic_name}=${generic_value}"
}

# ------------------------------------------------------------
# 4. 查找 Bazel 管理并落位到 rtl/vendor 的 vendor 仓库
# ------------------------------------------------------------
#
# OpenTitan 提供 prim、tlul、uart、ROM、SRAM adapter 等综合 RTL。
# ISPYocto 提供 ISP 图像处理模块的 Verilog RTL。
#
# 当前约定：
# - Bazel 仍负责下载、校验和打 patch；
# - linux_generate_chisel_subsystem.sh 负责把处理后的源码同步到 rtl/vendor/；
# - Vivado 收源阶段只读取 rtl/vendor/，不再依赖 Bazel output_base 或 bazel-* 符号链接。
set opentitan_dir [amd_vu9p_require_vendor_repo \
  [file join $vendor_dir "opentitan"] \
  "lowrisc_opentitan_gh" \
  "OpenTitan vendor RTL"]

set ispyocto_dir [amd_vu9p_require_vendor_repo \
  [file join $vendor_dir "ispyocto"] \
  "ispyocto" \
  "ISPYocto vendor RTL"]

set common_cells_dir [amd_vu9p_require_vendor_repo \
  [file join $vendor_dir "common_cells"] \
  "common_cells" \
  "common_cells Chisel 外部 RTL 资源"]

set cvfpu_dir [amd_vu9p_require_vendor_repo \
  [file join $vendor_dir "cvfpu"] \
  "cvfpu" \
  "cvfpu Chisel 外部 RTL 资源"]

set fpu_div_sqrt_dir [amd_vu9p_require_vendor_repo \
  [file join $vendor_dir "fpu_div_sqrt_mvp"] \
  "fpu_div_sqrt_mvp" \
  "fpu_div_sqrt_mvp Chisel 外部 RTL 资源"]

# ------------------------------------------------------------
# 5. include 目录和综合宏
# ------------------------------------------------------------
#
# include_dirs 用于 `include "xxx.sv"` / `include "xxx.vh"`。
# verilog_define 对应原工程 .core 中的 vlogdefine 参数。
set opentitan_prim_rtl         [amd_vu9p_require_dir [file join $opentitan_dir "hw" "ip" "prim" "rtl"] "OpenTitan prim RTL"]
set opentitan_prim_generic_rtl [amd_vu9p_require_dir [file join $opentitan_dir "hw" "ip" "prim_generic" "rtl"] "OpenTitan generic primitive RTL"]
set opentitan_tlul_rtl         [amd_vu9p_require_dir [file join $opentitan_dir "hw" "ip" "tlul" "rtl"] "OpenTitan TL-UL RTL"]
set opentitan_uart_rtl         [amd_vu9p_require_dir [file join $opentitan_dir "hw" "ip" "uart" "rtl"] "OpenTitan UART RTL"]

set opentitan_prim_xilinx_rtl [file join $opentitan_dir "hw" "ip" "prim_xilinx" "rtl"]

set ispyocto_rtl_root [file join $ispyocto_dir "ispyocto" "rtl"]
if {![file isdirectory $ispyocto_rtl_root]} {
  set ispyocto_rtl_root [file join $ispyocto_dir "rtl"]
}
set ispyocto_inc_dir  [amd_vu9p_require_dir [file join $ispyocto_rtl_root "inc"] "ISPYocto include 头文件"]
set ispyocto_core_dir [amd_vu9p_require_dir [file join $ispyocto_rtl_root "ispyocto"] "ISPYocto core RTL"]
set ispyocto_ram_dir  [amd_vu9p_require_dir [file join $ispyocto_rtl_root "rams"] "ISPYocto RAM RTL"]

set chisel_verilog_dir [amd_vu9p_require_dir [file join $chisel_dir "hdl" "verilog"] "Chisel blackbox RTL 资源根目录"]
set rvv_inc_dir        [amd_vu9p_require_dir [file join $chisel_verilog_dir "rvv" "inc"] "RVV include 头文件"]
set rvv_common_dir     [amd_vu9p_require_dir [file join $chisel_verilog_dir "rvv" "common"] "RVV common RTL"]
set rvv_design_dir     [amd_vu9p_require_dir [file join $chisel_verilog_dir "rvv" "design"] "RVV design RTL"]
set matrix_design_dir  [amd_vu9p_require_dir [file join $chisel_verilog_dir "matrix" "design"] "矩阵核 design RTL"]
set matrix_pe_dir      [amd_vu9p_require_dir [file join $matrix_design_dir "PE"] "矩阵核 PE include/RTL"]

set include_dirs [list \
  $opentitan_prim_rtl \
  $opentitan_prim_generic_rtl \
  $opentitan_tlul_rtl \
  $opentitan_uart_rtl \
  [file join $rtl_dir "ip" "ispyocto_wrapper"] \
  $ispyocto_inc_dir \
  $chisel_verilog_dir \
  $rvv_inc_dir \
  $rvv_common_dir \
  $rvv_design_dir \
  $matrix_design_dir \
  $matrix_pe_dir \
  [file join $common_cells_dir "include"] \
  [file join $cvfpu_dir "include"] \
  [file join $cvfpu_dir "src"] \
  [file join $fpu_div_sqrt_dir "hdl"] \
]

if {[file isdirectory $opentitan_prim_xilinx_rtl]} {
  lappend include_dirs $opentitan_prim_xilinx_rtl
}

amd_vu9p_add_include_dirs $include_dirs

amd_vu9p_add_defines [list \
  USE_GENERIC \
  FPGA \
  FPGA_XILINX \
  TB_SUPPORT \
  VLEN_128 \
  ZVE32F_ON \
  SYNTHESIS \
]

# ------------------------------------------------------------
# 6. 加入 OpenTitan vendor RTL
# ------------------------------------------------------------
#
# 这里先加入 package，再加入普通 RTL。这样 top_racl_pkg、coralnpu_tlul_pkg、
# uart、prim_rom_adv 等模块在解析类型和常量时能找到依赖包。
set opentitan_priority_files [list \
  [file join $opentitan_prim_rtl "prim_util_pkg.sv"] \
  [file join $opentitan_prim_rtl "prim_mubi_pkg.sv"] \
  [file join $opentitan_prim_rtl "prim_secded_pkg.sv"] \
  [file join $opentitan_prim_rtl "prim_subreg_pkg.sv"] \
  [file join $opentitan_tlul_rtl "tlul_pkg.sv"] \
  [file join $opentitan_uart_rtl "uart_reg_pkg.sv"] \
]

foreach path $opentitan_priority_files {
  if {[file exists $path]} {
    amd_vu9p_add_hdl_file $path "OpenTitan 优先 package"
  }
}

amd_vu9p_add_sv_dir_pkg_first $opentitan_prim_rtl         "OpenTitan prim"
amd_vu9p_add_sv_dir_pkg_first $opentitan_prim_generic_rtl "OpenTitan prim_generic"
if {[file isdirectory $opentitan_prim_xilinx_rtl]} {
  amd_vu9p_add_sv_dir_pkg_first $opentitan_prim_xilinx_rtl "OpenTitan prim_xilinx"
}
amd_vu9p_add_sv_dir_pkg_first $opentitan_tlul_rtl         "OpenTitan TL-UL"
amd_vu9p_add_sv_dir_pkg_first $opentitan_uart_rtl         "OpenTitan UART"

# ------------------------------------------------------------
# 7. 加入 ISPYocto vendor RTL
# ------------------------------------------------------------
#
# ISPYocto 源文件数量较多，原工程由 ispyocto.core 枚举。当前脚本以目录为单位
# 收取 core RTL 和 RAM RTL，同时加入 inc 目录供内部 `include 使用。
amd_vu9p_add_hdl_files [amd_vu9p_sorted_glob $ispyocto_core_dir [list "*.v" "*.sv"]] "ISPYocto core RTL"
amd_vu9p_add_hdl_files [amd_vu9p_sorted_glob $ispyocto_ram_dir  [list "*.v" "*.sv"]] "ISPYocto RAM RTL"

# ------------------------------------------------------------
# 8. 加入 Chisel blackbox/resource RTL
# ------------------------------------------------------------
#
# CoralNPUChiselSubsystem.sv 不是完全自包含文件。Chisel 里的
# HasBlackBoxResource 会把 ClockGate、RstSync、Sram、RVV、矩阵核和 FPNew
# 等 RTL 作为外部资源绑定到生成结果。Vivado 必须同时收取这些文件，否则
# 综合时会出现未定义模块，或者 RVV/矩阵核没有进入真实综合层次。
set chisel_resource_priority_files [list \
  [file join $chisel_verilog_dir "ClockGate.sv"] \
  [file join $chisel_verilog_dir "RstSync.sv"] \
  [file join $chisel_verilog_dir "Sram.v"] \
  [file join $chisel_verilog_dir "Sram_1rw_256x256.v"] \
  [file join $chisel_verilog_dir "Sram_1rwm_256x288.v"] \
  [file join $common_cells_dir "include" "common_cells" "registers.svh"] \
  [file join $common_cells_dir "src" "cf_math_pkg.sv"] \
  [file join $common_cells_dir "src" "lzc.sv"] \
  [file join $common_cells_dir "src" "rr_arb_tree.sv"] \
  [file join $cvfpu_dir "src" "fpnew_pkg.sv"] \
  [file join $cvfpu_dir "src" "fpnew_cast_multi.sv"] \
  [file join $cvfpu_dir "src" "fpnew_classifier.sv"] \
  [file join $fpu_div_sqrt_dir "hdl" "defs_div_sqrt_mvp.sv"] \
  [file join $fpu_div_sqrt_dir "hdl" "iteration_div_sqrt_mvp.sv"] \
  [file join $fpu_div_sqrt_dir "hdl" "control_mvp.sv"] \
  [file join $fpu_div_sqrt_dir "hdl" "norm_div_sqrt_mvp.sv"] \
  [file join $fpu_div_sqrt_dir "hdl" "preprocess_mvp.sv"] \
  [file join $fpu_div_sqrt_dir "hdl" "nrbd_nrsc_mvp.sv"] \
  [file join $fpu_div_sqrt_dir "hdl" "div_sqrt_top_mvp.sv"] \
  [file join $fpu_div_sqrt_dir "hdl" "div_sqrt_mvp_wrapper.sv"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "clk" "rtl" "gated_clk_cell.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fdsu" "rtl" "pa_fdsu_ctrl.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fdsu" "rtl" "pa_fdsu_ff1.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fdsu" "rtl" "pa_fdsu_pack_single.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fdsu" "rtl" "pa_fdsu_prepare.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fdsu" "rtl" "pa_fdsu_round_single.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fdsu" "rtl" "pa_fdsu_special.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fdsu" "rtl" "pa_fdsu_srt_single.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fdsu" "rtl" "pa_fdsu_top.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fpu" "rtl" "pa_fpu_dp.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fpu" "rtl" "pa_fpu_frbus.v"] \
  [file join $cvfpu_dir "vendor" "opene906" "E906_RTL_FACTORY" "gen_rtl" "fpu" "rtl" "pa_fpu_src_type.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_ctrl.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_ff1.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_double.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_pack.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_prepare.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_round.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_scalar_dp.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_srt.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_srt_radix16_bound_table.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_srt_radix16_with_sqrt.v"] \
  [file join $cvfpu_dir "vendor" "openc910" "C910_RTL_FACTORY" "gen_rtl" "vfdsu" "rtl" "ct_vfdsu_top.v"] \
  [file join $cvfpu_dir "src" "fpnew_divsqrt_th_32.sv"] \
  [file join $cvfpu_dir "src" "fpnew_divsqrt_th_64_multi.sv"] \
  [file join $cvfpu_dir "src" "fpnew_divsqrt_multi.sv"] \
  [file join $cvfpu_dir "src" "fpnew_fma.sv"] \
  [file join $cvfpu_dir "src" "fpnew_fma_multi.sv"] \
  [file join $cvfpu_dir "src" "fpnew_noncomp.sv"] \
  [file join $cvfpu_dir "src" "fpnew_opgroup_block.sv"] \
  [file join $cvfpu_dir "src" "fpnew_opgroup_fmt_slice.sv"] \
  [file join $cvfpu_dir "src" "fpnew_opgroup_multifmt_slice.sv"] \
  [file join $cvfpu_dir "src" "fpnew_rounding.sv"] \
  [file join $cvfpu_dir "src" "fpnew_top.sv"] \
]

amd_vu9p_add_hdl_files $chisel_resource_priority_files "Chisel blackbox 基础资源"
amd_vu9p_add_hdl_files [amd_vu9p_sorted_glob $rvv_inc_dir [list "*.svh" "*.vh"]] "RVV include 头文件"
amd_vu9p_add_hdl_files [amd_vu9p_sorted_glob $rvv_common_dir [list "*.sv" "*.v"]] "RVV common RTL"
amd_vu9p_add_hdl_files [amd_vu9p_sorted_glob $rvv_design_dir [list "*.sv" "*.v"]] "RVV design RTL"
amd_vu9p_add_hdl_files [amd_vu9p_sorted_recursive_glob $matrix_design_dir [list "*.sv" "*.v"]] "矩阵核 RTL"

# ------------------------------------------------------------
# 9. 加入 amd_vu9p 本地 RTL
# ------------------------------------------------------------
#
# 顺序说明：
#   local package -> TL-UL 适配 package -> I2C/ISP wrapper -> SoC 辅助模块
#   -> Chisel 生成子系统 -> coralnpu_soc -> VU9P 板级时钟和顶层。
set local_sources [list \
  [file join $rtl_dir "soc" "top_pkg.sv"] \
  [file join $rtl_dir "soc" "top_racl_pkg.sv"] \
  [file join $rtl_dir "ip" "coralnpu_tlul" "coralnpu_tlul_pkg_32.sv"] \
  [file join $rtl_dir "ip" "coralnpu_tlul" "coralnpu_tlul_pkg_128.sv"] \
  [file join $rtl_dir "ip" "i2c_master" "i2c_master_pkg.sv"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "ahb_pkg.sv"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "axi_pkg.sv"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "isp_config.svh"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "isp_wrapper_reg_pkg.sv"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "ahblite_enc.v"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "tlul_dec.v"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "tlul2ahblite.v"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "isp_wrapper_reg_top.sv"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "isp_wrapper.sv"] \
  [file join $rtl_dir "ip" "i2c_master" "i2c_master.sv"] \
  [file join $rtl_dir "ip" "i2c_master" "i2c_master_top.sv"] \
  [file join $rtl_dir "soc" "clk_table.sv"] \
  [file join $rtl_dir "soc" "autoboot.sv"] \
  [file join $generated_dir "CoralNPUChiselSubsystem.sv"] \
  [file join $rtl_dir "soc" "coralnpu_soc.sv"] \
  [file join $rtl_dir "board" "clkgen_vu9p.sv"] \
  [file join $rtl_dir "board" "chip_vu9p.sv"] \
]

amd_vu9p_add_hdl_files $local_sources "amd_vu9p 本地 RTL"

# ------------------------------------------------------------
# 10. 加入 VU9P XDC 约束
# ------------------------------------------------------------
amd_vu9p_add_xdc [file join $constraints_dir "vu9p.xdc"]

# ------------------------------------------------------------
# 11. 设置顶层并刷新 Vivado 编译顺序
# ------------------------------------------------------------
#
# set_property top chip_vu9p [get_filesets sources_1]
# 表示 Vivado 综合从 chip_vu9p 模块开始，而不是从 coralnpu_soc 或 Chisel 子系统开始。
set_property top chip_vu9p [get_filesets sources_1]

# ------------------------------------------------------------
# 12. 设置 ROM 初始化文件和启动参数
# ------------------------------------------------------------
#
# chip_vu9p.sv 顶层参数 MemInitFile 会一路传给 coralnpu_soc.sv 中的 prim_rom_adv。
# prim_rom_adv 综合时通过 $readmemh 读取 vmem，把裸机程序预初始化进片上 ROM。
#
# 默认文件由 scripts/build_uart_smoke.sh 生成：
#   software/uart_smoke/build/uart_smoke.vmem
#
# 如果后续要换成矩阵核测试程序，不需要改 RTL，只需要：
#   1. 生成新的 vmem；
#   2. 运行 Vivado 前设置环境变量 MEM_INIT_FILE=/path/to/new.vmem。
set default_mem_init_file [file join $project_root "software" "uart_smoke" "build" "uart_smoke.vmem"]

if {[info exists ::env(MEM_INIT_FILE)] && $::env(MEM_INIT_FILE) ne ""} {
  set mem_init_file [file normalize $::env(MEM_INIT_FILE)]
} else {
  set mem_init_file [file normalize $default_mem_init_file]
}

if {![file exists $mem_init_file]} {
  set message "没有找到 ROM 初始化文件: $mem_init_file\n"
  append message "请先在 Linux 服务器上运行:\n"
  append message "  bash scripts/build_uart_smoke.sh\n"
  append message "生成 software/uart_smoke/build/uart_smoke.vmem 后再创建或刷新 Vivado 工程。"
  amd_vu9p_fail $message
}

amd_vu9p_set_generic "MemInitFile" "\"$mem_init_file\""
amd_vu9p_set_generic "BootAddr" "268435456"
amd_vu9p_set_generic "EnableAutoboot" "0"

update_compile_order -fileset sources_1

puts "============================================================"
puts "AMD VU9P CoralNPU 收源完成"
puts "顶层模块: chip_vu9p"
puts "ROM 初始化: $mem_init_file"
puts "下一步: 在 create_vivado_project.tcl 中 source 本脚本，或手动运行综合前先 source 本脚本。"
puts "============================================================"
