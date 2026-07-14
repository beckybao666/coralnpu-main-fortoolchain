"""Frontdoor LD1W smoke test for the real DTCM-to-ZA data path."""

import re

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


LOAD_ZA_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_lsu_load_za_ld1w_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_load_za_ld1w_status"

BASE_ADDR = 0x00014000
RM_VALUE = 0x00000400
EFFECTIVE_ADDR = BASE_ADDR + (RM_VALUE << 2)
UNSCALED_ADDR = BASE_ADDR + RM_VALUE
ZA_VECTOR_BYTES = 64
EXEC_TIMEOUT_CYCLES = 20000
PROTOCOL_TIMEOUT_CYCLES = 20000

_INDEXED_CHILD_RE = re.compile(r"^(.+)\[(\d+)\]$")


def load_pattern():
    return np.array(
        [(byte_index * 13 + 0x27) & 0xFF for byte_index in range(ZA_VECTOR_BYTES)],
        dtype=np.uint8,
    )


def poison_pattern():
    return np.array(
        [(0xE1 - byte_index * 7) & 0xFF for byte_index in range(ZA_VECTOR_BYTES)],
        dtype=np.uint8,
    )


def bytes_to_le_int(data):
    return int.from_bytes(bytes(data), byteorder="little")


async def read_status(fixture):
    data = await fixture.read_word(STATUS_SYMBOL)
    return int(data.view(np.uint32)[0])


def resolve_literal_child(handle, name):
    try:
        return getattr(handle, name)
    except AttributeError as attr_exc:
        id_func = getattr(handle, "_id", None)
        if callable(id_func):
            for extended in (False, True):
                try:
                    return id_func(name, extended=extended)
                except (AttributeError, TypeError, IndexError, KeyError):
                    pass
        raise attr_exc


def resolve_child(handle, name):
    match = _INDEXED_CHILD_RE.match(name)
    if match:
        base_name = match.group(1)
        index = int(match.group(2))
        try:
            return resolve_literal_child(handle, base_name)[index]
        except (AttributeError, TypeError, IndexError, KeyError):
            pass
        try:
            return handle[index]
        except (AttributeError, TypeError, IndexError, KeyError):
            pass
    return resolve_literal_child(handle, name)


def resolve_dut_path(dut, path):
    handle = dut
    names = path.split(".")
    for index, name in enumerate(names):
        try:
            handle = resolve_child(handle, name)
        except AttributeError as exc:
            remaining = ".".join(names[index:])
            try:
                return resolve_literal_child(handle, remaining)
            except AttributeError:
                raise RuntimeError(
                    f"cannot resolve dut.{path}; failed at {name}"
                ) from exc
    return handle


def read_ld1w_za_row(dut):
    pe_array = resolve_dut_path(
        dut,
        "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array.u_pe_array",
    )
    words = []
    for column in range(16):
        flat_name = f"ROW[0].COL[{column}].pe_za_0"
        try:
            handle = resolve_literal_child(pe_array, flat_name)
        except AttributeError:
            cell = resolve_dut_path(
                dut,
                "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array."
                f"u_pe_array.ROW[0].COL[{column}].u_PE_Node.u_ZA_Mem",
            )
            handle = resolve_literal_child(cell, "o_za_val_0")
        words.append(int(handle.value) & 0xFFFF_FFFF)
    return words


async def observe_ld1w_protocol(dut, timeout_cycles):
    lsu = resolve_dut_path(
        dut, "core.matrixCore.wrapper.u_backend.u_lsu"
    )
    req_valid = resolve_literal_child(lsu, "o_mem_req_valid")
    req_ready = resolve_literal_child(lsu, "i_mem_req_ready")
    req_addr = resolve_literal_child(lsu, "o_mem_req_addr")
    req_last = resolve_literal_child(lsu, "o_mem_req_last")
    za_valid = resolve_literal_child(lsu, "o_lsu_za_valid")
    za_write = resolve_literal_child(lsu, "o_lsu_za_write")
    za_ready = resolve_literal_child(lsu, "i_lsu_za_ready")
    za_hold = resolve_literal_child(lsu, "i_lsu_arb_hold")
    za_wdata = resolve_literal_child(lsu, "o_lsu_za_wdata")
    za_p_mask = resolve_literal_child(lsu, "o_lsu_za_p_mask")

    requests = []
    za_write_event = None
    for cycle in range(timeout_cycles):
        await RisingEdge(dut.io_aclk)

        if int(req_valid.value) == 1 and int(req_ready.value) == 1:
            requests.append(
                {"addr": int(req_addr.value), "last": int(req_last.value)}
            )
            dut._log.info(
                "LD1W request[%d] cycle=%d addr=0x%08x last=%d",
                len(requests) - 1,
                cycle,
                requests[-1]["addr"],
                requests[-1]["last"],
            )

        if (
            int(za_valid.value) == 1
            and int(za_write.value) == 1
            and int(za_ready.value) == 1
            and int(za_hold.value) == 0
        ):
            assert za_write_event is None, "observed more than one ZA write for one LD1W"
            za_write_event = {
                "wdata": int(za_wdata.value),
                "p_mask": int(za_p_mask.value),
            }
            dut._log.info("observed LD1W ZA write at cycle %d", cycle)

        if len(requests) >= 2 and za_write_event is not None:
            return requests, za_write_event

    raise AssertionError(
        f"LD1W protocol timeout: requests={requests} "
        f"za_write_seen={za_write_event is not None}"
    )


