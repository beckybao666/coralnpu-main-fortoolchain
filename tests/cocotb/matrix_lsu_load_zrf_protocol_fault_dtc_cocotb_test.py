"""Strict LOAD ZRF beat, memory-ready, fault, Arb-ack, and ZRF-storage test."""

import re

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ReadOnly, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


TEST_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_lsu_load_zrf_protocol_fault_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_load_zrf_protocol_fault_status"
BASE_ADDR = 0x00015000
INVALID_ADDR = 0x00020000
VL_BYTES = 64
BEAT_BYTES = 32
TIMEOUT_CYCLES = 20000
LOAD_ACCESS_FAULT = 5
FAULT_ZLDR_WORD = 0x8801715B
# Keep the fault reproducer in this test, but stop before it by default so the
# legal LOAD ZRF protocol and physical ZRF storage can be accepted separately.
ENABLE_FAULT_PHASE = False

LOAD_CASES = (
    {"name": "baseline", "address": BASE_ADDR, "zreg": 3, "seed": 0x19},
    {"name": "memory_ready", "address": BASE_ADDR + 0x40, "zreg": 9, "seed": 0x43},
    {"name": "arb_ack", "address": BASE_ADDR + 0x80, "zreg": 17, "seed": 0xA7},
)

_INDEXED_CHILD_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_$]*)\[(\d+)\]$")


def make_pattern(case_index, seed):
    return np.array(
        [
            (seed + (13 + 4 * case_index) * byte_index) & 0xFF
            for byte_index in range(VL_BYTES)
        ],
        dtype=np.uint8,
    )


def bytes_to_le_int(data):
    return int.from_bytes(bytes(data), byteorder="little")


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


def resolve_dut_path(dut, candidates, label):
    for path in candidates:
        handle = dut
        try:
            for name in path.split("."):
                handle = resolve_child(handle, name)
            dut._log.info("resolved %s at dut.%s", label, path)
            return handle
        except AttributeError:
            continue
    raise RuntimeError(f"cannot resolve {label}; checked: {candidates}")


def backend_handle(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend",
            "matrixCore.wrapper.u_backend",
        ],
        "Matrix backend",
    )


def zrf_mem_handle(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
            "matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
        ],
        "ZRF storage",
    )


async def load_and_check_elf(dut, fixture, elf_path):
    await fixture.load_elf_and_lookup_symbols(elf_path, [STATUS_SYMBOL])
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


async def read_status(fixture):
    data = await fixture.read_word(STATUS_SYMBOL)
    return int(data.view(np.uint32)[0])


