# CoralNPU XIM 服务器 ZIP 交付说明

更新时间：2026-07-15

## 源码结论

当前交付源码仍以 Windows 审计工程中 `xxx_ori` 对应的固定官方提交为原始
基点，XIM 增量保存在修改版
`toolchain/build_scripts/riscv-gnu-toolchain` 的 binutils/GCC 工作树中。
`xxx_ori` 只用于 Windows 侧审计对照，不是 Linux 构建输入，因此不进入服务器
交付目录。新的工具链位置是服务器交付工程内唯一有效的源码位置。

Windows 侧当前源码契约结果为 `SUMMARY: pass=29 fail=0`。该结果证明 73 条
binutils/GCC 接口、56 条固定指令、360 条累加组合、26 条 frontdoor、正常
多指令序列，以及非发射 RTL/cocotb 基线保持一致。它表示源码已经具备送往
Linux 编译验证的条件；Linux 动态结果由服务器首次构建和回归产生。

## Windows 精简目录排除项

交付目录从 `D:\coralnpu_work\coralnpu-main-toolchain` 复制，但排除：

- `xxx_ori` 原版对照树；
- 原嵌套约 5 GiB 工具链归档；
- `backup20260712_1009_coralnpu-main-forfpga`；
- `bazel-bin`、`bazel-coralnpu-main`、`bazel-testlogs` 等旧 Bazel 输出；
- `xsim.dir`、`verdiLog` 等本机生成目录；
- 根目录历史运行 `.log` 文件。

必须保留修改版工具链内的 `.git` 和子模块 `.git` 文件。它们既记录
`xxx_ori` 基点，也被权限恢复脚本用于把 Windows ZIP 丢失的 592 个 Unix
执行位恢复为 Git 索引中的 `100755`。
构建、权限恢复和静态检查均直接使用
`toolchain/build_scripts/riscv-gnu-toolchain`，不需要服务器额外设置
`GNU_TOOLCHAIN_SRC`。

## Linux 解压和运行

普通 ZIP 可以使用，不要求 ZIP 本身保存 Unix mode。解压后执行：

```sh
cd /path/to/coralnpu-main-fortoolchain
sh toolchain/build_scripts/prepare_linux_after_zip.sh
RUN_TOOLCHAIN_TESTSUITES=1 sh toolchain/build_scripts/xim_server_regression.sh
```

第二条命令也会自动再次执行权限恢复，因此直接运行一键回归同样安全。
不要在首次验收时设置 `SKIP_TOOLCHAIN_BUILD=1` 或
`RUN_COCOTB_REGRESSION=0`。

服务器最终日志必须包含实际修改版工具链路径、Bazel repository override、
GAS/GCC/objdump 结果和 cocotb 的 single、accumulate、sequence、frontdoor、
trap injection 通过状态。
