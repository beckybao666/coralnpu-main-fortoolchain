# ============================================================
# AMD VU9P CoralNPU Vivado Hardware Manager 下载脚本
# ============================================================
#
# 本脚本的作用：
#   1. 打开 Vivado Hardware Manager；
#   2. 连接本机或远程 hw_server；
#   3. 打开 JTAG target；
#   4. 在扫描到的 FPGA 器件中选择 VU9P；
#   5. 把 bitstream 下载到板卡；
#   6. 如果存在 .ltx 探针文件，则一起绑定，便于后续 ILA 调试。
#
# 运行前提：
#   - 已经完成 scripts/run_vivado_impl.tcl；
#   - bitstream/chip_vu9p.bit 已经存在；
#   - VU9P 板卡已经上电；
#   - JTAG 下载线已经连接；
#   - Vivado 能访问 hw_server。
#
# 使用方式一：在 amd_vu9p 根目录执行
#   vivado -mode batch -source scripts/program_vu9p.tcl
#
# 使用方式二：在 Vivado Tcl Console 中执行
#   source scripts/program_vu9p.tcl
#
# 可覆盖环境变量：
#   BIT_FILE
#     指定要下载的 .bit 文件。
#     默认：../bitstream/chip_vu9p.bit
#
#   LTX_FILE
#     指定 ILA probes .ltx 文件。
#     默认：如果 bitstream/chip_vu9p.ltx 存在就使用；不存在则跳过。
#
#   HW_SERVER_URL
#     指定 hw_server 地址。
#     默认：localhost:3121
#     远程服务器示例：192.168.1.20:3121
#
#   HW_TARGET_FILTER
#     指定 JTAG target 过滤表达式。
#     默认：*
#
#   HW_DEVICE_FILTER
#     指定器件过滤表达式。
#     默认：*xcvu9p*
#
#   SKIP_PROGRAM
#     设置为 1 时只连接并打印器件信息，不执行 program_hw_devices。
#     这个开关用于第一次检查 JTAG 链路，不会改写 FPGA 配置。
#
# Tcl 语法说明：
#   - [info script] 返回当前脚本路径；
#   - file dirname / file join / file normalize 用来构造相对路径；
#   - proc 定义过程；
#   - catch 捕获 Vivado 命令错误，便于给出更清楚的报错；
#   - get_hw_targets / get_hw_devices 是 Vivado Hardware Manager 对象查询命令；
#   - set_property PROGRAM.FILE 把 bitstream 绑定到器件；
#   - program_hw_devices 执行真正的 FPGA 下载。

# ------------------------------------------------------------
# 1. 路径推导
# ------------------------------------------------------------
#
# 上板脚本经常在不同机器之间复制使用，因此不允许写死 C:、D:、/home/user 等绝对路径。
# 这里始终从脚本自身所在目录推导 amd_vu9p 工程根目录。
set script_dir   [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ".."]]
set bitstream_dir [file join $project_root "bitstream"]

set default_bit_file [file join $bitstream_dir "chip_vu9p.bit"]
set default_ltx_file [file join $bitstream_dir "chip_vu9p.ltx"]

# ------------------------------------------------------------
# 2. 通用辅助过程
# ------------------------------------------------------------
proc amd_vu9p_fail {message} {
  error "AMD_VU9P_PROGRAM_ERROR: $message"
}

proc amd_vu9p_get_env_or_default {name default_value} {
  # info exists ::env(NAME) 用来判断外部 shell 是否设置了某个环境变量。
  # 如果设置了就优先使用环境变量，否则使用脚本默认值。
  if {[info exists ::env($name)] && $::env($name) ne ""} {
    return $::env($name)
  }
  return $default_value
}

proc amd_vu9p_require_file {path purpose} {
  set normalized [file normalize $path]
  if {![file exists $normalized]} {
    amd_vu9p_fail "缺少文件：$normalized\n用途：$purpose"
  }
  return $normalized
}

proc amd_vu9p_pick_first {objects description} {
  # Vivado 的 get_* 命令返回 Tcl list。
  # llength 读取 list 长度，lindex 读取指定下标元素。
  set count [llength $objects]
  if {$count == 0} {
    amd_vu9p_fail "没有找到对象：$description"
  }

  if {$count > 1} {
    puts "WARNING: 找到多个对象，将使用第一个：$description"
    foreach obj $objects {
      puts "  候选对象: $obj"
    }
  }

  return [lindex $objects 0]
}

proc amd_vu9p_print_hw_devices {devices} {
  puts "扫描到的硬件器件："
  foreach dev $devices {
    set part_name ""
    set device_name ""

    catch {set part_name [get_property PART $dev]}
    catch {set device_name [get_property NAME $dev]}

    puts "  device=$dev NAME=$device_name PART=$part_name"
  }
}

proc amd_vu9p_disconnect_hw_manager {} {
  # 这个过程用于脚本结束前清理连接。
  # close_hw_target / disconnect_hw_server 在未连接时可能报错，所以用 catch 包起来。
  catch {close_hw_target}
  catch {disconnect_hw_server}
}

# ------------------------------------------------------------
# 3. 读取运行参数
# ------------------------------------------------------------
set bit_file [file normalize [amd_vu9p_get_env_or_default "BIT_FILE" $default_bit_file]]
set ltx_file_raw [amd_vu9p_get_env_or_default "LTX_FILE" ""]
set hw_server_url [amd_vu9p_get_env_or_default "HW_SERVER_URL" "localhost:3121"]
set hw_target_filter [amd_vu9p_get_env_or_default "HW_TARGET_FILTER" "*"]
set hw_device_filter [amd_vu9p_get_env_or_default "HW_DEVICE_FILTER" "*xcvu9p*"]
set skip_program [amd_vu9p_get_env_or_default "SKIP_PROGRAM" "0"]

