# ============================================================
# PHINE VU9P CoralNPU Vivado source collection script
# ============================================================
#
# Purpose:
#   Add the board top, SoC wrapper, generated Chisel subsystem, local IP,
#   external vendor RTL, and VU9P constraints to the currently opened Vivado
#   project.
#
# Required generated inputs:
#   rtl/generated/CoralNPUChiselSubsystem.sv
#   rtl/vendor/common_cells
#   rtl/vendor/cvfpu
#   rtl/vendor/fpu_div_sqrt_mvp
#   rtl/vendor/opentitan
#   rtl/vendor/ispyocto
#   software/uart_smoke/build/uart_smoke.vmem

set script_dir   [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ".." ".."]]

set rtl_dir         [file join $project_root "rtl"]
set generated_dir   [file join $rtl_dir "generated"]
set vendor_dir      [file join $rtl_dir "vendor"]
set constraints_dir [file join $project_root "constraints"]
set chisel_dir      [file join $project_root "chisel_gen"]

puts "============================================================"
puts "PHINE VU9P CoralNPU Vivado source collection"
puts "Project root : $project_root"
puts "RTL dir      : $rtl_dir"
puts "Generated dir: $generated_dir"
puts "Vendor dir   : $vendor_dir"
puts "XDC dir      : $constraints_dir"
puts "============================================================"

if {[catch {current_project} vivado_project]} {
  error "No opened Vivado project. Create/open a project before sourcing this script."
}

set sources_1 [get_filesets sources_1]
set constrs_1 [get_filesets constrs_1]

proc phine_vu9p_fail {message} {
  error "PHINE_VU9P_SOURCE_ERROR: $message"
}

proc phine_vu9p_require_file {path purpose} {
  set normalized [file normalize $path]
  if {![file exists $normalized]} {
    phine_vu9p_fail "Missing file: $normalized\nPurpose: $purpose"
  }
  return $normalized
}

proc phine_vu9p_require_dir {path purpose} {
  set normalized [file normalize $path]
  if {![file isdirectory $normalized]} {
    phine_vu9p_fail "Missing directory: $normalized\nPurpose: $purpose"
  }
  return $normalized
}

proc phine_vu9p_append_unique {var_name value} {
  upvar 1 $var_name values
  if {[lsearch -exact $values $value] < 0} {
    lappend values $value
  }
}

proc phine_vu9p_sorted_glob {dir pattern_list} {
  set results {}
  if {![file isdirectory $dir]} {
    return $results
  }

  foreach pattern $pattern_list {
    foreach path [glob -nocomplain -types f -directory $dir $pattern] {
      phine_vu9p_append_unique results [file normalize $path]
    }
  }

  return [lsort -dictionary $results]
}

proc phine_vu9p_sorted_recursive_glob {dir pattern_list} {
  set results {}
  if {![file isdirectory $dir]} {
    return $results
  }

  foreach pattern $pattern_list {
    foreach path [glob -nocomplain -types f -directory $dir $pattern] {
      phine_vu9p_append_unique results [file normalize $path]
    }
  }

  foreach child_dir [glob -nocomplain -types d -directory $dir *] {
    foreach path [phine_vu9p_sorted_recursive_glob $child_dir $pattern_list] {
      phine_vu9p_append_unique results $path
    }
  }

  return [lsort -dictionary $results]
}

proc phine_vu9p_file_type_from_extension {path} {
  set ext [string tolower [file extension $path]]
  if {$ext eq ".sv" || $ext eq ".v"} {
    return "SystemVerilog"
  }
  if {$ext eq ".svh" || $ext eq ".vh"} {
    return "Verilog Header"
  }
  return ""
}

proc phine_vu9p_add_hdl_file {path purpose} {
  set normalized [phine_vu9p_require_file $path $purpose]

  if {[llength [get_files -quiet $normalized]] == 0} {
    add_files -norecurse -fileset sources_1 $normalized
    puts "Added RTL: $normalized"
  } else {
    puts "Already added, skip: $normalized"
  }

  set file_type [phine_vu9p_file_type_from_extension $normalized]
  if {$file_type ne ""} {
    set objs [get_files -quiet $normalized]
    if {[llength $objs] > 0} {
      set_property file_type $file_type $objs
    }
  }
}

proc phine_vu9p_add_hdl_files {file_list purpose} {
  foreach path $file_list {
    phine_vu9p_add_hdl_file $path $purpose
  }
}

