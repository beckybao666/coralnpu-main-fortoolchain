# ============================================================
# AMD VU9P CoralNPU Vivado 工程创建入口脚本
# ============================================================
#
# 这个脚本是 amd_vu9p 上板工程的第一个 Vivado 入口文件。
# 它负责按固定目录结构创建或打开 Vivado project，然后调用
# add_vivado_sources.tcl，把已经准备好的 RTL、vendor、generated RTL 和 XDC
# 统一加入工程。
#
# 重要约束：
# 1. 不允许写死本机用户目录、盘符目录或其他机器相关路径。
# 2. 工程输出目录必须由脚本所在目录相对推导。
# 3. Vivado 工程统一创建在本脚本的 ../pro 目录下。
# 4. 后续新增脚本也保持这种写法：先解释目的，再解释 Tcl 语法，
#    最后说明这条命令在 FPGA 上板流程中的作用。
#
# 推荐运行方式：
# 在 Vivado Tcl Console 中执行：
#   source scripts/create_vivado_project.tcl
#
# 或在命令行中执行：
#   vivado -mode batch -source scripts/create_vivado_project.tcl
#
# 上面两种方式都要求当前工作目录位于 amd_vu9p 工程目录内。
# 即使当前工作目录不同，本脚本仍会通过 [info script] 找到脚本自身位置，
# 再从脚本位置推导 ../pro，因此不会依赖用户机器上的绝对路径。

# ------------------------------------------------------------
# 第 1 步：取得脚本所在目录
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - set name value
#   表示创建或更新一个变量，变量名是 name，变量值是 value。
#
# - [命令 参数]
#   Tcl 中的方括号表示“先执行方括号里的命令，再把结果替换到当前位置”。
#   这类似很多语言里的函数调用返回值。
#
# - info script
#   返回当前正在执行的 Tcl 脚本文件路径。
#
# - file dirname <path>
#   取出一个文件路径所在的目录。
#
# - file normalize <path>
#   把路径规整成 Vivado/Tcl 更容易处理的规范形式。
#
# 上板含义：
# 后续所有工程路径都从 script_dir 推导，保证 amd_vu9p 目录复制到别的机器后，
# 脚本仍然能找到 rtl、constraints、ip、software、pro 等相邻目录。
set script_dir [file normalize [file dirname [info script]]]

# ------------------------------------------------------------
# 第 2 步：推导工程根目录和 Vivado project 输出目录
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - file join a b c
#   按当前操作系统的路径规则拼接目录。
#   不要手写 "/" 或 "\\"，这样可以减少 Windows/Linux 路径差异。
#
# - ".."
#   表示上一级目录。
#   当前脚本位于 amd_vu9p/scripts，所以 script_dir/.. 就是 amd_vu9p。
#
# 路径关系：
#   amd_vu9p/
#     scripts/create_vivado_project.tcl
#     pro/
#     rtl/
#     constraints/
#     ip/
#     software/
#
# 上板含义：
# project_root 是本上板工程根目录。
# project_dir 是 Vivado 生成 .xpr、runs、cache 等工程文件的地方。
# 按要求，它必须是脚本目录的 ../pro。
set project_root [file normalize [file join $script_dir ".."]]
set project_dir  [file normalize [file join $script_dir ".." "pro"]]

# ------------------------------------------------------------
# 第 3 步：设置 Vivado 工程名
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - 变量引用使用 $name。
#   例如后面使用 $project_name 时，Tcl 会把它替换成这里设置的字符串。
#
# 上板含义：
# project_name 会成为 Vivado 工程名，也会生成 amd_vu9p_coralnpu.xpr。
set project_name "amd_vu9p_coralnpu"

