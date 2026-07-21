#!/bin/bash
# Copyright 2023 Google LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");

git_rev=$(git rev-parse HEAD 2>/dev/null || true)
if [[ -z "${git_rev}" ]]; then
  git_rev="nogit"
fi

echo "CORALNPU_BUILD_GIT_VERSION ${git_rev}"