async def run_until_halt_or_fault(fixture, timeout_cycles):
    dut = fixture.core_mini_axi.dut
    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    for cycle in range(1, timeout_cycles + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value) == 1:
            return "fault", cycle
        if int(dut.io_halted.value) == 1:
            return "halted", cycle
    return "timeout", timeout_cycles


@cocotb.test()
async def core_mini_matrix_lsu_load_za_ld1w_dtc_smoke(dut):
    dut._log.info("LOAD ZA LD1W DTC smoke start")
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(LOAD_ZA_ELF)
    assert elf_path is not None, f"ELF is missing from Bazel runfiles: {LOAD_ZA_ELF}"

    await fixture.load_elf_and_lookup_symbols(elf_path, [STATUS_SYMBOL])

    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        text_segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(text_segment["p_paddr"])
        expected_elf = np.frombuffer(text_segment.data()[:16], dtype=np.uint8)
    actual_elf = await fixture.core_mini_axi.read(load_addr, len(expected_elf))
    assert np.array_equal(actual_elf, expected_elf), "ELF load readback mismatch"

    expected = load_pattern()
    poison = poison_pattern()
    assert not np.array_equal(expected, poison)
    dut._log.info(
        "writing expected data to scaled address 0x%08x and poison to 0x%08x",
        EFFECTIVE_ADDR,
        UNSCALED_ADDR,
    )
    await fixture.core_mini_axi.write(EFFECTIVE_ADDR, expected)
    await fixture.core_mini_axi.write(UNSCALED_ADDR, poison)

    protocol_task = cocotb.start_soon(
        observe_ld1w_protocol(dut, PROTOCOL_TIMEOUT_CYCLES)
    )
    cpu_state, elapsed_cycles = await run_until_halt_or_fault(
        fixture, EXEC_TIMEOUT_CYCLES
    )
    requests, za_write_event = await protocol_task
    status = await read_status(fixture)

    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles; status=0x{status:08x} "
        f"fault={int(dut.io_fault.value)}"
    )
    assert status == 0x2000, f"LD1W program status=0x{status:08x}"

    assert requests == [
        {"addr": EFFECTIVE_ADDR, "last": 0},
        {"addr": EFFECTIVE_ADDR + 32, "last": 1},
    ], f"LD1W request sequence mismatch: {requests}"

    data_mask = (1 << (ZA_VECTOR_BYTES * 8)) - 1
    expected_data = bytes_to_le_int(expected)
    assert za_write_event["wdata"] & data_mask == expected_data, (
        "ZA write data did not match data at the scaled LD1W address"
    )
    assert za_write_event["wdata"] >> (ZA_VECTOR_BYTES * 8) == 0, (
        "LD1W unexpectedly populated data above one 512-bit vector"
    )
    assert za_write_event["p_mask"] == 0xFFFF_FFFF_FFFF_FFFF, (
        f"LD1W predicate mask=0x{za_write_event['p_mask']:016x}"
    )

    await ClockCycles(dut.io_aclk, 2)
    observed_words = read_ld1w_za_row(dut)
    expected_words = [
        int.from_bytes(bytes(expected[column * 4 : column * 4 + 4]), "little")
        for column in range(16)
    ]
    assert observed_words == expected_words, (
        "final ZA0H.S row readback mismatch: "
        f"observed={[f'0x{word:08x}' for word in observed_words]} "
        f"expected={[f'0x{word:08x}' for word in expected_words]}"
    )

    dut._log.info(
        "LD1W passed: two scaled DTCM beats reached the final ZA0H.S row"
    )