proc phine_vu9p_add_sv_dir_pkg_first {dir purpose} {
  set package_files {}
  set normal_files  {}

  foreach path [phine_vu9p_sorted_glob $dir [list "*.sv" "*.v"]] {
    set tail [file tail $path]
    if {[string match "*_pkg.sv" $tail] || [string match "*pkg.sv" $tail]} {
      phine_vu9p_append_unique package_files $path
    } else {
      phine_vu9p_append_unique normal_files $path
    }
  }

  phine_vu9p_add_hdl_files [lsort -dictionary $package_files] "$purpose package files"
  phine_vu9p_add_hdl_files [lsort -dictionary $normal_files] "$purpose RTL files"
}

proc phine_vu9p_add_include_dirs {dir_list} {
  set existing [get_property include_dirs [get_filesets sources_1]]
  foreach dir $dir_list {
    set normalized [file normalize $dir]
    if {[file isdirectory $normalized]} {
      phine_vu9p_append_unique existing $normalized
      puts "Added include dir: $normalized"
    }
  }
  set_property include_dirs $existing [get_filesets sources_1]
}

proc phine_vu9p_add_defines {define_list} {
  set existing [get_property verilog_define [get_filesets sources_1]]
  foreach define $define_list {
    phine_vu9p_append_unique existing $define
  }
  set_property verilog_define $existing [get_filesets sources_1]
  puts "Verilog defines: $existing"
}

proc phine_vu9p_add_xdc {path} {
  set normalized [phine_vu9p_require_file $path "VU9P board constraints"]
  if {[llength [get_files -quiet $normalized]] == 0} {
    add_files -norecurse -fileset constrs_1 $normalized
    puts "Added XDC: $normalized"
  } else {
    puts "Already added XDC, skip: $normalized"
  }
}

proc phine_vu9p_set_generic {generic_name generic_value} {
  set fileset [get_filesets sources_1]
  set old_generics [get_property generic $fileset]
  set new_generics [list]

  foreach item $old_generics {
    if {![regexp "^${generic_name}=" $item]} {
      lappend new_generics $item
    }
  }

  lappend new_generics "${generic_name}=${generic_value}"
  set_property generic $new_generics $fileset
  puts "Set top generic: ${generic_name}=${generic_value}"
}

