"""Directed Matrix LOAD ZA memory-ready backpressure test."""

import random
import re

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.handle import Force, Release
from cocotb.triggers import ClockCycles, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


BACKPRESSURE_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_lsu_load_za_backpressure_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_load_za_backpressure_status"
SOURCE_ADDRESS = 0x00014100
SOURCE_BYTES = 64
STALL_CYCLES = (4, 7)
EXEC_TIMEOUT_CYCLES = 10000
DATA_SEED = 0x7145BACC
ZA_DIM_BYTES = 64
PE_DIM = 16
CELL_BYTES = 4

_INDEXED_CHILD_RE = re.compile(r"^(.+)\[(\d+)\]$")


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


def read_za_matrix(dut):
    pe_array = resolve_dut_path(
        dut,
        "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array.u_pe_array",
    )
    za = np.zeros((ZA_DIM_BYTES, ZA_DIM_BYTES), dtype=np.uint8)
    for pe_row in range(PE_DIM):
        for pe_col in range(PE_DIM):
            for local_row in range(CELL_BYTES):
                flat_name = f"ROW[{pe_row}].COL[{pe_col}].pe_za_{local_row}"
                try:
                    handle = resolve_literal_child(pe_array, flat_name)
                except AttributeError:
                    cell = resolve_dut_path(
                        dut,
                        "core.matrixCore.wrapper.u_backend.u_compute."
                        "u_pe_za_array.u_pe_array."
                        f"ROW[{pe_row}].COL[{pe_col}].u_PE_Node.u_ZA_Mem",
                    )
                    handle = resolve_literal_child(cell, f"o_za_val_{local_row}")
                word = int(handle.value) & 0xFFFF_FFFF
                global_row = pe_row * CELL_BYTES + local_row
                global_col = pe_col * CELL_BYTES
                za[global_row, global_col : global_col + CELL_BYTES] = list(
                    word.to_bytes(CELL_BYTES, byteorder="little")
                )
    return za


def request_payload(lsu):
    names = (
        "o_mem_req_addr",
        "o_mem_req_write",
        "o_mem_req_data",
        "o_mem_req_wstrb",
        "o_mem_req_last",
    )
    return tuple(int(resolve_literal_child(lsu, name).value) for name in names)


async def stall_two_memory_requests(dut, lsu, ready):
    valid = resolve_literal_child(lsu, "o_mem_req_valid")
    fault = resolve_literal_child(lsu, "i_mem_fault_valid")
    accepted = []

    # The caller forces ready low before CPU execution, so request[0] cannot
    # escape before this coroutine starts observing it.
    for request_index, stall_cycles in enumerate(STALL_CYCLES):
        for _ in range(EXEC_TIMEOUT_CYCLES):
            await RisingEdge(dut.io_aclk)
            assert int(fault.value) == 0, "memory fault during ready backpressure"
            if int(valid.value) == 1:
                break
        else:
            raise AssertionError(f"request[{request_index}] never became valid")

        held_payload = request_payload(lsu)
        expected_payload = (
            SOURCE_ADDRESS + request_index * 32,
            0,
            0,
            0xFFFF_FFFF,
            int(request_index == 1),
        )
        assert held_payload == expected_payload, (
            f"request[{request_index}] payload={held_payload}, "
            f"expected={expected_payload}"
        )

        for stalled_cycle in range(stall_cycles):
            await RisingEdge(dut.io_aclk)
            assert int(ready.value) == 0
            assert int(valid.value) == 1, (
                f"request[{request_index}] dropped valid during stall cycle "
                f"{stalled_cycle}"
            )
            assert request_payload(lsu) == held_payload, (
                f"request[{request_index}] payload changed during backpressure"
            )

        ready.value = Release()
        for _ in range(100):
            await RisingEdge(dut.io_aclk)
            if int(valid.value) == 1 and int(ready.value) == 1:
                assert request_payload(lsu) == held_payload
                accepted.append(held_payload)
                break
        else:
            raise AssertionError(f"request[{request_index}] was not accepted")

        if request_index + 1 < len(STALL_CYCLES):
            ready.value = Force(0)

    return accepted


async def read_status(fixture):
    data = await fixture.read_word(STATUS_SYMBOL)
    return int(data.view(np.uint32)[0])