set bit_file [amd_vu9p_require_file $bit_file "VU9P FPGA bitstream"]

if {$ltx_file_raw ne ""} {
  set ltx_file [amd_vu9p_require_file $ltx_file_raw "Vivado ILA probes 文件"]
} elseif {[file exists $default_ltx_file]} {
  set ltx_file [file normalize $default_ltx_file]
} else {
  set ltx_file ""
}

puts "============================================================"
puts "AMD VU9P CoralNPU FPGA 下载"
puts "脚本目录        : $script_dir"
puts "工程根目录      : $project_root"
puts "bitstream 文件  : $bit_file"
if {$ltx_file ne ""} {
  puts "ILA probes 文件 : $ltx_file"
} else {
  puts "ILA probes 文件 : 未使用"
}
puts "hw_server       : $hw_server_url"
puts "target filter   : $hw_target_filter"
puts "device filter   : $hw_device_filter"
puts "SKIP_PROGRAM    : $skip_program"
puts "============================================================"

# ------------------------------------------------------------
# 4. 打开 Hardware Manager 并连接 hw_server
# ------------------------------------------------------------
#
# open_hw_manager 是 Vivado 打开硬件管理器的入口。
# connect_hw_server 连接 hw_server。默认本机端口是 localhost:3121。
# 如果 JTAG 连接在远程 Linux 服务器上，可以设置 HW_SERVER_URL。
if {[catch {open_hw_manager} result]} {
  amd_vu9p_fail "无法打开 Vivado Hardware Manager。\n$result"
}

if {[catch {connect_hw_server -url $hw_server_url} result]} {
  amd_vu9p_fail "无法连接 hw_server：$hw_server_url\n$result\n请确认 Vivado hw_server 已启动，JTAG 线已连接。"
}

# ------------------------------------------------------------
# 5. 打开 JTAG target
# ------------------------------------------------------------
#
# get_hw_targets 根据过滤表达式查找可用 JTAG 链路。
# current_hw_target 选择当前 target。
# open_hw_target 扫描该 target 下的 FPGA/flash/debug hub 等硬件对象。
set target_candidates [get_hw_targets $hw_target_filter]
set hw_target [amd_vu9p_pick_first $target_candidates "JTAG target，过滤表达式=$hw_target_filter"]

puts "选择 JTAG target: $hw_target"
current_hw_target $hw_target

if {[catch {open_hw_target} result]} {
  amd_vu9p_disconnect_hw_manager
  amd_vu9p_fail "无法打开 JTAG target：$hw_target\n$result"
}

# ------------------------------------------------------------
# 6. 选择 VU9P FPGA 器件
# ------------------------------------------------------------
#
# get_hw_devices *xcvu9p* 用来在 JTAG 链中找到 VU9P。
# 如果同一条链上有多个器件，可以通过 HW_DEVICE_FILTER 指定更精确的对象名。
set all_devices [get_hw_devices]
amd_vu9p_print_hw_devices $all_devices

set device_candidates [get_hw_devices $hw_device_filter]
set hw_device [amd_vu9p_pick_first $device_candidates "VU9P FPGA 器件，过滤表达式=$hw_device_filter"]

puts "选择 FPGA device: $hw_device"
current_hw_device $hw_device

# ------------------------------------------------------------
# 7. 绑定 bitstream / probes 并下载
# ------------------------------------------------------------
#
# PROGRAM.FILE 是 Vivado 硬件器件对象上的属性，指定要下载的 bit 文件。
# PROBES.FILE 是 ILA/VIO 等 debug probes 文件；没有 ILA 时可以为空。
# program_hw_devices 是真正把 bitstream 写入 FPGA SRAM 配置存储的命令。
set_property PROGRAM.FILE $bit_file $hw_device

if {$ltx_file ne ""} {
  set_property PROBES.FILE $ltx_file $hw_device
}

puts "刷新硬件器件状态..."
catch {refresh_hw_device $hw_device}

if {$skip_program eq "1"} {
  puts "SKIP_PROGRAM=1，仅完成连接和器件选择，不执行下载。"
  amd_vu9p_disconnect_hw_manager
  puts "============================================================"
  puts "AMD VU9P CoralNPU FPGA 下载脚本检查完成"
  puts "bitstream 未下载"
  puts "============================================================"
  return
}

puts "开始下载 bitstream 到 FPGA..."
if {[catch {program_hw_devices $hw_device} result]} {
  amd_vu9p_disconnect_hw_manager
  amd_vu9p_fail "FPGA 下载失败。\n$result"
}

puts "下载完成，刷新 device 状态..."
catch {refresh_hw_device $hw_device}

# ------------------------------------------------------------
# 8. 下载后的串口观察提示
# ------------------------------------------------------------
#
# 当前最小软件会从 ROM 启动，并通过 UART1 打印：
#   coralnpu_vu9p_uart_smoke_start
#   boot_addr=0x10000000
#   uart1_base=0x40010000
#   dtcm_base=0x00010000
#   dtcm_check=...
#   alive=...
#
# UART 波特率固定为 115200，8N1，无流控。
puts "============================================================"
puts "AMD VU9P CoralNPU FPGA 下载完成"
puts "后续观察串口：115200 baud, 8N1, no flow control"
puts "预期输出包含：coralnpu_vu9p_uart_smoke_start 和周期性 alive"
puts "============================================================"

amd_vu9p_disconnect_hw_manager
