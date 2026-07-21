# ============================================================
# PHINE PD-VU9P-LSI SOLO CoralNPU programming script
# ============================================================
#
# Usage from phine_vu9p:
#   vivado -mode batch -source scripts/program/program_phine_vu9p.tcl
#
# Environment overrides:
#   BIT_FILE         Default: prj/phine_vu9p_coralnpu/bitstream/chip_phine_vu9p.bit
#   LTX_FILE         Optional debug probes file
#   HW_SERVER_URL    Default: localhost:3121
#   HW_TARGET_FILTER Default: *
#   HW_DEVICE_FILTER Default: *xcvu9p*
#   SKIP_PROGRAM     1 means connect and print devices only

set script_dir      [file normalize [file dirname [info script]]]
set project_root    [file normalize [file join $script_dir ".." ".."]]
set project_dir     [file join $project_root "prj" "phine_vu9p_coralnpu"]
set bitstream_dir   [file join $project_dir "bitstream"]

set default_bit_file [file join $bitstream_dir "chip_phine_vu9p.bit"]
set default_ltx_file [file join $bitstream_dir "chip_phine_vu9p.ltx"]

proc phine_vu9p_fail {message} {
  error "PHINE_VU9P_PROGRAM_ERROR: $message"
}

proc phine_vu9p_get_env_or_default {name default_value} {
  if {[info exists ::env($name)] && $::env($name) ne ""} {
    return $::env($name)
  }
  return $default_value
}

proc phine_vu9p_require_file {path purpose} {
  set normalized [file normalize $path]
  if {![file exists $normalized]} {
    phine_vu9p_fail "Missing file: $normalized\nPurpose: $purpose"
  }
  return $normalized
}

proc phine_vu9p_pick_first {objects description} {
  set count [llength $objects]
  if {$count == 0} {
    phine_vu9p_fail "Cannot find object: $description"
  }
  if {$count > 1} {
    puts "WARNING: more than one candidate found for $description; using the first one."
    foreach obj $objects {
      puts "  candidate: $obj"
    }
  }
  return [lindex $objects 0]
}

proc phine_vu9p_print_hw_devices {devices} {
  puts "Detected hardware devices:"
  foreach dev $devices {
    set part_name ""
    set device_name ""
    catch {set part_name [get_property PART $dev]}
    catch {set device_name [get_property NAME $dev]}
    puts "  device=$dev NAME=$device_name PART=$part_name"
  }
}

proc phine_vu9p_disconnect_hw_manager {} {
  catch {close_hw_target}
  catch {disconnect_hw_server}
}

set bit_file         [file normalize [phine_vu9p_get_env_or_default "BIT_FILE" $default_bit_file]]
set ltx_file_raw     [phine_vu9p_get_env_or_default "LTX_FILE" ""]
set hw_server_url    [phine_vu9p_get_env_or_default "HW_SERVER_URL" "localhost:3121"]
set hw_target_filter [phine_vu9p_get_env_or_default "HW_TARGET_FILTER" "*"]
set hw_device_filter [phine_vu9p_get_env_or_default "HW_DEVICE_FILTER" "*xcvu9p*"]
set skip_program     [phine_vu9p_get_env_or_default "SKIP_PROGRAM" "0"]

set bit_file [phine_vu9p_require_file $bit_file "VU9P FPGA bitstream"]

if {$ltx_file_raw ne ""} {
  set ltx_file [phine_vu9p_require_file $ltx_file_raw "Vivado debug probes LTX"]
} elseif {[file exists $default_ltx_file]} {
  set ltx_file [file normalize $default_ltx_file]
} else {
  set ltx_file ""
}

puts "============================================================"
puts "PHINE PD-VU9P-LSI SOLO CoralNPU FPGA programming"
puts "Project root   : $project_root"
puts "Bitstream      : $bit_file"
puts "LTX            : $ltx_file"
puts "hw_server      : $hw_server_url"
puts "target filter  : $hw_target_filter"
puts "device filter  : $hw_device_filter"
puts "SKIP_PROGRAM   : $skip_program"
puts "============================================================"

if {[catch {open_hw_manager} result]} {
  phine_vu9p_fail "Cannot open Vivado Hardware Manager.\n$result"
}

if {[catch {connect_hw_server -url $hw_server_url} result]} {
  phine_vu9p_fail "Cannot connect hw_server: $hw_server_url\n$result"
}

set target_candidates [get_hw_targets $hw_target_filter]
set hw_target [phine_vu9p_pick_first $target_candidates "JTAG target, filter=$hw_target_filter"]
puts "Selected JTAG target: $hw_target"
current_hw_target $hw_target

if {[catch {open_hw_target} result]} {
  phine_vu9p_disconnect_hw_manager
  phine_vu9p_fail "Cannot open JTAG target: $hw_target\n$result"
}

set all_devices [get_hw_devices]
phine_vu9p_print_hw_devices $all_devices

set device_candidates [get_hw_devices $hw_device_filter]
set hw_device [phine_vu9p_pick_first $device_candidates "VU9P FPGA device, filter=$hw_device_filter"]
puts "Selected FPGA device: $hw_device"
current_hw_device $hw_device

set_property PROGRAM.FILE $bit_file $hw_device
if {$ltx_file ne ""} {
  set_property PROBES.FILE $ltx_file $hw_device
}

catch {refresh_hw_device $hw_device}

if {$skip_program eq "1"} {
  puts "SKIP_PROGRAM=1: connection check completed; bitstream was not programmed."
  phine_vu9p_disconnect_hw_manager
  return
}

puts "Programming bitstream..."
if {[catch {program_hw_devices $hw_device} result]} {
  phine_vu9p_disconnect_hw_manager
  phine_vu9p_fail "FPGA programming failed.\n$result"
}

catch {refresh_hw_device $hw_device}

puts "============================================================"
puts "PHINE PD-VU9P-LSI SOLO CoralNPU FPGA programming completed"
puts "============================================================"

phine_vu9p_disconnect_hw_manager
