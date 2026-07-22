"""Minimal scalar-core startup tests for MatrixRvvCoreMiniAxi."""

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, RisingEdge

from coralnpu_test_utils.backdoor import backdoor_load
from coralnpu_test_utils.sim_test_fixture import Fixture


PROGRAM_TIMEOUT_CYCLES = 1000
PROGRAM_ADDR = 0x100
NOP = 0x00000013
EBREAK = 0x00100073
MPAUSE = 0x08000073
MATH_ELF = "coralnpu_hw/tests/cocotb/math.elf"
DIAGNOSTIC_CYCLES = 100


def words_to_bytes(words):
    return np.array(words, dtype="<u4").view(np.uint8)


def uint32_value(data):
    return int(data.view(np.uint32)[0])


async def read_debug_register(core, name, address):
    try:
        value = await core.dm_read_reg(address)
        core.dut._log.info("%s=0x%08x", name, value)
        return value
    except Exception as exc:
        core.dut._log.warning("failed to read %s: %s", name, exc)
        return None


async def load_math_elf(fixture, elf_path, use_backdoor):
    if use_backdoor:
        await fixture.load_elf_and_lookup_symbols(elf_path, ["_ret"])
        return

    await fixture.core_mini_axi.reset()
    with open(elf_path, "rb") as elf_file:
        fixture.entry_point = await fixture.core_mini_axi.load_elf_axi(elf_file)
        fixture.symbols["_ret"] = fixture.core_mini_axi.lookup_symbol(
            elf_file, "_ret"
        )


async def load_raw_program(fixture, words, reverse_line=False):
    program = words_to_bytes(words)
    payload = np.flip(program) if reverse_line else program
    backdoor_load(PROGRAM_ADDR, payload)
    fixture.core_mini_axi.dut._log.info(
        "backdoor loaded raw program addr=0x%08x reverse_line=%s bytes=%s",
        PROGRAM_ADDR,
        reverse_line,
        payload.tobytes().hex(),
    )


async def run_raw_program(dut, name, words, reverse_line=False):
    fixture = await Fixture.Create(dut)
    await load_raw_program(fixture, words, reverse_line=reverse_line)
    await fixture.core_mini_axi.reset()
    await fixture.core_mini_axi.execute_from(PROGRAM_ADDR)

    for cycle in range(1, PROGRAM_TIMEOUT_CYCLES + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value) == 1:
            raise AssertionError(f"{name}: CPU fault after {cycle} cycles")
        if int(dut.io_halted.value) == 1:
            dut._log.info("%s: CPU halted after %d cycles", name, cycle)
            return

    dpc = None
    try:
        await fixture.core_mini_axi.dm_request_halt()
        await fixture.core_mini_axi.dm_wait_for_halted()
        dpc = await fixture.core_mini_axi.dm_read_reg(0x7B1)
    except Exception as exc:
        dut._log.warning("%s: debug halt/read dpc failed: %s", name, exc)

    dpc_text = "unavailable" if dpc is None else f"0x{dpc:08x}"
    raise AssertionError(
        f"{name}: timeout after {PROGRAM_TIMEOUT_CYCLES} cycles; dpc={dpc_text}"
    )


@cocotb.test()
async def core_mini_matrix_scalar_addi_smoke(dut):
    """Check that ordinary scalar instructions execute and halt via MPAUSE."""
    await run_raw_program(
        dut,
        "scalar_addi",
        [
            0x00100093,  # addi x1, x0, 1
            0x00108113,  # addi x2, x1, 1
            MPAUSE,
            NOP,
        ],
    )


@cocotb.test()
async def core_mini_matrix_scalar_csr_smoke(dut):
    """Check the first CSR instruction used by the Coral NPU CRT."""
    await run_raw_program(
        dut,
        "scalar_csr",
        [
            0xB0205073,  # csrrwi x0, minstret, 0
            MPAUSE,
            NOP,
            NOP,
        ],
    )


@cocotb.test()
async def core_mini_matrix_scalar_reversed_line_smoke(dut):
    """Confirm whether the ITCM fetch path reverses each 128-bit line."""
    await run_raw_program(
        dut,
        "scalar_reversed_line",
        [
            0x00100093,  # addi x1, x0, 1
            0x00108113,  # addi x2, x1, 1
            MPAUSE,
            NOP,
        ],
        reverse_line=True,
    )


async def run_math_startup_diagnostic(dut, use_backdoor):
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(MATH_ELF)
    assert elf_path is not None, f"runfile not found: {MATH_ELF}"

    loader = "backdoor" if use_backdoor else "frontdoor"
    await load_math_elf(fixture, elf_path, use_backdoor)
    await fixture.core_mini_axi.reset()

    initial_ret = uint32_value(await fixture.read_word("_ret"))
    dut._log.info(
        "math startup (%s): entry=0x%08x _ret=0x%08x",
        loader,
        fixture.entry_point,
        initial_ret,
    )

    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    await ClockCycles(dut.io_aclk, DIAGNOSTIC_CYCLES)

    halted = int(dut.io_halted.value)
    fault = int(dut.io_fault.value)
    wfi = int(dut.io_wfi.value)
    status = uint32_value(await fixture.core_mini_axi.read_word(0x30008))
    current_ret = uint32_value(await fixture.read_word("_ret"))
    dut._log.info(
        "after %d cycles: halted=%d fault=%d wfi=%d status=0x%08x "
        "_ret=0x%08x",
        DIAGNOSTIC_CYCLES,
        halted,
        fault,
        wfi,
        status,
        current_ret,
    )

    if halted:
        assert fault == 0, "math ELF halted with io_fault asserted"
        assert current_ret == 0, (
            f"math ELF returned failure: _ret=0x{current_ret:08x}"
        )
        return

    debug_halted = False
    try:
        await fixture.core_mini_axi.dm_request_halt()
        await fixture.core_mini_axi.dm_wait_for_halted()
        debug_halted = True
    except Exception as exc:
        dut._log.warning("debug halt failed: %s", exc)

    register_values = {}
    if debug_halted:
        for name, address in (
            ("dcsr", 0x7B0),
            ("dpc", 0x7B1),
            ("mepc", 0x341),
            ("mcause", 0x342),
            ("mtval", 0x343),
            ("mcycle", 0xB00),
            ("minstret", 0xB02),
        ):
            register_values[name] = await read_debug_register(
                fixture.core_mini_axi, name, address
            )

    details = " ".join(
        f"{name}={'unavailable' if value is None else f'0x{value:08x}'}"
        for name, value in register_values.items()
    )
    raise AssertionError(
        f"math ELF did not halt using {loader}: "
        f"fault={fault} wfi={wfi} status=0x{status:08x} "
        f"_ret_initial=0x{initial_ret:08x} _ret_current=0x{current_ret:08x} "
        f"debug_halted={debug_halted} {details}"
    )


@cocotb.test()
async def core_mini_matrix_math_startup_diagnostic(dut):
    """Diagnose Matrix-enabled startup using backdoor-loaded official ELF."""
    await run_math_startup_diagnostic(dut, use_backdoor=True)


@cocotb.test()
async def core_mini_matrix_math_frontdoor_diagnostic(dut):
    """Run the same official ELF through AXI loading for an A/B comparison."""
    await run_math_startup_diagnostic(dut, use_backdoor=False)