# ------------------------------------------------------------
# 第 4 步：设置 FPGA 器件型号
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - if {条件} {分支1} else {分支2}
#   Tcl 的 if 条件和代码块都使用花括号包起来。
#
# - info exists ::env(FPGA_PART)
#   判断环境变量 FPGA_PART 是否存在。
#
# - $::env(FPGA_PART)
#   读取名为 FPGA_PART 的环境变量。
#
# - ne
#   Tcl 中的字符串“不等于”比较。
#
# 上板含义：
# FPGA part 决定 Vivado 针对哪一颗器件综合和实现。
# 这里允许通过环境变量 FPGA_PART 覆盖默认值，方便以后换成实际 VU9P 板卡型号。
#
# VCU118 官方文档说明：
# - VCCINT = 0.85V 时使用 xcvu9p-flga2104-2L-e。
# - VCCINT = 0.72V 时使用 xcvu9p-flga2104-2LV-e。
#
# 当前先默认使用 0.85V 对应的 xcvu9p-flga2104-2L-e。
# 如果你的板卡经 System Controller 或 SYSMON 确认为 0.72V，
# 可以在运行 Vivado 前设置环境变量 FPGA_PART=xcvu9p-flga2104-2LV-e。
if {[info exists ::env(FPGA_PART)] && $::env(FPGA_PART) ne ""} {
  set fpga_part $::env(FPGA_PART)
} else {
  set fpga_part "xcvu9p-flga2104-2L-e"
}

# ------------------------------------------------------------
# 第 5 步：定义本工程的主要输入目录
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - 这里没有立即读取文件，只是把目录路径保存到变量中。
# - add_sources_script 后续会传给 source 命令，由完整收源脚本统一调用 Vivado
#   的 add_files、set_property、update_compile_order 等命令。
#
# 上板含义：
# rtl_dir            放可综合 RTL，例如 rtl/board/chip_vu9p.sv。
# constraints_dir    放 VU9P 板卡 XDC 约束，例如 vu9p.xdc。
# add_sources_script 是完整收源脚本入口。
# 本脚本不再手工 add_files 单个 RTL 或 XDC，避免工程入口和收源清单分叉。
set rtl_dir         [file join $project_root "rtl"]
set constraints_dir [file join $project_root "constraints"]
set add_sources_script [file join $script_dir "add_vivado_sources.tcl"]

# ------------------------------------------------------------
# 第 6 步：确保 ../pro 工程目录存在
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - file mkdir <dir>
#   如果目录不存在就创建；如果目录已经存在，不会报错。
#
# - "${project_name}.xpr"
#   双引号允许变量替换。
#   花括号 ${project_name} 用来明确变量名边界，然后拼接 .xpr 后缀。
#
# 上板含义：
# Vivado project 的 .xpr 文件会放在 ../pro 下。
# xpr_path 用于判断是创建新工程，还是打开已有工程。
file mkdir $project_dir
set xpr_path [file join $project_dir "${project_name}.xpr"]

# ------------------------------------------------------------
# 第 7 步：打印当前脚本推导出的工程信息
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - puts <string>
#   向 Vivado Tcl Console 打印一行文本。
#
# 上板含义：
# 这些输出是最早期的路径自检信息。
# 如果 Vivado 后续找不到 RTL、XDC 或工程目录，应先查看这里打印的路径是否正确。
puts "============================================================"
puts "AMD VU9P CoralNPU Vivado 工程创建"
puts "脚本目录       : $script_dir"
puts "工程根目录     : $project_root"
puts "Vivado 输出目录: $project_dir"
puts "RTL 目录       : $rtl_dir"
puts "约束目录       : $constraints_dir"
puts "收源脚本       : $add_sources_script"
puts "工程名称       : $project_name"
puts "FPGA 器件      : $fpga_part"
puts "============================================================"

