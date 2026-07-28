"""DTCM -> LOAD -> FP32 FMOPAS -> STORE end-to-end GEMM smoke test."""

import re

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, ReadOnly, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


GEMM_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/matrix_gemm_fmopa_dtc.elf"
)
STATUS_SYMBOL = "matrix_gemm_fmopa_status"
START_SYMBOL = "matrix_gemm_fmopa_start"
START_MAGIC = 0xC0DEC0DE

BASE = 0x0001_4000
A0_ADDR = 0x0001_4000
A1_ADDR = 0x0001_4040
B0_ADDR = 0x0001_4100
B1_ADDR = 0x0001_4140
C0_ADDR = 0x0001_4200
C1_ADDR = 0x0001_4240
D0_ADDR = 0x0001_4300
D1_ADDR = 0x0001_4340

VECTOR_BYTES = 64
BEAT_BYTES = 32
GUARD_BYTES = 32
SENTINEL = 0xA5
STARTUP_TIMEOUT_CYCLES = 5000
EXEC_TIMEOUT_CYCLES = 30000
PROTOCOL_TIMEOUT_CYCLES = 30000

_INDEXED_CHILD_RE = re.compile(r"^(.+)\[(\d+)\]$")


def fp32_vector(*values):
    vector = np.zeros(16, dtype="<f4")
    vector[: len(values)] = values
    return np.frombuffer(vector.tobytes(), dtype=np.uint8).copy()


A0 = fp32_vector(1.0, 3.0)
A1 = fp32_vector(2.0, 4.0)
B0 = fp32_vector(5.0, 6.0)
B1 = fp32_vector(7.0, 8.0)
C0 = fp32_vector(10.0, 20.0)
C1 = fp32_vector(30.0, 40.0)
D0 = fp32_vector(29.0, 42.0)
D1 = fp32_vector(73.0, 90.0)

INPUT_VECTORS = (
    (A0_ADDR, A0, "A column 0"),
    (A1_ADDR, A1, "A column 1"),
    (B0_ADDR, B0, "B row 0"),
    (B1_ADDR, B1, "B row 1"),
    (C0_ADDR, C0, "C row 0"),
    (C1_ADDR, C1, "C row 1"),
)


def encode_mlim(rd, imm12, hi):
    return (0x3C << 25) | ((imm12 & 0xFFF) << 13) | ((hi & 1) << 12) | ((rd & 0x1F) << 7) | 0x2B


def encode_pset(pd, pattern):
    return (0x3D << 25) | ((pattern & 0xF) << 13) | ((pd & 0x7) << 7) | 0x5B


def encode_ld1w(funct5, rn, rm, pg, zada, slice2):
    return ((funct5 & 0x1F) << 27) | ((rm & 0x1F) << 22) | ((zada & 3) << 20) | ((slice2 & 3) << 18) | ((pg & 7) << 15) | ((rn & 0x1F) << 7) | 0x5B


def encode_zld1w(rn, rm, pg, zt):
    return (0x0F << 27) | ((rm & 0x1F) << 22) | ((zt & 0x1F) << 17) | ((pg & 7) << 13) | ((rn & 0x1F) << 7) | 0x5B


def encode_fmopas(zn, pm, pn, zm, zada):
    return (0x04 << 25) | ((zn & 0x1F) << 20) | ((pm & 7) << 17) | ((pn & 7) << 14) | ((zm & 0x1F) << 9) | ((zada & 3) << 7) | 0x2B


EXPECTED_MATRIX_WORDS = (
    *(encode_mlim(reg, imm, hi) for reg, imm, hi in (
        (1, 0x014, 1), (2, 0x000, 0), (3, 0x010, 0),
        (4, 0x040, 0), (5, 0x050, 0), (6, 0x080, 0),
        (7, 0x090, 0), (8, 0x0C0, 0), (9, 0x0D0, 0),
        (12, 0x000, 0),
    )),
    encode_pset(0, 1),
    encode_pset(1, 1),
    0x7600002B,
    encode_ld1w(0x05, 1, 6, 0, 0, 0),
    encode_ld1w(0x05, 1, 7, 0, 0, 1),
    encode_zld1w(1, 2, 0, 0),
    encode_zld1w(1, 4, 1, 1),
    encode_zld1w(1, 3, 0, 2),
    encode_zld1w(1, 5, 1, 3),
    encode_fmopas(0, 1, 0, 1, 0),
    encode_fmopas(2, 1, 0, 3, 0),
    encode_ld1w(0x0B, 1, 8, 0, 0, 0),
    encode_ld1w(0x0B, 1, 9, 0, 0, 1),
)

