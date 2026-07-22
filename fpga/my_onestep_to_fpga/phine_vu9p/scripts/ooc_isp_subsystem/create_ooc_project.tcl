# ============================================================
# PHINE VU9P OOC project: isp_wrapper
# ============================================================
#
# This project is one OOC subtask.  It only collects the RTL needed to
# synthesize the ISP wrapper boundary:
#   rtl/ip/ispyocto_wrapper/isp_wrapper.sv
#   rtl/vendor/ispyocto
#   the small TL-UL/AHB/AXI package and bridge dependencies used by the wrapper
#
# Output directory:
#   prj/ooc_isp_subsystem
#
# Usage from phine_vu9p:
#   vivado -mode batch -source scripts/ooc_isp_subsystem/create_ooc_project.tcl

set script_dir   [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ".." ".."]]

set rtl_dir       [file join $project_root "rtl"]
set vendor_dir    [file join $rtl_dir "vendor"]
set project_dir   [file normalize [file join $project_root "prj" "ooc_isp_subsystem"]]
set logs_dir      [file join $project_dir "logs"]
set dcp_dir       [file join $project_dir "dcp"]
set stubs_dir     [file join $project_dir "stubs"]

set project_name "ooc_isp_subsystem"
set xpr_path     [file join $project_dir "${project_name}.xpr"]
set top_name     "isp_wrapper"

if {[info exists ::env(FPGA_PART)] && $::env(FPGA_PART) ne ""} {
  set fpga_part $::env(FPGA_PART)
} else {
  set fpga_part "xcvu9p-flga2104-2L-e"
}

proc phine_isp_fail {message} {
  error "PHINE_ISP_OOC_ERROR: $message"
}

proc phine_isp_require_file {path purpose} {
  set normalized [file normalize $path]
  if {![file exists $normalized]} {
    phine_isp_fail "Missing file: $normalized\nPurpose: $purpose"
  }
  return $normalized
}

proc phine_isp_require_dir {path purpose} {
  set normalized [file normalize $path]
  if {![file isdirectory $normalized]} {
    phine_isp_fail "Missing directory: $normalized\nPurpose: $purpose"
  }
  return $normalized
}

proc phine_isp_append_unique {var_name value} {
  upvar 1 $var_name values
  if {[lsearch -exact $values $value] < 0} {
    lappend values $value
  }
}

proc phine_isp_sorted_glob {dir pattern_list} {
  set results {}
  if {![file isdirectory $dir]} {
    return $results
  }

  foreach pattern $pattern_list {
    foreach path [glob -nocomplain -types f -directory $dir $pattern] {
      phine_isp_append_unique results [file normalize $path]
    }
  }

  return [lsort -dictionary $results]
}

proc phine_isp_file_type_from_extension {path} {
  set ext [string tolower [file extension $path]]
  if {$ext eq ".sv" || $ext eq ".v"} {
    return "SystemVerilog"
  }
  if {$ext eq ".svh" || $ext eq ".vh"} {
    return "Verilog Header"
  }
  return ""
}

proc phine_isp_add_hdl_file {path purpose} {
  set normalized [phine_isp_require_file $path $purpose]

  if {[llength [get_files -quiet $normalized]] == 0} {
    add_files -norecurse -fileset sources_1 $normalized
    puts "Added ISP OOC RTL: $normalized"
  } else {
    puts "Already added, skip: $normalized"
  }

  set file_type [phine_isp_file_type_from_extension $normalized]
  if {$file_type ne ""} {
    set objs [get_files -quiet $normalized]
    if {[llength $objs] > 0} {
      set_property file_type $file_type $objs
    }
  }
}

proc phine_isp_add_hdl_files {file_list purpose} {
  foreach path $file_list {
    phine_isp_add_hdl_file $path $purpose
  }
}

proc phine_isp_add_include_dirs {dir_list} {
  set existing [get_property include_dirs [get_filesets sources_1]]
  foreach dir $dir_list {
    set normalized [file normalize $dir]
    if {[file isdirectory $normalized]} {
      phine_isp_append_unique existing $normalized
      puts "Added ISP OOC include dir: $normalized"
    }
  }
  set_property include_dirs $existing [get_filesets sources_1]
}

proc phine_isp_add_defines {define_list} {
  set existing [get_property verilog_define [get_filesets sources_1]]
  foreach define $define_list {
    phine_isp_append_unique existing $define
  }
  set_property verilog_define $existing [get_filesets sources_1]
  puts "ISP OOC Verilog defines: $existing"
}