proc phine_vu9p_repo_candidate_valid {candidate repo_name} {
  if {$repo_name eq "opentitan"} {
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

proc phine_vu9p_require_vendor_repo {candidate repo_name purpose} {
  set normalized [file normalize $candidate]
  if {[file isdirectory $normalized] && [phine_vu9p_repo_candidate_valid $normalized $repo_name]} {
    puts "Found $purpose: $normalized"
    return $normalized
  }

  phine_vu9p_fail "Cannot find usable $purpose under: $normalized"
}

# ------------------------------------------------------------
# Flow mode
# ------------------------------------------------------------
#
# Normal mode:
#   Collect full RTL for standalone project elaboration or one-shot synthesis.
#
# OOC link mode:
#   Collect the top-level shell with OOC stubs for the heavy submodules.
#   impl/run_vivado_impl.tcl later links real DCPs into the recorded cells.

set phine_ooc_link_mode 0
if {[info exists ::env(PHINE_OOC_LINK)] && $::env(PHINE_OOC_LINK) eq "1"} {
  set phine_ooc_link_mode 1
  puts "PHINE OOC link mode enabled."
}

# ------------------------------------------------------------
# Vendor repository roots fixed under rtl/vendor
# ------------------------------------------------------------

set opentitan_dir [phine_vu9p_require_vendor_repo \
  [file join $vendor_dir "opentitan"] \
  "opentitan" \
  "OpenTitan vendor RTL"]

set ispyocto_dir [phine_vu9p_require_vendor_repo \
  [file join $vendor_dir "ispyocto"] \
  "ispyocto" \
  "ISPYocto vendor RTL"]

set common_cells_dir [phine_vu9p_require_vendor_repo \
  [file join $vendor_dir "common_cells"] \
  "common_cells" \
  "common_cells RTL"]

set cvfpu_dir [phine_vu9p_require_vendor_repo \
  [file join $vendor_dir "cvfpu"] \
  "cvfpu" \
  "cvfpu RTL"]

set fpu_div_sqrt_dir [phine_vu9p_require_vendor_repo \
  [file join $vendor_dir "fpu_div_sqrt_mvp"] \
  "fpu_div_sqrt_mvp" \
  "fpu_div_sqrt_mvp RTL"]

set opentitan_prim_rtl         [phine_vu9p_require_dir [file join $opentitan_dir "hw" "ip" "prim" "rtl"] "OpenTitan prim RTL"]
set opentitan_prim_generic_rtl [phine_vu9p_require_dir [file join $opentitan_dir "hw" "ip" "prim_generic" "rtl"] "OpenTitan generic primitive RTL"]
set opentitan_tlul_rtl         [phine_vu9p_require_dir [file join $opentitan_dir "hw" "ip" "tlul" "rtl"] "OpenTitan TL-UL RTL"]
set opentitan_uart_rtl         [phine_vu9p_require_dir [file join $opentitan_dir "hw" "ip" "uart" "rtl"] "OpenTitan UART RTL"]
set opentitan_prim_xilinx_rtl  [file join $opentitan_dir "hw" "ip" "prim_xilinx" "rtl"]

set ispyocto_rtl_root [file join $ispyocto_dir "ispyocto" "rtl"]
if {![file isdirectory $ispyocto_rtl_root]} {
  set ispyocto_rtl_root [file join $ispyocto_dir "rtl"]
}

set ispyocto_inc_dir  [phine_vu9p_require_dir [file join $ispyocto_rtl_root "inc"] "ISPYocto include files"]
set ispyocto_core_dir [phine_vu9p_require_dir [file join $ispyocto_rtl_root "ispyocto"] "ISPYocto core RTL"]
set ispyocto_ram_dir  [phine_vu9p_require_dir [file join $ispyocto_rtl_root "rams"] "ISPYocto RAM RTL"]

set chisel_verilog_dir [phine_vu9p_require_dir [file join $chisel_dir "hdl" "verilog"] "Chisel blackbox RTL root"]
set rvv_inc_dir        [phine_vu9p_require_dir [file join $chisel_verilog_dir "rvv" "inc"] "RVV include files"]
set rvv_common_dir     [phine_vu9p_require_dir [file join $chisel_verilog_dir "rvv" "common"] "RVV common RTL"]
set rvv_design_dir     [phine_vu9p_require_dir [file join $chisel_verilog_dir "rvv" "design"] "RVV design RTL"]
set matrix_design_dir  [phine_vu9p_require_dir [file join $chisel_verilog_dir "matrix" "design"] "Matrix design RTL"]
set matrix_pe_dir      [phine_vu9p_require_dir [file join $matrix_design_dir "PE"] "Matrix PE RTL/include"]

# ------------------------------------------------------------
# Include directories and synthesis defines
# ------------------------------------------------------------

set include_dirs [list \
  $opentitan_prim_rtl \
  $opentitan_prim_generic_rtl \
  $opentitan_tlul_rtl \
  $opentitan_uart_rtl \
  [file join $rtl_dir "ip" "ispyocto_wrapper"] \
  $ispyocto_inc_dir \
  $chisel_dir \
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

phine_vu9p_add_include_dirs $include_dirs

phine_vu9p_add_defines [list \
  USE_GENERIC \
  FPGA \
  FPGA_XILINX \
  TB_SUPPORT \
  VLEN_128 \
  ZVE32F_ON \
  SYNTHESIS \
]

# ------------------------------------------------------------
# OpenTitan vendor RTL
# ------------------------------------------------------------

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
    phine_vu9p_add_hdl_file $path "OpenTitan priority package"
  }
}

phine_vu9p_add_sv_dir_pkg_first $opentitan_prim_rtl         "OpenTitan prim"
phine_vu9p_add_sv_dir_pkg_first $opentitan_prim_generic_rtl "OpenTitan prim_generic"

if {[file isdirectory $opentitan_prim_xilinx_rtl]} {
  phine_vu9p_add_sv_dir_pkg_first $opentitan_prim_xilinx_rtl "OpenTitan prim_xilinx"
}

phine_vu9p_add_sv_dir_pkg_first $opentitan_tlul_rtl         "OpenTitan TL-UL"
phine_vu9p_add_sv_dir_pkg_first $opentitan_uart_rtl         "OpenTitan UART"

# ------------------------------------------------------------
# ISPYocto vendor RTL
# ------------------------------------------------------------

if {$phine_ooc_link_mode} {
  puts "Skip ISPYocto core/RAM RTL in top-level OOC link mode; use ISP stub instead."
} else {
  phine_vu9p_add_hdl_files [phine_vu9p_sorted_glob $ispyocto_core_dir [list "*.v" "*.sv"]] "ISPYocto core RTL"
  phine_vu9p_add_hdl_files [phine_vu9p_sorted_glob $ispyocto_ram_dir  [list "*.v" "*.sv"]] "ISPYocto RAM RTL"
}

# ------------------------------------------------------------
# Chisel blackbox/resource RTL
# ------------------------------------------------------------

# CoralNPUChiselSubsystem.sv 是 Bazel/Chisel 生成的完整子系统输出。
# 该文件已经把 RVV、矩阵核、cvfpu、common_cells、fpu_div_sqrt_mvp 等
# Chisel blackbox/resource RTL 展开到同一个 SystemVerilog 文件中。
# Vivado 如果再次把这些 vendor/resource 文件作为独立 RTL 加入，可能会先读到
# vendor 版本的 package，再忽略生成文件中的同名 package，最终触发 fpnew_pkg
# 符号缺失或接口版本不匹配。因此这里只保留 include_dirs 供 `include 语句查找
# 头文件，不重复 add_files 这些资源 RTL。
# ------------------------------------------------------------
# Local phine_vu9p RTL
# ------------------------------------------------------------
#
# Normal mode:
#   Add rtl/generated/CoralNPUChiselSubsystem.sv and rtl/ip/ispyocto_wrapper
#   as ordinary RTL.
#
# OOC link mode:
#   Add synthesis stubs for CoralNPUChiselSubsystem and isp_wrapper.
#   run_vivado_impl.tcl later links the real OOC DCPs into:
#     i_coralnpu_soc/i_chisel_subsystem
#     i_coralnpu_soc/u_isp

set chisel_subsystem_rtl [file join $generated_dir "CoralNPUChiselSubsystem.sv"]
set isp_wrapper_sources [list \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "ahb_pkg.sv"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "axi_pkg.sv"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "isp_config.svh"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "isp_wrapper_reg_pkg.sv"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "ahblite_enc.v"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "tlul_dec.v"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "tlul2ahblite.v"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "isp_wrapper_reg_top.sv"] \
  [file join $rtl_dir "ip" "ispyocto_wrapper" "isp_wrapper.sv"] \
]