READS = (
    (C0_ADDR, C0, "LD1W C row 0"),
    (C1_ADDR, C1, "LD1W C row 1"),
    (A0_ADDR, A0, "ZLD1W A column 0"),
    (B0_ADDR, B0, "ZLD1W B row 0"),
    (A1_ADDR, A1, "ZLD1W A column 1"),
    (B1_ADDR, B1, "ZLD1W B row 1"),
)
WRITES = (
    (D0_ADDR, D0, "ST1W D row 0"),
    (D1_ADDR, D1, "ST1W D row 1"),
)


def build_expected_requests():
    requests = []
    for write, vectors in ((0, READS), (1, WRITES)):
        for address, vector, name in vectors:
            for beat in range(2):
                start = beat * BEAT_BYTES
                requests.append({
                    "name": name,
                    "write": write,
                    "address": address + start,
                    "data": bytes(vector[start : start + BEAT_BYTES]),
                    "wstrb": 0xFFFF_FFFF if write else 0,
                    "last": int(beat == 1),
                })
    return tuple(requests)


EXPECTED_REQUESTS = build_expected_requests()
EXPECTED_RESPONSES = tuple(request for request in EXPECTED_REQUESTS if not request["write"])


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
        try:
            return resolve_literal_child(handle, match.group(1))[int(match.group(2))]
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
    return resolve_dut_path(dut, [
        "core.matrixCore.wrapper.u_backend",
        "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend",
        "matrixCore.wrapper.u_backend",
    ], "Matrix backend")


def zrf_mem_handle(dut):
    return resolve_dut_path(dut, [
        "core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
        "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
        "matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
    ], "ZRF storage")


async def load_and_check_elf(dut, fixture, elf_path):
    await fixture.load_elf_and_lookup_symbols(elf_path, [STATUS_SYMBOL, START_SYMBOL])
    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(segment["p_paddr"])
        expected = np.frombuffer(segment.data()[:16], dtype=np.uint8)
    actual = await fixture.core_mini_axi.read(load_addr, len(expected))
    assert np.array_equal(actual, expected), "ELF load readback mismatch"
    dut._log.info("ELF readback PASS at 0x%08x", load_addr)


async def read_status(fixture):
    data = await fixture.read_word(STATUS_SYMBOL)
    return int(data.view(np.uint32)[0])


async def wait_for_status(dut, fixture, expected):
    last = 0
    for cycle in range(STARTUP_TIMEOUT_CYCLES):
        if cycle % 16 == 0:
            last = await read_status(fixture)
            if last == expected:
                return
        await RisingEdge(dut.io_aclk)
    raise AssertionError(f"start gate timeout: status=0x{last:08x}")


async def wait_until_halt_or_fault(dut):
    for cycle in range(1, EXEC_TIMEOUT_CYCLES + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value):
            return "fault", cycle
        if int(dut.io_halted.value):
            return "halted", cycle
    return "timeout", EXEC_TIMEOUT_CYCLES


