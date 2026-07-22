#!/usr/bin/env bash

# Bazel workspace status 脚本。
#
# .bazelrc 通过 --workspace_status_command 调用本文件，用来给 autogen_scm_info
# 提供稳定的构建状态键值对。上板移植目录可能是从 Windows 复制到 Linux 的普通
# 文件夹，不一定保留 .git 目录，因此本脚本不能强依赖 git。

set -euo pipefail

git_rev="unknown"
git_status="unknown"

if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git_rev="$(git rev-parse --short=12 HEAD 2>/dev/null || printf 'unknown')"
  if [ -z "$(git status --porcelain 2>/dev/null)" ]; then
    git_status="clean"
  else
    git_status="modified"
  fi
fi

printf 'STABLE_WORKSPACE_STATUS_SOURCE phine_vu9p\n'
printf 'STABLE_GIT_COMMIT %s\n' "${git_rev}"
printf 'BUILD_SCM_REVISION %s\n' "${git_rev}"
printf 'BUILD_SCM_STATUS %s\n' "${git_status}"
