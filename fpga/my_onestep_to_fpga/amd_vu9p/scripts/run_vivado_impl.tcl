# ============================================================
# AMD VU9P CoralNPU Vivado 综合实现脚本
# ============================================================
#
# 本脚本参考原工程 fpga/chip_nexus.core 与 Vivado hook 的组织方式：
#   - chip_nexus.core 里由 FuseSoC/Vivado 管理 synth target；
#   - vivado_setup_hooks.tcl 在 Vivado run 开始前设置综合消息策略；
#   - vivado_pre_opt_hooks.tcl 在 opt_design 前执行板级检查和布局约束；
#   - vivado_hook_write_bitstream_post.tcl 在 bitstream 后做后处理。
#
# 当前 amd_vu9p 工程不再通过 FuseSoC 自动生成 Vivado 工程，因此这里把这些阶段
# 改写成一个清晰、可单独执行、可教学阅读的 Tcl 脚本：
#   1. 调用 create_vivado_project.tcl 创建或打开 ../pro 工程；
#   2. 由 create_vivado_project.tcl 间接调用 add_vivado_sources.tcl 完成收源；
#   3. 配置 Vivado 消息策略；
#   4. 启动 synth_1；
#   5. 打开综合结果并生成综合报告；
#   6. 启动 impl_1 到 write_bitstream；
#   7. 打开实现结果并生成实现报告；
#   8. 复制 .bit，并可选转换 .bin。
#
# 使用方式：
#   在 amd_vu9p 目录下执行：
#     vivado -mode batch -source scripts/run_vivado_impl.tcl
#
# 或在 Vivado Tcl Console 中执行：
#     source scripts/run_vivado_impl.tcl
#
# 运行前必须先在 Linux 服务器上完成：
#     ./scripts/linux_generate_chisel_subsystem.sh
#
# 因为完整收源依赖以下生成/展开结果：
#   - rtl/generated/CoralNPUChiselSubsystem.sv
#   - rtl/vendor/opentitan/
#   - rtl/vendor/ispyocto/
#   - rtl/vendor/common_cells/
#   - rtl/vendor/cvfpu/
#   - rtl/vendor/fpu_div_sqrt_mvp/

# ------------------------------------------------------------
# 1. 路径推导
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - [info script] 返回当前正在执行的 Tcl 脚本路径。
# - file dirname 取得脚本所在目录。
# - file join 用平台无关方式拼接路径。
# - file normalize 把路径规整成 Vivado 更稳定处理的形式。
#
# 上板含义：
# 该脚本可能在 Windows Vivado Tcl Console、Linux batch shell 或服务器构建环境中运行，
# 所以不能写死 C:、D:、/home/user 等绝对路径。
set script_dir   [file normalize [file dirname [info script]]]
set project_root [file normalize [file join $script_dir ".."]]

set create_project_script [file join $script_dir "create_vivado_project.tcl"]
set reports_dir           [file join $project_root "reports"]
set checkpoints_dir       [file join $project_root "checkpoints"]
set bitstream_dir         [file join $project_root "bitstream"]