async def observe_frontdoor(dut):
    backend = backend_handle(dut)
    index = 0
    for cycle in range(PROTOCOL_TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        await ReadOnly()
        if int(backend.i_inst_valid.value) and int(backend.dispatch_ready.value):
            word = int(backend.i_inst_inst.value)
            assert index < len(EXPECTED_MATRIX_WORDS), f"extra Matrix word 0x{word:08x}"
            expected = EXPECTED_MATRIX_WORDS[index]
            assert word == expected, (
                f"Matrix word[{index}] mismatch: got 0x{word:08x}, "
                f"expected 0x{expected:08x}"
            )
            index += 1
            if index == len(EXPECTED_MATRIX_WORDS):
                return index
    raise AssertionError(f"Matrix dispatch timeout: {index}/{len(EXPECTED_MATRIX_WORDS)}")


async def observe_memory(dut):
    backend = backend_handle(dut)
    request_index = 0
    response_index = 0
    for cycle in range(PROTOCOL_TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        await ReadOnly()
        assert not int(backend.i_mem_fault_valid.value), "unexpected Matrix memory fault"

        if int(backend.o_mem_req_valid.value):
            assert request_index < len(EXPECTED_REQUESTS), "extra memory request"
            expected = EXPECTED_REQUESTS[request_index]
            assert int(backend.o_mem_req_write.value) == expected["write"]
            assert int(backend.o_mem_req_addr.value) == expected["address"], (
                f"{expected['name']} address mismatch"
            )
            assert int(backend.o_mem_req_last.value) == expected["last"], (
                f"{expected['name']} last mismatch"
            )
            if expected["write"]:
                data = int(backend.o_mem_req_data.value).to_bytes(BEAT_BYTES, "little")
                assert data == expected["data"], f"{expected['name']} data mismatch"
                assert int(backend.o_mem_req_wstrb.value) == expected["wstrb"]
            if int(backend.i_mem_req_ready.value):
                request_index += 1

        if int(backend.i_lsu_valid.value):
            assert response_index < len(EXPECTED_RESPONSES), "extra load response"
            expected = EXPECTED_RESPONSES[response_index]
            data = int(backend.i_lsu_data.value).to_bytes(BEAT_BYTES, "little")
            assert data == expected["data"], f"{expected['name']} response mismatch"
            assert int(backend.i_lsu_last.value) == expected["last"]
            response_index += 1

        if request_index == len(EXPECTED_REQUESTS) and response_index == len(EXPECTED_RESPONSES):
            return request_index, response_index
    raise AssertionError(
        f"memory timeout: requests={request_index}/{len(EXPECTED_REQUESTS)} "
        f"responses={response_index}/{len(EXPECTED_RESPONSES)}"
    )


@cocotb.test()
async def core_mini_matrix_gemm_fmopa_dtc(dut):
    dut._log.info("A*B+C GEMM start: 2x2 FP32 embedded in ZA.S")
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(GEMM_ELF)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {GEMM_ELF}"
    await load_and_check_elf(dut, fixture, elf_path)
    await fixture.write_word(START_SYMBOL, 0)

    for address, vector, name in INPUT_VECTORS:
        await fixture.core_mini_axi.write(address, vector)
        actual = await fixture.core_mini_axi.read(address, VECTOR_BYTES)
        assert np.array_equal(actual, vector), f"{name} DTCM preload mismatch"

    output_base = D0_ADDR - GUARD_BYTES
    output_size = GUARD_BYTES + 2 * VECTOR_BYTES + GUARD_BYTES
    initial_output = np.full(output_size, SENTINEL, dtype=np.uint8)
    await fixture.core_mini_axi.write(output_base, initial_output)

    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    await wait_for_status(dut, fixture, 0x1000)
    frontdoor_task = cocotb.start_soon(observe_frontdoor(dut))
    memory_task = cocotb.start_soon(observe_memory(dut))
    await fixture.write_word(START_SYMBOL, START_MAGIC)

    cpu_state, elapsed_cycles = await wait_until_halt_or_fault(dut)
    dispatch_count = await frontdoor_task
    request_count, response_count = await memory_task
    status = await read_status(fixture)

    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles, status=0x{status:08x}"
    )
    assert status == 0x2000, f"GEMM status=0x{status:08x}"

    expected_output = initial_output.copy()
    expected_output[GUARD_BYTES : GUARD_BYTES + VECTOR_BYTES] = D0
    expected_output[GUARD_BYTES + VECTOR_BYTES : GUARD_BYTES + 2 * VECTOR_BYTES] = D1
    actual_output = await fixture.core_mini_axi.read(output_base, output_size)
    assert np.array_equal(actual_output, expected_output), (
        "DTCM result/guard mismatch; expected [[29,42],[73,90]]"
    )

    for address, expected, name in INPUT_VECTORS:
        observed = await fixture.core_mini_axi.read(address, VECTOR_BYTES)
        assert np.array_equal(observed, expected), f"{name} was modified"

    zrf = zrf_mem_handle(dut)
    for index, expected in enumerate((A0, B0, A1, B1)):
        observed = int(zrf[index].value).to_bytes(VECTOR_BYTES, "little")
        assert observed == bytes(expected), f"final ZRF Z{index} mismatch"

    await ClockCycles(dut.io_aclk, 2)
    dut._log.info(
        "A*B+C GEMM PASS: D=[[29,42],[73,90]], Matrix words=%d, "
        "requests=%d, responses=%d",
        dispatch_count, request_count, response_count,
    )