if {$phine_ooc_link_mode} {
  set chisel_subsystem_rtl [file join $project_root "prj" "ooc_coralnpu_chisel_subsystem" "stubs" "CoralNPUChiselSubsystem_stub.v"]
  set isp_wrapper_sources [list [file join $project_root "prj" "ooc_isp_subsystem" "stubs" "isp_wrapper_stub.v"]]
  puts "Use Chisel subsystem stub: $chisel_subsystem_rtl"
  puts "Use ISP wrapper stub      : [lindex $isp_wrapper_sources 0]"
}

set local_sources [list \
  [file join $rtl_dir "soc" "top_pkg.sv"] \
  [file join $rtl_dir "soc" "top_racl_pkg.sv"] \
  [file join $rtl_dir "ip" "coralnpu_tlul" "coralnpu_tlul_pkg_32.sv"] \
  [file join $rtl_dir "ip" "coralnpu_tlul" "coralnpu_tlul_pkg_128.sv"] \
  [file join $rtl_dir "ip" "i2c_master" "i2c_master_pkg.sv"] \
]

foreach path $isp_wrapper_sources {
  phine_vu9p_append_unique local_sources $path
}

foreach path [list \
  [file join $rtl_dir "ip" "i2c_master" "i2c_master.sv"] \
  [file join $rtl_dir "ip" "i2c_master" "i2c_master_top.sv"] \
  [file join $rtl_dir "soc" "clk_table.sv"] \
  [file join $rtl_dir "soc" "autoboot.sv"] \
  $chisel_subsystem_rtl \
  [file join $rtl_dir "soc" "coralnpu_soc.sv"] \
  [file join $rtl_dir "board" "clkgen_phine_vu9p.sv"] \
  [file join $rtl_dir "board" "chip_phine_vu9p.sv"] \
] {
  phine_vu9p_append_unique local_sources $path
}

phine_vu9p_add_hdl_files $local_sources "phine_vu9p local RTL"

# ------------------------------------------------------------
# Constraints, top module, and top-level generics
# ------------------------------------------------------------

phine_vu9p_add_xdc [file join $constraints_dir "phine_vu9p.xdc"]

set_property top chip_phine_vu9p [get_filesets sources_1]

set default_mem_init_file [file join $project_root "software" "uart_smoke" "build" "uart_smoke.vmem"]

if {[info exists ::env(MEM_INIT_FILE)] && $::env(MEM_INIT_FILE) ne ""} {
  set mem_init_file [file normalize $::env(MEM_INIT_FILE)]
} else {
  set mem_init_file [file normalize $default_mem_init_file]
}

if {![file exists $mem_init_file]} {
  set message "Cannot find ROM initialization file: $mem_init_file\n"
  append message "Run scripts/software/build_uart_smoke.sh before creating the Vivado project."
  phine_vu9p_fail $message
}

phine_vu9p_set_generic "MemInitFile" "\"$mem_init_file\""
phine_vu9p_set_generic "BootAddr" "268435456"
phine_vu9p_set_generic "EnableAutoboot" "0"

update_compile_order -fileset sources_1

puts "============================================================"
puts "PHINE VU9P CoralNPU source collection completed"
puts "Top module     : chip_phine_vu9p"
puts "ROM init file  : $mem_init_file"
puts "============================================================"