@cocotb.test()
async def core_mini_matrix_lsu_load_zrf_protocol_fault_dtc(dut):
    dut._log.info(
        "LOAD ZRF protocol/readback test start (fault phase=%s)",
        ENABLE_FAULT_PHASE,
    )
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(TEST_ELF)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {TEST_ELF}"
    await load_and_check_elf(dut, fixture, elf_path)

    patterns = []
    for case_index, case in enumerate(LOAD_CASES):
        pattern = make_pattern(case_index, case["seed"])
        patterns.append(pattern)
        await fixture.core_mini_axi.write(case["address"], pattern)
        dut._log.info(
            "DTCM pattern[%d] addr=0x%08x -> z%d: %s",
            case_index,
            case["address"],
            case["zreg"],
            pattern.tobytes().hex(),
        )

    backend = backend_handle(dut)
    zrf_mem = zrf_mem_handle(dut)

    req_valid = backend.o_mem_req_valid
    req_ready = backend.i_mem_req_ready
    req_write = backend.o_mem_req_write
    req_addr = backend.o_mem_req_addr
    req_data = backend.o_mem_req_data
    req_wstrb = backend.o_mem_req_wstrb
    req_last = backend.o_mem_req_last
    rsp_valid = backend.i_lsu_valid
    rsp_data = backend.i_lsu_data
    rsp_last = backend.i_lsu_last
    mem_fault_valid = backend.i_mem_fault_valid
    mem_fault_cause = backend.i_mem_fault_cause

    lsu_wb_valid = backend.lsu_wb_we
    lsu_wb_ack = backend.lsu_wb_ack
    lsu_hold = backend.lsu_hold
    lsu_wb_addr = backend.lsu_wb_waddr
    lsu_wb_data = backend.lsu_wb_wdata
    lsu_wb_we_byte = backend.lsu_wb_we_byte
    lsu_wb_exception = backend.lsu_wb_exception
    lsu_wb_cause = backend.lsu_wb_cause

    retire_we = backend.retire_zrf_we
    retire_waddr = backend.retire_zrf_waddr
    trap_valid = backend.o_trap_valid
    trap_cause = backend.o_trap_cause
    trap_inst = backend.o_trap_inst

    expected_beats = []
    for case_index, case in enumerate(LOAD_CASES):
        for beat_index in range(2):
            start = beat_index * BEAT_BYTES
            expected_beats.append(
                {
                    "case_index": case_index,
                    "beat_index": beat_index,
                    "address": case["address"] + start,
                    "last": beat_index == 1,
                    "data": bytes_to_le_int(patterns[case_index][start : start + BEAT_BYTES]),
                }
            )

    request_count = 0
    response_count = 0
    retire_regs = []
    stall_cycles = [0] * len(expected_beats)
    active_request = None
    fault_seen = False
    trap_seen = False
    arb_ack_seen = False

    await fixture.core_mini_axi.execute_from(fixture.entry_point)

    try:
        for cycle in range(1, TIMEOUT_CYCLES + 1):
            await RisingEdge(dut.io_aclk)

            if int(req_valid.value):
                observed_request = (
                    int(req_write.value),
                    int(req_addr.value),
                    int(req_data.value),
                    int(req_wstrb.value),
                    int(req_last.value),
                )
                if int(mem_fault_valid.value):
                    assert observed_request[0] == 0, "faulting ZLDR became a store"
                    assert observed_request[1] == INVALID_ADDR, (
                        f"unexpected fault address 0x{observed_request[1]:08x}"
                    )
                    assert int(mem_fault_cause.value) == LOAD_ACCESS_FAULT, (
                        f"memory fault cause={int(mem_fault_cause.value)}, "
                        f"expected {LOAD_ACCESS_FAULT}"
                    )
                    assert int(req_ready.value) == 0, "faulting request was accepted"
                    fault_seen = True
                    dut._log.info(
                        "cycle=%d observed rejected invalid request addr=0x%08x cause=%d",
                        cycle,
                        observed_request[1],
                        int(mem_fault_cause.value),
                    )
                elif request_count < len(expected_beats):
                    expected = expected_beats[request_count]
                    if active_request is None:
                        active_request = observed_request
                    else:
                        assert observed_request == active_request, (
                            f"request changed under ready backpressure at beat {request_count}: "
                            f"now={observed_request}, held={active_request}"
                        )

                    assert observed_request[0] == 0, "ZLDR request write must be zero"
                    assert observed_request[1] == expected["address"], (
                        f"request[{request_count}] addr=0x{observed_request[1]:08x}, "
                        f"expected 0x{expected['address']:08x}"
                    )
                    assert observed_request[3] == 0xFFFFFFFF, (
                        f"request[{request_count}] strobe=0x{observed_request[3]:08x}"
                    )
                    assert observed_request[4] == int(expected["last"]), (
                        f"request[{request_count}] last={observed_request[4]}, "
                        f"expected {int(expected['last'])}"
                    )

                    if int(req_ready.value):
                        dut._log.info(
                            "REQ[%d] fire cycle=%d addr=0x%08x last=%d stalled=%d",
                            request_count,
                            cycle,
                            observed_request[1],
                            observed_request[4],
                            stall_cycles[request_count],
                        )
                        assert stall_cycles[request_count] > 0, (
                            f"request[{request_count}] saw no memory-ready backpressure"
                        )
                        request_count += 1
                        active_request = None
                    else:
                        stall_cycles[request_count] += 1

            if int(rsp_valid.value):
                assert response_count < len(expected_beats), "unexpected extra LSU response"
                expected = expected_beats[response_count]
                observed_data = int(rsp_data.value)
                observed_last = int(rsp_last.value)
                assert observed_data == expected["data"], (
                    f"response[{response_count}] data mismatch: "
                    f"got 0x{observed_data:064x}, expected 0x{expected['data']:064x}"
                )
                assert observed_last == int(expected["last"]), (
                    f"response[{response_count}] last={observed_last}, "
                    f"expected {int(expected['last'])}"
                )
                dut._log.info(
                    "RSP[%d] cycle=%d case=%s beat=%d last=%d data=0x%064x",
                    response_count,
                    cycle,
                    LOAD_CASES[expected["case_index"]]["name"],
                    expected["beat_index"],
                    observed_last,
                    observed_data,
                )
                response_count += 1

            if (
                int(lsu_wb_valid.value)
                and int(lsu_wb_addr.value) == LOAD_CASES[2]["zreg"]
                and not int(lsu_wb_exception.value)
            ):
                observed_wb_data = int(lsu_wb_data.value) & ((1 << 512) - 1)
                assert observed_wb_data == bytes_to_le_int(patterns[2])
                assert int(lsu_wb_we_byte.value) == (1 << VL_BYTES) - 1
                assert int(lsu_wb_cause.value) == 0
                assert int(lsu_wb_ack.value) == 1
                assert int(lsu_hold.value) == 0
                arb_ack_seen = True
                dut._log.info("observed normal Arb acknowledge for z%d", LOAD_CASES[2]["zreg"])

            if int(retire_we.value):
                reg = int(retire_waddr.value)
                retire_regs.append(reg)
                dut._log.info("ZRF retire cycle=%d z%d", cycle, reg)
                if (
                    not ENABLE_FAULT_PHASE
                    and retire_regs == [case["zreg"] for case in LOAD_CASES]
                ):
                    dut._log.info(
                        "all legal ZLDRs retired; stopping before invalid-address phase"
                    )
                    break

            if int(trap_valid.value):
                assert ENABLE_FAULT_PHASE, "unexpected trap during legal LOAD ZRF phase"
                observed_cause = int(trap_cause.value)
                observed_inst = int(trap_inst.value)
                assert observed_cause == LOAD_ACCESS_FAULT, (
                    f"trap cause={observed_cause}, expected {LOAD_ACCESS_FAULT}"
                )
                assert observed_inst == FAULT_ZLDR_WORD, (
                    f"trap inst=0x{observed_inst:08x}, expected 0x{FAULT_ZLDR_WORD:08x}"
                )
                trap_seen = True
                dut._log.info(
                    "precise Matrix trap cycle=%d cause=%d inst=0x%08x",
                    cycle,
                    observed_cause,
                    observed_inst,
                )
                break
    finally:
        dut._log.debug("LOAD ZRF protocol monitor stopped")

    status = await read_status(fixture) if ENABLE_FAULT_PHASE else None
    dut._log.info(
        "summary: requests=%d/%d responses=%d/%d retires=%s "
        "fault=%s trap=%s status=%s stalls=%s",
        request_count,
        len(expected_beats),
        response_count,
        len(expected_beats),
        retire_regs,
        fault_seen,
        trap_seen,
        f"0x{status:08x}" if status is not None else "not-run",
        stall_cycles,
    )

    assert request_count == len(expected_beats), "not all six 256-bit requests fired"
    assert response_count == len(expected_beats), "not all six 256-bit responses arrived"
    assert retire_regs == [case["zreg"] for case in LOAD_CASES], (
        f"unexpected ZRF retire sequence: {retire_regs}"
    )
    assert arb_ack_seen, "normal Arb acknowledge for the third ZLDR was not observed"
    if ENABLE_FAULT_PHASE:
        assert fault_seen, "invalid address did not raise a memory fault"
        assert trap_seen, "memory fault did not retire as a precise Matrix trap"
        assert status == 0x1F00, (
            f"status=0x{status:08x}; expected pre-fault marker 0x00001f00"
        )
    else:
        assert not fault_seen, "invalid-address phase started before ZRF readback"
        assert not trap_seen, "unexpected trap before ZRF readback"

    # Read after all nonblocking assignments from the retirement edge settle,
    # without advancing the CPU into the following invalid-address instruction.
    await ReadOnly()
    for case_index, case in enumerate(LOAD_CASES):
        observed = int(zrf_mem[case["zreg"]].value)
        expected = bytes_to_le_int(patterns[case_index])
        assert observed == expected, (
            f"ZRF storage z{case['zreg']} mismatch: "
            f"got 0x{observed:0128x}, expected 0x{expected:0128x}"
        )
        dut._log.info("ZRF storage readback z%d PASS", case["zreg"])

    if ENABLE_FAULT_PHASE:
        assert int(zrf_mem[23].value) == 0, "faulting ZLDR unexpectedly modified Z23"
        dut._log.info("fault destination Z23 remained zero")