# ------------------------------------------------------------
# 2. 通用辅助过程
# ------------------------------------------------------------
#
# proc 是 Tcl 的过程定义语法：
#   proc 过程名 {参数列表} {过程体}
#
# 这里把常用动作封装成小过程，避免后续综合、实现、报告、复制 bitstream 时
# 重复写相同的错误处理。
proc amd_vu9p_fail {message} {
  error "AMD_VU9P_IMPL_ERROR: $message"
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

proc amd_vu9p_get_env_or_default {name default_value} {
  # info exists ::env(NAME) 用于判断环境变量是否存在。
  # 这样可以让脚本默认能跑，同时允许服务器构建时用环境变量覆盖参数。
  if {[info exists ::env($name)] && $::env($name) ne ""} {
    return $::env($name)
  }
  return $default_value
}

proc amd_vu9p_mkdir {dir purpose} {
  set normalized [file normalize $dir]
  file mkdir $normalized
  puts "准备目录: $normalized"
  puts "目录用途: $purpose"
  return $normalized
}

proc amd_vu9p_run_report {description command_list} {
  # command_list 是一个 Tcl list，例如：
  #   [list report_utilization -file xxx.rpt]
  #
  # uplevel #0 表示在全局 Tcl 层级执行这个命令列表。
  # catch 用于捕获报告命令失败，避免非关键报告失败直接吞掉真实错误信息。
  puts "生成报告: $description"
  if {[catch {uplevel #0 $command_list} result]} {
    puts "WARNING: 报告生成失败: $description"
    puts "WARNING: $result"
  }
}

proc amd_vu9p_check_run_status {run_name expected_keyword} {
  set run_obj [get_runs $run_name]
  if {[llength $run_obj] == 0} {
    amd_vu9p_fail "找不到 Vivado run：$run_name"
  }

  set status [get_property STATUS $run_obj]
  puts "Vivado run 状态: $run_name -> $status"

  if {![regexp -nocase $expected_keyword $status]} {
    amd_vu9p_fail "Vivado run 未达到期望状态。\nrun：$run_name\n状态：$status\n期望关键字：$expected_keyword"
  }
}

proc amd_vu9p_open_run_for_report {run_name} {
  # close_design 在当前没有打开 design 时可能报错，因此用 catch 包起来。
  catch {close_design}

  puts "打开 Vivado run 结果用于生成报告: $run_name"
  if {[catch {open_run $run_name} result]} {
    amd_vu9p_fail "无法打开 run 结果：$run_name\n$result"
  }
}

proc amd_vu9p_find_single_file {dir pattern purpose} {
  set matches [glob -nocomplain -types f -directory $dir $pattern]
  if {[llength $matches] == 0} {
    amd_vu9p_fail "没有找到文件。\n目录：$dir\n匹配：$pattern\n用途：$purpose"
  }
  if {[llength $matches] > 1} {
    puts "WARNING: 找到多个候选文件，将使用字典序第一个。"
    foreach path [lsort -dictionary $matches] {
      puts "  候选: $path"
    }
  }
  return [lindex [lsort -dictionary $matches] 0]
}

proc amd_vu9p_copy_file {src dst description} {
  set normalized_src [amd_vu9p_require_file $src $description]
  file copy -force $normalized_src $dst
  puts "复制文件: $description"
  puts "  源文件: $normalized_src"
  puts "  目标  : $dst"
}

# ------------------------------------------------------------
# 3. 读取可调运行参数
# ------------------------------------------------------------
#
# 环境变量说明：
# - VIVADO_JOBS
#   Vivado 并行任务数，默认 8。
#
# - RESET_RUNS
#   是否在启动前 reset_run synth_1/impl_1。
#   默认 0，表示尽量复用已有工程状态。
#   设置为 1 时会清理 run 结果后重新综合实现。
#
# - WRITE_BIN
#   是否把 bitstream 转成 BIN 文件。
#   默认 1。
#
# 上板含义：
# 第一阶段主要目标是闭合综合实现链路。默认不 reset 可以避免误删已有中间结果；
# 真正需要干净构建时，在命令行前设置 RESET_RUNS=1 即可。
set vivado_jobs [amd_vu9p_get_env_or_default "VIVADO_JOBS" "8"]
set reset_runs  [amd_vu9p_get_env_or_default "RESET_RUNS" "0"]
set write_bin   [amd_vu9p_get_env_or_default "WRITE_BIN" "1"]

puts "============================================================"
puts "AMD VU9P CoralNPU Vivado 综合实现"
puts "脚本目录       : $script_dir"
puts "工程根目录     : $project_root"
puts "工程创建脚本   : $create_project_script"
puts "报告目录       : $reports_dir"
puts "检查点目录     : $checkpoints_dir"
puts "bitstream 目录 : $bitstream_dir"
puts "VIVADO_JOBS    : $vivado_jobs"
puts "RESET_RUNS     : $reset_runs"
puts "WRITE_BIN      : $write_bin"
puts "============================================================"

# ------------------------------------------------------------
# 4. 准备输出目录
# ------------------------------------------------------------
#
# 上板含义：
# Vivado 自身的 .runs、.cache、.hw 等目录仍放在 ../pro 内。
# 本脚本额外把关键交付物复制到 amd_vu9p 根目录下：
#   reports/     便于人工阅读综合实现结果；
#   checkpoints/ 便于后续重新打开设计调试；
#   bitstream/   便于下载上板或复制到服务器发布目录。
set reports_dir     [amd_vu9p_mkdir $reports_dir "综合与实现报告"]
set checkpoints_dir [amd_vu9p_mkdir $checkpoints_dir "综合与实现 DCP 检查点"]
set bitstream_dir   [amd_vu9p_mkdir $bitstream_dir "bit/bin 上板产物"]

# ------------------------------------------------------------
# 5. 创建或打开 Vivado 工程，并完成完整收源
# ------------------------------------------------------------
#
# create_vivado_project.tcl 内部会：
#   1. 在 ../pro 下创建或打开 amd_vu9p_coralnpu.xpr；
#   2. 设置 FPGA part；
#   3. source add_vivado_sources.tcl；
#   4. 设置 top = chip_vu9p；
#   5. 保存工程。
set create_project_script [amd_vu9p_require_file $create_project_script "Vivado 工程创建入口脚本"]

puts "调用工程创建入口脚本: $create_project_script"
source $create_project_script

# ------------------------------------------------------------
# 6. 基础工程状态检查
# ------------------------------------------------------------
#
# current_project、get_runs、get_filesets 都是 Vivado Tcl 命令。
# 普通 tclsh 不认识这些命令，因此本脚本必须在 Vivado 中执行。
if {[catch {current_project} vivado_project]} {
  amd_vu9p_fail "没有检测到 Vivado project。请在 Vivado 中运行本脚本。"
}

set top_name [get_property top [get_filesets sources_1]]
if {$top_name eq ""} {
  amd_vu9p_fail "sources_1 没有设置 top。请检查 add_vivado_sources.tcl 是否成功执行。"
}

puts "当前 Vivado project: [get_property NAME [current_project]]"
puts "当前综合顶层       : $top_name"

if {[llength [get_runs synth_1]] == 0} {
  amd_vu9p_fail "当前工程没有 synth_1。请检查 Vivado project 是否正常创建。"
}

if {[llength [get_runs impl_1]] == 0} {
  amd_vu9p_fail "当前工程没有 impl_1。请检查 Vivado project 是否正常创建。"
}

# ------------------------------------------------------------
# 7. 设置 Vivado 消息策略
# ------------------------------------------------------------
#
# 原工程 vivado_setup_hooks.tcl 做过同样设置：
#   set_msg_config -id {[Synth 8-4445]} -new_severity ERROR
#
# 含义：
# 如果综合中出现 $readmemh 找不到初始化文件，Vivado 默认可能只是 warning。
# 对 FPGA 上板而言，初始化文件缺失会导致 ROM/存储内容不可信，因此应升级为 ERROR。
puts "设置 Vivado 消息策略：readmemh 找不到文件时升级为 ERROR"
set_msg_config -id {[Synth 8-4445]} -new_severity ERROR

# ------------------------------------------------------------
# 8. 更新编译顺序并可选 reset runs
# ------------------------------------------------------------
#
# update_compile_order 会让 Vivado 根据 package、module 引用关系重新排序源文件。
# add_vivado_sources.tcl 已经做过一次，这里再做一次作为实现前自检。
puts "刷新 Vivado 编译顺序"
update_compile_order -fileset sources_1

if {$reset_runs eq "1"} {
  puts "RESET_RUNS=1，清理 synth_1/impl_1 既有结果"
  reset_run synth_1
  reset_run impl_1
} else {
  puts "RESET_RUNS!=1，保留已有 run 结果，Vivado 将按工程状态决定是否增量执行"
}

# ------------------------------------------------------------
# 9. 启动综合 synth_1
# ------------------------------------------------------------
#
# launch_runs synth_1：
#   启动 Vivado 项目模式下的综合 run。
#
# wait_on_run synth_1：
#   阻塞等待综合完成。
#
# -jobs $vivado_jobs：
#   指定 Vivado 可以并行使用的任务数。
puts "============================================================"
puts "开始综合: synth_1"
puts "============================================================"
launch_runs synth_1 -jobs $vivado_jobs
wait_on_run synth_1
amd_vu9p_check_run_status synth_1 {Complete}

# ------------------------------------------------------------
# 10. 打开综合结果并生成综合报告
# ------------------------------------------------------------
amd_vu9p_open_run_for_report synth_1

set synth_util_rpt   [file join $reports_dir "post_synth_utilization.rpt"]
set synth_timing_rpt [file join $reports_dir "post_synth_timing_summary.rpt"]
set synth_drc_rpt    [file join $reports_dir "post_synth_drc.rpt"]
set synth_method_rpt [file join $reports_dir "post_synth_methodology.rpt"]
set synth_dcp        [file join $checkpoints_dir "post_synth.dcp"]

amd_vu9p_run_report "综合后资源报告" \
  [list report_utilization -hierarchical -file $synth_util_rpt]

amd_vu9p_run_report "综合后时序摘要" \
  [list report_timing_summary -delay_type max -max_paths 20 -warn_on_violation -file $synth_timing_rpt]

amd_vu9p_run_report "综合后 DRC 报告" \
  [list report_drc -file $synth_drc_rpt]

amd_vu9p_run_report "综合后 methodology 报告" \
  [list report_methodology -file $synth_method_rpt]

puts "写出综合后 DCP: $synth_dcp"
write_checkpoint -force $synth_dcp

# ------------------------------------------------------------
# 11. 启动实现 impl_1 并写 bitstream
# ------------------------------------------------------------
#
# -to_step write_bitstream 表示让 impl_1 一直执行到 bitstream 生成完成。
# Vivado 会按顺序执行 opt_design、place_design、route_design、write_bitstream。
puts "============================================================"
puts "开始实现并生成 bitstream: impl_1"
puts "============================================================"
catch {close_design}

launch_runs impl_1 -to_step write_bitstream -jobs $vivado_jobs
wait_on_run impl_1
amd_vu9p_check_run_status impl_1 {Complete}

# ------------------------------------------------------------
# 12. 打开实现结果并生成实现报告
# ------------------------------------------------------------
amd_vu9p_open_run_for_report impl_1

set impl_util_rpt       [file join $reports_dir "post_impl_utilization.rpt"]
set impl_timing_rpt     [file join $reports_dir "post_impl_timing_summary.rpt"]
set impl_drc_rpt        [file join $reports_dir "post_impl_drc.rpt"]
set impl_route_rpt      [file join $reports_dir "post_impl_route_status.rpt"]
set impl_power_rpt      [file join $reports_dir "post_impl_power.rpt"]
set impl_clock_util_rpt [file join $reports_dir "post_impl_clock_utilization.rpt"]
set impl_io_rpt         [file join $reports_dir "post_impl_io.rpt"]
set impl_dcp            [file join $checkpoints_dir "post_impl.dcp"]

amd_vu9p_run_report "实现后资源报告" \
  [list report_utilization -hierarchical -file $impl_util_rpt]

amd_vu9p_run_report "实现后时序摘要" \
  [list report_timing_summary -delay_type max -max_paths 50 -warn_on_violation -file $impl_timing_rpt]

amd_vu9p_run_report "实现后 DRC 报告" \
  [list report_drc -file $impl_drc_rpt]

amd_vu9p_run_report "布线状态报告" \
  [list report_route_status -file $impl_route_rpt]

amd_vu9p_run_report "功耗估计报告" \
  [list report_power -file $impl_power_rpt]

amd_vu9p_run_report "时钟资源报告" \
  [list report_clock_utilization -file $impl_clock_util_rpt]

amd_vu9p_run_report "IO 约束与管脚报告" \
  [list report_io -file $impl_io_rpt]

puts "写出实现后 DCP: $impl_dcp"
write_checkpoint -force $impl_dcp

# ------------------------------------------------------------
# 13. 复制 bitstream 产物
# ------------------------------------------------------------
#
# Vivado 项目模式下，bit 文件通常位于：
#   ../pro/amd_vu9p_coralnpu.runs/impl_1/chip_vu9p.bit
#
# 不直接假设文件名，是为了防止后续顶层模块名变化时脚本静默失败。
set impl_run_dir [get_property DIRECTORY [get_runs impl_1]]
set impl_run_dir [amd_vu9p_require_dir $impl_run_dir "Vivado impl_1 run 输出目录"]

set generated_bit [amd_vu9p_find_single_file $impl_run_dir "*.bit" "Vivado 生成的 bitstream"]
set output_bit [file join $bitstream_dir "${top_name}.bit"]

amd_vu9p_copy_file $generated_bit $output_bit "上板 bitstream"

# Vivado 可能在启用 ILA/VIO 等 debug core 时生成 .ltx。
# 当前最小系统未必会生成该文件，所以这里是可选复制。
set ltx_candidates [glob -nocomplain -types f -directory $impl_run_dir "*.ltx"]
if {[llength $ltx_candidates] > 0} {
  set generated_ltx [lindex [lsort -dictionary $ltx_candidates] 0]
  set output_ltx [file join $bitstream_dir "${top_name}.ltx"]
  amd_vu9p_copy_file $generated_ltx $output_ltx "Vivado debug probes ltx"
} else {
  puts "未发现 .ltx 文件；当前设计可能未使用 ILA/VIO debug core。"
}

# ------------------------------------------------------------
# 14. 可选生成 BIN 文件
# ------------------------------------------------------------
#
# write_cfgmem 用于把 .bit 转成可由板级工具或 flash 流程使用的 .bin。
# 原工程 post-bitstream hook 中也使用 write_cfgmem 生成 chip_nexus.bin。
#
# 注意：
# 当前路径中可能包含空格或中文字符。为了避免 write_cfgmem 的 -loadbit
# 字符串内部再次解析路径导致问题，这里先 cd 到 bitstream 目录，再使用相对路径。
if {$write_bin eq "1"} {
  set old_dir [pwd]
  cd $bitstream_dir

  set local_bit "./${top_name}.bit"
  set local_bin "${top_name}.bin"

  puts "生成 BIN 文件: [file join $bitstream_dir $local_bin]"
  if {[catch {write_cfgmem -format BIN -disablebitswap -loadbit "up 0x0 $local_bit" -file $local_bin -force} result]} {
    cd $old_dir
    amd_vu9p_fail "write_cfgmem 失败。\n$result"
  }

  cd $old_dir
} else {
  puts "WRITE_BIN!=1，跳过 BIN 文件生成。"
}

# ------------------------------------------------------------
# 15. 保存工程并结束
# ------------------------------------------------------------
#
# 到这里说明：
#   - 综合已完成；
#   - 实现已完成；
#   - bitstream 已生成并复制；
#   - 报告已写入 reports/；
#   - DCP 已写入 checkpoints/。
save_project

puts "============================================================"
puts "AMD VU9P CoralNPU Vivado 综合实现完成"
puts "报告目录       : $reports_dir"
puts "检查点目录     : $checkpoints_dir"
puts "bitstream 目录 : $bitstream_dir"
puts "bit 文件       : $output_bit"
if {$write_bin eq "1"} {
  puts "bin 文件       : [file join $bitstream_dir ${top_name}.bin]"
}
puts "============================================================"
