"""Frontdoor LOAD ZRF test using real DTCM data."""

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


MATRIX_LSU_LOAD_ZRF_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/matrix_lsu_load_zrf_dtc.elf"
)
MATRIX_LSU_LOAD_ZRF_SYMBOLS = [
    "matrix_lsu_load_zrf_status",
]

SOURCE_ADDR = 0x00015000
DEST_ZREG = 4
ZRF_BYTES = 64
EXEC_TIMEOUT_CYCLES = 20000
RETIRE_TIMEOUT_CYCLES = 20000


def load_zrf_pattern():
    return np.array([(idx * 17 + 0x23) & 0xFF for idx in range(ZRF_BYTES)], dtype=np.uint8)


def bytes_to_le_int(data):
    value = 0
    for idx, byte in enumerate(bytes(data)):
        value |= int(byte) << (idx * 8)
    return value


async def read_status(fixture):
    data = await fixture.read_word("matrix_lsu_load_zrf_status")
    return int(data.view(np.uint32)[0])


def status_stage(status):
    return {
        0x0000: "program did not enter main or status not written",
        0x1000: "entered main, before MLIM",
        0x1100: "MLIM finished, before ZLDR",
        0x2000: "ZLDR finished, before MPAUSE/halt",
    }.get(status, "unknown status value")


def find_signals_by_name(root, signal_name, max_depth=12):
    matches = []

    def walk(handle, depth):
        if depth < 0:
            return
        try:
            children = list(handle)
        except TypeError:
            return
        except Exception:
            return
        for child in children:
            if getattr(child, "_name", "") == signal_name:
                matches.append(child)
            walk(child, depth - 1)

    walk(root, max_depth)
    return matches


def single_signal(root, signal_name):
    matches = find_signals_by_name(root, signal_name)
    assert matches, f"cannot find public signal {signal_name}"
    assert len(matches) == 1, (
        f"expected one public signal named {signal_name}, got "
        f"{[str(match._path) for match in matches]}"
    )
    return matches[0]


def dump_core_progress_signals(dut, max_depth=16):
    keywords = (
        "io_ibus",
        "fetch_io_ibus",
        "fetch_io_inst_lanes_0",
        "dispatch_io_inst_0",
        "retirement_buffer_io_nspace",
        "io_matrixcore_inst_ready",
        "io_matrixcore_idle",
        "io_inst_lanes_0",
        "io_inst_0",
        "io_csr",
        "io_retirement_buffer",
        "io_nspace",
        "io_empty",
        "io_trappending",
    )
    observed = []

    def walk(handle, depth):
        if depth < 0:
            return
        try:
            children = list(handle)
        except (TypeError, AttributeError):
            return
        except Exception:
            return

        for child in children:
            name = getattr(child, "_name", "").lower()
            path = str(getattr(child, "_path", "")).lower()
            if "score" in path and any(keyword in name for keyword in keywords):
                try:
                    observed.append((str(child._path), str(child.value)))
                except Exception:
                    pass
            walk(child, depth - 1)

    walk(dut, max_depth)
    if not observed:
        dut._log.warning("no public SCore progress signals found")
        return

    dut._log.warning("SCore progress signals at timeout:")
    for path, value in sorted(observed):
        dut._log.warning("  %s=%s", path, value)


def score_signal(dut, signal_name):
    matches = [
        match
        for match in find_signals_by_name(dut, signal_name, max_depth=16)
        if ".score." in str(match._path).lower()
    ]
    assert len(matches) == 1, (
        f"expected one SCore signal {signal_name}, got "
        f"{[str(match._path) for match in matches]}"
    )
    return matches[0]


async def observe_ibus_progress(dut, cycles=256):
    ibus_addr = score_signal(dut, "io_ibus_addr")
    ibus_valid = score_signal(dut, "io_ibus_valid")
    ibus_ready = score_signal(dut, "io_ibus_ready")
    addresses = []

    for _ in range(cycles):
        await RisingEdge(dut.io_aclk)
        if int(ibus_valid.value) == 1 and int(ibus_ready.value) == 1:
            addr = int(ibus_addr.value)
            if not addresses or addr != addresses[-1]:
                addresses.append(addr)

    shown = ", ".join(f"0x{addr:08x}" for addr in addresses[:32])
    dut._log.info(
        "IBus progress over first %d cycles: %d address transitions [%s]",
        cycles,
        len(addresses),
        shown,
    )


async def observe_zrf_retire_write(dut, expected_waddr, timeout_cycles=200000):
    zrf_we = single_signal(dut, "retire_zrf_we")
    zrf_we_byte = single_signal(dut, "retire_zrf_we_byte")
    zrf_waddr = single_signal(dut, "retire_zrf_waddr")
    zrf_wdata = single_signal(dut, "retire_zrf_wdata")

    dut._log.info(
        "watching ZRF retire write: we=%s waddr=%s wdata=%s",
        zrf_we._path,
        zrf_waddr._path,
        zrf_wdata._path,
    )

    for cycle in range(timeout_cycles):
        await RisingEdge(dut.io_aclk)
        if int(zrf_we.value) != 1:
            continue
        observed_waddr = int(zrf_waddr.value)
        dut._log.info(
            "retire_zrf_we at cycle %d: waddr=%d we_byte=0x%016x",
            cycle,
            observed_waddr,
            int(zrf_we_byte.value),
        )
        if observed_waddr != expected_waddr:
            continue
        return {
            "we_byte": int(zrf_we_byte.value),
            "wdata": int(zrf_wdata.value),
        }

    dut._log.warning("timeout waiting for ZRF retire write z%d", expected_waddr)
    return None