# ------------------------------------------------------------
# 第 8 步：创建或打开 Vivado 工程
# ------------------------------------------------------------
#
# Tcl 语法说明：
# - file exists <path>
#   判断某个文件或目录是否存在。
#
# - open_project <xpr>
#   打开已经存在的 Vivado 工程。
#
# - create_project <name> <dir> -part <part>
#   创建新的 Vivado 工程。
#   <name> 是工程名，<dir> 是工程目录，-part 指定 FPGA 器件。
#
# 上板含义：
# 第一次运行脚本时，../pro 里没有 .xpr，所以会创建工程。
# 以后重复运行时，如果 .xpr 已经存在，就打开已有工程，便于继续追加文件。
if {[file exists $xpr_path]} {
  puts "检测到已有工程，正在打开: $xpr_path"
  open_project $xpr_path
} else {
  puts "未检测到已有工程，正在 ../pro 下创建新工程"
  create_project $project_name $project_dir -part $fpga_part
}

# ------------------------------------------------------------
# 第 9 步：设置工程基础属性
# ------------------------------------------------------------
#
# Tcl/Vivado 语法说明：
# - current_project
#   返回当前已经打开或创建的 Vivado 工程对象。
#
# - set_property <属性名> <属性值> <对象>
#   给 Vivado 工程、文件集、IP 或 run 设置属性。
#
# 上板含义：
# target_language 设置为 Verilog，是因为当前工程的顶层和大部分硬件文件
# 使用 Verilog/SystemVerilog。
#
# default_lib 设置为 work，这是 Vivado 默认逻辑库，适合当前早期工程。
set_property target_language Verilog [current_project]
set_property default_lib work [current_project]

# ------------------------------------------------------------
# 第 10 步：调用完整收源脚本
# ------------------------------------------------------------
#
# Tcl/Vivado 语法说明：
# - source <script>
#   在当前 Tcl 解释器中执行另一个 Tcl 脚本。
#   这里不是启动一个新进程，而是在当前已经打开的 Vivado project 上继续操作。
#
# - file exists <path>
#   判断文件是否存在。
#
# - error <message>
#   主动终止脚本，并把错误信息打印到 Vivado Tcl Console。
#
# 上板含义：
# create_vivado_project.tcl 只负责工程生命周期：
#   1. 根据脚本相对路径定位 amd_vu9p；
#   2. 在 ../pro 下创建或打开 Vivado project；
#   3. 设置器件型号与工程基础属性；
#   4. 调用 add_vivado_sources.tcl 完成完整收源。
#
# add_vivado_sources.tcl 才负责文件集合：
#   - rtl/board/chip_vu9p.sv；
#   - rtl/soc/ 下的 SoC wrapper；
#   - rtl/ip/ 下的本地 IP；
#   - rtl/generated/CoralNPUChiselSubsystem.sv；
#   - rtl/vendor/ 下由 Bazel 落位的 vendor RTL；
#   - constraints/vu9p.xdc；
#   - top = chip_vu9p。
#
# 这样分工后，后续如果增加或调整 RTL 文件，只改 add_vivado_sources.tcl，
# 不需要在工程创建脚本里再维护一份重复清单。
if {![file exists $add_sources_script]} {
  error "缺少完整收源脚本：$add_sources_script"
}

puts "调用完整收源脚本: $add_sources_script"
source $add_sources_script

# ------------------------------------------------------------
# 第 11 步：保存 Vivado 工程
# ------------------------------------------------------------
#
# Tcl/Vivado 语法说明：
# - save_project
#   保存当前打开的 Vivado 工程。
#
# 上板含义：
# 运行到这里，说明工程已经被创建或打开，并且 add_vivado_sources.tcl
# 已经完成当前阶段的完整收源、顶层设置和 XDC 加入。
#
# 如果在 source add_vivado_sources.tcl 时失败，通常说明以下文件还没有准备好：
#   - rtl/generated/CoralNPUChiselSubsystem.sv；
#   - rtl/vendor/opentitan/；
#   - rtl/vendor/ispyocto/；
#   - rtl/vendor/common_cells/、rtl/vendor/cvfpu/、rtl/vendor/fpu_div_sqrt_mvp/；
# 此时应先在 Linux 服务器上运行 scripts/linux_generate_chisel_subsystem.sh，
# 再重新运行本工程创建脚本。
save_project
puts "Vivado 工程创建脚本执行完成。"
