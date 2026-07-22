# CoralNPU 矩阵核与 XIM 工具链项目约定

开始处理本工程前，先阅读 `.codex/PROJECT_MEMORY.md`、
`doc/riscv_toolchain_modification_audit_2026-07-12.md` 和
`doc/xim_phase1_interface_contract.md`。2026-07-12 审计是历史基线；当前实现
状态以项目记忆、第一阶段接口约定和
`D:\coralnpu_work\工作日志\工具链修改日志目录` 下最新日志为准。

本工程把矩阵核集成到 CoralNPU，并定义了映射到 RISC-V Custom-1/Custom-2
空间的矩阵指令。默认先做只读分析；除非用户明确要求实现或修复，不要修改
矩阵 RTL、cocotb 测试或 RISC-V 工具链源码。

参考目录 `C:\Users\ghw\Desktop\SME\coral npu集成1.0` 是只读资料源，
不得修改。其中 `指令` 目录的 XLSX/DOCX 是指令编码与行为参考。

修改版工具链：
`D:\coralnpu_work\coralnpu-main-fortoolchain\toolchain\build_scripts\riscv-gnu-toolchain`

原版对照工具链：
`D:\coralnpu_work\coralnpu-main-toolchain\riscv-gnu-toolchain.zip\xxx_ori`

## 工作日志与硬件修改门禁

- 工具链、服务器构建、ELF 对比、cocotb 验证、错误和进度统一记录到：
  `D:\coralnpu_work\工作日志\工具链修改日志目录`。
- 硬件代码修改单独记录到：
  `D:\coralnpu_work\工作日志\硬件代码修改日志目录`。
- 每轮对话结束前都要判断是否产生了应写入工作日志的新事实、修改、验证或进度。
- 修改任何硬件代码前必须反复与用户确认；未得到明确确认不得修改硬件代码。
- 用户以图片提供终端输出时，视同用户直接粘贴了输出文字；日志必须转写图片中
  可辨认的命令、输出、错误和退出码，不记录临时图片路径，也不以“见截图”代替
  工程证据。无法辨认的字符明确标为“不可辨认”，不得猜测。

## 当前第一阶段目标

使用既有指令级测试验证修改版 XIM 工具链已真正嵌入 CoralNPU 编译路径。把
当前工程中通过 XIM 助记符/内建接口编译得到的 ELF，与只读基线工程中通过
`.word` 发射同一指令得到的 ELF 做指令机器码一致性对比；随后继续使用原有
cocotb 指令测试验证新 ELF 能在原测试环境中正确运行。第一阶段不得以修改
硬件代码规避工具链、机器码或测试问题。