@cocotb.test()
async def core_mini_matrix_lsu_load_za_memory_backpressure(dut):
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(BACKPRESSURE_ELF)
    assert elf_path is not None, (
        f"ELF is missing from Bazel runfiles: {BACKPRESSURE_ELF}"
    )
    await fixture.load_elf_and_lookup_symbols(elf_path, [STATUS_SYMBOL])

    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        text_segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(text_segment["p_paddr"])
        expected_elf = np.frombuffer(text_segment.data()[:16], dtype=np.uint8)
    actual_elf = await fixture.core_mini_axi.read(load_addr, len(expected_elf))
    assert np.array_equal(actual_elf, expected_elf), "ELF load readback mismatch"

    rng = random.Random(DATA_SEED)
    source = np.array(
        [rng.randrange(1, 256) for _ in range(SOURCE_BYTES)], dtype=np.uint8
    )
    await fixture.core_mini_axi.write(SOURCE_ADDRESS, source)

    lsu = resolve_dut_path(dut, "core.matrixCore.wrapper.u_backend.u_lsu")
    backend = resolve_dut_path(dut, "core.matrixCore.wrapper.u_backend")
    ready = resolve_literal_child(lsu, "i_mem_req_ready")
    resp_valid = resolve_literal_child(lsu, "i_lsu_valid")
    resp_last = resolve_literal_child(lsu, "i_lsu_last")
    za_valid = resolve_literal_child(lsu, "o_lsu_za_valid")
    za_write = resolve_literal_child(lsu, "o_lsu_za_write")
    za_ready = resolve_literal_child(lsu, "i_lsu_za_ready")
    za_hold = resolve_literal_child(lsu, "i_lsu_arb_hold")
    za_wdata = resolve_literal_child(lsu, "o_lsu_za_wdata")
    za_p_mask = resolve_literal_child(lsu, "o_lsu_za_p_mask")
    done_valid = resolve_literal_child(lsu, "o_lsu_rob_done_valid")
    done_ready = resolve_literal_child(lsu, "i_lsu_rob_done_ready")
    lsu_wb_valid = resolve_literal_child(lsu, "o_lsu_arb_wb_valid")
    za_commit = resolve_literal_child(backend, "retire_za_commit_valid")

    response_count = 0
    za_write_count = 0
    done_count = 0
    commit_count = 0
    captured_za_data = None

    ready.value = Force(0)
    await ClockCycles(dut.io_aclk, 1)
    assert int(ready.value) == 0, (
        "cocotb could not force matrix LSU i_mem_req_ready low"
    )
    stall_task = cocotb.start_soon(stall_two_memory_requests(dut, lsu, ready))
    try:
        await fixture.core_mini_axi.execute_from(fixture.entry_point)
        for _ in range(EXEC_TIMEOUT_CYCLES):
            await RisingEdge(dut.io_aclk)
            assert int(dut.io_fault.value) == 0
            assert int(lsu_wb_valid.value) == 0, (
                "normal LOAD ZA incorrectly used LSU Arb data writeback"
            )

            if int(resp_valid.value) == 1:
                assert response_count < 2
                assert int(resp_last.value) == int(response_count == 1)
                response_count += 1

            if (
                int(za_valid.value) == 1
                and int(za_write.value) == 1
                and int(za_ready.value) == 1
                and int(za_hold.value) == 0
            ):
                za_write_count += 1
                captured_za_data = int(za_wdata.value)
                assert int(za_p_mask.value) == 0xFFFF_FFFF_FFFF_FFFF

            if int(done_valid.value) == 1 and int(done_ready.value) == 1:
                done_count += 1
            if done_count and int(za_commit.value) == 1:
                commit_count += 1

            if int(dut.io_halted.value) == 1:
                break
        else:
            raise AssertionError("CPU did not halt in backpressure test")

        accepted = await stall_task
    finally:
        ready.value = Release()

    status = await read_status(fixture)
    assert status == 0x2000, f"backpressure status=0x{status:08x}"
    assert len(accepted) == 2
    assert response_count == 2
    assert za_write_count == 1
    assert done_count == 1
    assert commit_count == 1
    assert captured_za_data is not None
    assert captured_za_data & ((1 << 512) - 1) == int.from_bytes(
        source.tobytes(), byteorder="little"
    )
    assert captured_za_data >> 512 == 0

    await ClockCycles(dut.io_aclk, 2)
    observed_za = read_za_matrix(dut)
    expected_za = np.zeros((ZA_DIM_BYTES, ZA_DIM_BYTES), dtype=np.uint8)
    expected_za[8, :] = source
    assert np.array_equal(observed_za, expected_za), (
        "ZA readback mismatch after memory-ready backpressure"
    )

    dut._log.info(
        "LOAD ZA memory-ready backpressure passed: stalls=%s", STALL_CYCLES
    )