set opentitan_dir [phine_isp_require_dir [file join $vendor_dir "opentitan"] "OpenTitan vendor root"]
set ispyocto_dir  [phine_isp_require_dir [file join $vendor_dir "ispyocto"]  "ISPYocto vendor root"]

set opentitan_prim_rtl [phine_isp_require_dir [file join $opentitan_dir "hw" "ip" "prim" "rtl"] "OpenTitan prim RTL"]
set opentitan_tlul_rtl [phine_isp_require_dir [file join $opentitan_dir "hw" "ip" "tlul" "rtl"] "OpenTitan TL-UL RTL"]

set ispyocto_rtl_root [file join $ispyocto_dir "ispyocto" "rtl"]
if {![file isdirectory $ispyocto_rtl_root]} {
  set ispyocto_rtl_root [file join $ispyocto_dir "rtl"]
}

set ispyocto_inc_dir  [phine_isp_require_dir [file join $ispyocto_rtl_root "inc"] "ISPYocto include files"]
set ispyocto_core_dir [phine_isp_require_dir [file join $ispyocto_rtl_root "ispyocto"] "ISPYocto core RTL"]
set ispyocto_ram_dir  [phine_isp_require_dir [file join $ispyocto_rtl_root "rams"] "ISPYocto RAM RTL"]

set isp_wrapper_dir [phine_isp_require_dir [file join $rtl_dir "ip" "ispyocto_wrapper"] "local ISP wrapper RTL"]

puts "============================================================"
puts "PHINE VU9P ISP OOC project setup"
puts "Project root : $project_root"
puts "Project dir  : $project_dir"
puts "Project file : $xpr_path"
puts "Top module   : $top_name"
puts "FPGA part    : $fpga_part"
puts "============================================================"

file mkdir $project_dir
file mkdir $logs_dir
file mkdir $dcp_dir
file mkdir $stubs_dir

if {[file exists $xpr_path]} {
  open_project $xpr_path
} else {
  create_project $project_name $project_dir -part $fpga_part
}

set_property target_language Verilog [current_project]
set_property default_lib work [current_project]

phine_isp_add_include_dirs [list \
  $opentitan_prim_rtl \
  $opentitan_tlul_rtl \
  $isp_wrapper_dir \
  $ispyocto_inc_dir \
  $ispyocto_core_dir \
  $ispyocto_ram_dir \
]

phine_isp_add_defines [list \
  USE_GENERIC \
  FPGA \
  FPGA_XILINX \
  SYNTHESIS \
]

# Package order matters: tlul_pkg depends on top_pkg and prim_mubi_pkg;
# coralnpu_tlul_pkg_32 then reuses tlul_pkg/top_pkg typedefs.
phine_isp_add_hdl_files [list \
  [file join $rtl_dir "soc" "top_pkg.sv"] \
  [file join $opentitan_prim_rtl "prim_mubi_pkg.sv"] \
  [file join $opentitan_tlul_rtl "tlul_pkg.sv"] \
  [file join $rtl_dir "ip" "coralnpu_tlul" "coralnpu_tlul_pkg_32.sv"] \
  [file join $isp_wrapper_dir "ahb_pkg.sv"] \
  [file join $isp_wrapper_dir "axi_pkg.sv"] \
] "ISP OOC package dependencies"

phine_isp_add_hdl_files [list \
  [file join $isp_wrapper_dir "ahblite_enc.v"] \
  [file join $isp_wrapper_dir "tlul_dec.v"] \
  [file join $isp_wrapper_dir "tlul2ahblite.v"] \
] "ISP OOC TLUL-to-AHB bridge"

phine_isp_add_hdl_files [phine_isp_sorted_glob $ispyocto_core_dir [list "*.v" "*.sv"]] "ISPYocto core RTL"
phine_isp_add_hdl_files [phine_isp_sorted_glob $ispyocto_ram_dir  [list "*.v" "*.sv"]] "ISPYocto RAM RTL"

phine_isp_add_hdl_file [file join $isp_wrapper_dir "isp_wrapper.sv"] "ISP OOC top wrapper"

set_property top $top_name [get_filesets sources_1]
set_property generic {} [get_filesets sources_1]
update_compile_order -fileset sources_1

save_project_as -force $project_name $project_dir

puts "============================================================"
puts "ISP OOC project ready"
puts "Next: vivado -mode batch -source scripts/ooc_isp_subsystem/run_ooc_synth.tcl"
puts "============================================================"

close_project
exit