async def run_until_halt_or_fault(fixture, timeout_cycles):
    dut = fixture.core_mini_axi.dut
    await fixture.core_mini_axi.execute_from(fixture.entry_point)

    csr_base = fixture.core_mini_axi.csr_base_addr
    reset_control = int(
        (await fixture.core_mini_axi.read_word(csr_base)).view(np.uint32)[0]
    )
    pc_start = int(
        (await fixture.core_mini_axi.read_word(csr_base + 4)).view(np.uint32)[0]
    )
    core_status = int(
        (await fixture.core_mini_axi.read_word(csr_base + 8)).view(np.uint32)[0]
    )
    dut._log.info(
        "core control after execute_from: reset_control=0x%08x "
        "pc_start=0x%08x core_status=0x%08x",
        reset_control,
        pc_start,
        core_status,
    )

    for cycle in range(timeout_cycles):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value) == 1:
            return "fault", cycle + 1
        if int(dut.io_halted.value) == 1:
            return "halted", cycle + 1

    dump_core_progress_signals(dut)

    try:
        await fixture.core_mini_axi.dm_request_halt()
        await fixture.core_mini_axi.dm_wait_for_halted()
        dpc = await fixture.core_mini_axi.dm_read_reg(0x7B1)
        dut._log.warning("CPU timeout debug halt succeeded: dpc=0x%08x", dpc)
    except Exception as exc:
        dut._log.warning("CPU timeout debug halt/read dpc failed: %s", exc)

    return "timeout", timeout_cycles


@cocotb.test()
async def core_mini_matrix_lsu_load_zrf_dtc_smoke(dut):
    dut._log.info("LOAD ZRF DTC smoke start")
    fixture = await Fixture.Create(dut)
    r = runfiles.Create()
    elf_path = r.Rlocation(MATRIX_LSU_LOAD_ZRF_ELF)
    assert elf_path is not None, (
        f"ELF is missing from Bazel runfiles: {MATRIX_LSU_LOAD_ZRF_ELF}"
    )
    pattern = load_zrf_pattern()

    dut._log.info("loading ELF: %s", elf_path)
    await fixture.load_elf_and_lookup_symbols(
        elf_path,
        MATRIX_LSU_LOAD_ZRF_SYMBOLS,
    )

    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        text_segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(text_segment["p_paddr"])
        expected = np.frombuffer(text_segment.data()[:16], dtype=np.uint8)

    actual = await fixture.core_mini_axi.read(load_addr, len(expected))
    dut._log.info(
        "ELF readback addr=0x%08x expected=%s actual=%s",
        load_addr,
        expected.tobytes().hex(),
        actual.tobytes().hex(),
    )
    assert np.array_equal(actual, expected), "ELF load readback mismatch"

    dut._log.info(
        "ELF loaded: entry=0x%08x status_symbol=0x%08x",
        fixture.entry_point,
        fixture.symbols["matrix_lsu_load_zrf_status"],
    )

    dut._log.info("writing %d-byte source pattern to DTCM 0x%08x", ZRF_BYTES, SOURCE_ADDR)
    await fixture.core_mini_axi.write(SOURCE_ADDR, pattern)
    dut._log.info("source pattern write completed")

    retire_task = cocotb.start_soon(
        observe_zrf_retire_write(dut, DEST_ZREG, timeout_cycles=RETIRE_TIMEOUT_CYCLES)
    )
    ibus_task = cocotb.start_soon(observe_ibus_progress(dut))
    dut._log.info("running CPU for up to %d cycles", EXEC_TIMEOUT_CYCLES)
    cpu_state, elapsed_cycles = await run_until_halt_or_fault(
        fixture,
        EXEC_TIMEOUT_CYCLES,
    )
    if cpu_state != "halted":
        await ibus_task
        status = await read_status(fixture)
        raise AssertionError(
            f"CPU {cpu_state} after {elapsed_cycles} cycles; "
            f"halted={int(dut.io_halted.value)} "
            f"fault={int(dut.io_fault.value)} "
            f"wfi={int(dut.io_wfi.value)} "
            f"status=0x{status:08x} ({status_stage(status)})"
        )
    dut._log.info("CPU reached halt after %d cycles", elapsed_cycles)

    status = await read_status(fixture)
    dut._log.info("status after run_to_halt: 0x%08x (%s)", status, status_stage(status))

    retire = await retire_task
    if retire is None:
        raise AssertionError(
            "CPU halt path completed or timed out without observed ZRF retire write; "
            f"status=0x{status:08x} ({status_stage(status)})"
        )
    dut._log.info("observed expected ZRF retire write to z%d", DEST_ZREG)

    dut._log.info("final status: 0x%08x (%s)", status, status_stage(status))
    assert status == 0x2000, f"LOAD ZRF program status=0x{status:08x}"

    expected_we_byte = (1 << ZRF_BYTES) - 1
    assert retire["we_byte"] == expected_we_byte, (
        f"ZRF byte-enable mismatch: got 0x{retire['we_byte']:016x}, "
        f"expected 0x{expected_we_byte:016x}"
    )

    expected_data = bytes_to_le_int(pattern)
    observed_data = retire["wdata"] & ((1 << (ZRF_BYTES * 8)) - 1)
    assert observed_data == expected_data, (
        "ZRF retire data mismatch: "
        f"got 0x{observed_data:0128x}, expected 0x{expected_data:0128x}"
    )

    await ClockCycles(dut.io_aclk, 4)
