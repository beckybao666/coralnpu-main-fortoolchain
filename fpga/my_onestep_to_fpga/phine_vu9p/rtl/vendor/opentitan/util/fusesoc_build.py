#!/usr/bin/env python3
# Copyright lowRISC contributors (OpenTitan project).
# Licensed under the Apache License, Version 2.0, see LICENSE for details.
# SPDX-License-Identifier: Apache-2.0
r"""Command-line tool to add the calling interpreter to fusesoc's PATH, so it
is used for generators.
"""


import os
import sys
from fusesoc.main import main

if __name__ == "__main__":
    # First, ensure the calling interpreter is on the PATH first, so any
    # generators asking /usr/bin/env for python3 will use the same version.
    path_env = os.environ["PATH"]
    if path_env is not None:
        path_env = ":" + path_env
    path_env = os.path.dirname(sys.executable) + path_env


    # Resolve relative PATH entries to absolute paths so that tools remain
    # findable after FuseSoC changes the working directory.
    path_entries = path_env.split(":")
    path_entries = [os.path.abspath(p) if p and not os.path.isabs(p) else p
                    for p in path_entries]
    os.environ["PATH"] = ":".join(path_entries)

    # Resolve relative VERILATOR and VERILATOR_ROOT paths to absolute.
    for var in ("VERILATOR", "VERILATOR_ROOT"):
        val = os.environ.get(var)
        if val and not os.path.isabs(val):
            os.environ[var] = os.path.abspath(val)

    # Start fusesoc
    rc = main()
    sys.exit(rc)
