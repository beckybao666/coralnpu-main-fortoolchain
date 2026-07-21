"""End-to-end ZLD1B/H/W/D test with Pg/Z and ZRF readback checks."""

import re

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ReadOnly, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


SEQUENCE_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_lsu_load_zld1_sequence_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_load_zld1_sequence_status"
VL_BYTES = 64
BEAT_BYTES = 32
TIMEOUT_CYCLES = 20000

PSET_MASKS = {
    0x0: 0x0000_0000_0000_0000,
    0x1: 0xFFFF_FFFF_FFFF_FFFF,
    0x2: 0x0000_0000_FFFF_FFFF,
    0x3: 0x5555_5555_5555_5555,
    0x4: 0x00FF_00FF_00FF_00FF,
    0x5: 0xA5A5_A5A5_A5A5_A5A5,
}

LOAD_CASES = (
    {
        "name": "ZLD1B",
        "address": 0x00014603,
        "element_bytes": 1,
        "p_mask": PSET_MASKS[0x3],
        "preg": 0,
        "zreg": 4,
        "seed": 0x19,
    },
    {
        "name": "ZLD1H",
        "address": 0x000145C0,
        "element_bytes": 2,
        "p_mask": PSET_MASKS[0x4],
        "preg": 1,
        "zreg": 5,
        "seed": 0x43,
    },
    {
        "name": "ZLD1W",
        "address": 0x00014804,
        "element_bytes": 4,
        "p_mask": PSET_MASKS[0x5],
        "preg": 2,
        "zreg": 6,
        "seed": 0x81,
    },
    {
        "name": "ZLD1D",
        "address": 0x00014D00,
        "element_bytes": 8,
        "p_mask": PSET_MASKS[0x2],
        "preg": 3,
        "zreg": 7,
        "seed": 0xC7,
    },
    {
        "name": "ZLD1B all-active",
        "address": 0x00014940,
        "element_bytes": 1,
        "p_mask": PSET_MASKS[0x1],
        "preg": 4,
        "zreg": 8,
        "seed": 0x2D,
    },
    {
        "name": "ZLD1H all-inactive",
        "address": 0x00014A80,
        "element_bytes": 2,
        "p_mask": PSET_MASKS[0x0],
        "preg": 5,
        "zreg": 9,
        "seed": 0x57,
    },
    {
        "name": "ZLD1W P6 alternating",
        "address": 0x00014B00,
        "element_bytes": 4,
        "p_mask": PSET_MASKS[0x5],
        "preg": 6,
        "zreg": 10,
        "seed": 0x9B,
    },
    {
        "name": "ZLD1D P7 mixed",
        "address": 0x00014C00,
        "element_bytes": 8,
        "p_mask": PSET_MASKS[0x4],
        "preg": 7,
        "zreg": 11,
        "seed": 0xE1,
    },
)

_INDEXED_CHILD_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_$]*)\[(\d+)\]$")


def make_pattern(case_index, seed):
    step = 13 + 4 * case_index
    return np.array(
        [(seed + step * byte_index) & 0xFF for byte_index in range(VL_BYTES)],
        dtype=np.uint8,
    )


def apply_zeroing_predicate(data, element_bytes, p_mask):
    expected = np.zeros(VL_BYTES, dtype=np.uint8)
    for byte_index in range(0, VL_BYTES, element_bytes):
        if (p_mask >> byte_index) & 1:
            expected[byte_index : byte_index + element_bytes] = data[
                byte_index : byte_index + element_bytes
            ]
    return expected


def make_memory_window(case_index, case, source):
    """Initialize every byte that can appear in an aligned DBus response."""
    aligned_base = case["address"] & ~(BEAT_BYTES - 1)
    byte_offset = case["address"] & (BEAT_BYTES - 1)
    span = byte_offset + VL_BYTES
    window_size = ((span + BEAT_BYTES - 1) // BEAT_BYTES) * BEAT_BYTES
    window = np.array(
        [
            (0xD3 + 29 * case_index + 7 * byte_index) & 0xFF
            for byte_index in range(window_size)
        ],
        dtype=np.uint8,
    )
    window[byte_offset : byte_offset + VL_BYTES] = source
    return aligned_base, window


def expected_request_beats(case_index, case, aligned_base, memory_window):
    byte_offset = case["address"] & (BEAT_BYTES - 1)
    enabled_beats = set()
    for byte_index in range(0, VL_BYTES, case["element_bytes"]):
        if (case["p_mask"] >> byte_index) & 1:
            for element_byte in range(case["element_bytes"]):
                physical_byte = byte_offset + byte_index + element_byte
                enabled_beats.add(physical_byte // BEAT_BYTES)
    ordered = sorted(enabled_beats)
    return [
        {
            "name": case["name"],
            "case_index": case_index,
            "beat_index": index,
            "address": aligned_base + beat_index * BEAT_BYTES,
            "last": index == len(ordered) - 1,
            "data": bytes_to_le_int(
                memory_window[
                    beat_index * BEAT_BYTES : (beat_index + 1) * BEAT_BYTES
                ]
            ),
        }
        for index, beat_index in enumerate(ordered)
    ]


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
    assert np.array_equal(actual, expected), "ELF load readback mismatch"
    dut._log.info("ELF readback PASS at 0x%08x", load_addr)


async def observe_protocol(dut, expected_beats, expected_vectors):
    backend = backend_handle(dut)
    req_valid = backend.o_mem_req_valid
    req_ready = backend.i_mem_req_ready
    req_write = backend.o_mem_req_write
    req_addr = backend.o_mem_req_addr
    req_wstrb = backend.o_mem_req_wstrb
    req_last = backend.o_mem_req_last
    rsp_valid = backend.i_lsu_valid
    rsp_data = backend.i_lsu_data
    rsp_last = backend.i_lsu_last
    mem_fault_valid = backend.i_mem_fault_valid
    rob2rt_w_valid = backend.o_rob2rt_w_valid

    lsu_wb_valid = backend.lsu_wb_we
    lsu_wb_ack = backend.lsu_wb_ack
    lsu_wb_hold = backend.lsu_hold
    lsu_wb_rob_idx = backend.lsu_wb_rob_idx
    lsu_wb_waddr = backend.lsu_wb_waddr
    lsu_wb_wdata = backend.lsu_wb_wdata
    lsu_wb_we_byte = backend.lsu_wb_we_byte
    lsu_wb_exception = backend.lsu_wb_exception
    lsu_wb_cause = backend.lsu_wb_cause

    retire_we = backend.retire_zrf_we
    retire_waddr = backend.retire_zrf_waddr
    retire_wdata = backend.retire_zrf_wdata
    retire_we_byte = backend.retire_zrf_we_byte

    request_index = 0
    response_index = 0
    arb_index = 0
    retire_index = 0
    active_arb_payload = None
    arb_rob_indices = []
    for cycle in range(TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        assert int(mem_fault_valid.value) == 0, "unexpected ZLD1 memory fault"
        assert int(rob2rt_w_valid.value) == 0, (
            "Custom-2 ZLD1 incorrectly asserted SCore write-summary valid"
        )

        if int(req_valid.value) and int(req_ready.value):
            assert request_index < len(expected_beats), "unexpected extra memory request"
            expected = expected_beats[request_index]
            assert int(req_write.value) == 0, "ZLD1 issued a store request"
            assert int(req_addr.value) == expected["address"], (
                f"request[{request_index}] address 0x{int(req_addr.value):08x}, "
                f"expected 0x{expected['address']:08x}"
            )
            assert int(req_last.value) == int(expected["last"]), (
                f"request[{request_index}] last={int(req_last.value)}, "
                f"expected {int(expected['last'])}"
            )
            assert int(req_wstrb.value) == 0xFFFF_FFFF
            dut._log.info(
                "REQ[%d] cycle=%d %s addr=0x%08x last=%d",
                request_index,
                cycle,
                expected["name"],
                expected["address"],
                expected["last"],
            )
            request_index += 1

        if int(rsp_valid.value):
            assert response_index < len(expected_beats), (
                "unexpected extra ZLD1 memory response"
            )
            expected = expected_beats[response_index]
            observed_data = int(rsp_data.value)
            observed_last = int(rsp_last.value)
            assert observed_data == expected["data"], (
                f"response[{response_index}] data mismatch for {expected['name']}: "
                f"got 0x{observed_data:064x}, expected 0x{expected['data']:064x}"
            )
            assert observed_last == int(expected["last"]), (
                f"response[{response_index}] last={observed_last}, "
                f"expected {int(expected['last'])}"
            )
            dut._log.info(
                "RSP[%d] cycle=%d %s beat=%d last=%d data=0x%064x",
                response_index,
                cycle,
                expected["name"],
                expected["beat_index"],
                observed_last,
                observed_data,
            )
            response_index += 1

        if int(lsu_wb_valid.value):
            assert arb_index < len(LOAD_CASES), "unexpected extra LSU Arb writeback"
            case = LOAD_CASES[arb_index]
            observed_payload = (
                int(lsu_wb_rob_idx.value),
                int(lsu_wb_waddr.value),
                int(lsu_wb_wdata.value),
                int(lsu_wb_we_byte.value),
                int(lsu_wb_exception.value),
                int(lsu_wb_cause.value),
            )
            if active_arb_payload is None:
                active_arb_payload = observed_payload
            else:
                assert observed_payload == active_arb_payload, (
                    f"{case['name']} LSU Arb payload changed before acknowledge"
                )

            expected_data = bytes_to_le_int(expected_vectors[arb_index])
            assert observed_payload[1] == case["zreg"]
            assert observed_payload[2] == expected_data, (
                f"{case['name']} LSU Arb data mismatch for z{case['zreg']}"
            )
            assert observed_payload[3] == (1 << VL_BYTES) - 1
            assert observed_payload[4] == 0
            assert observed_payload[5] == 0

            if int(lsu_wb_ack.value) and not int(lsu_wb_hold.value):
                rob_idx = observed_payload[0]
                if arb_rob_indices:
                    assert ((rob_idx - arb_rob_indices[-1]) & 0xF) == 2, (
                        "ZLD1 LSU Arb ROB indices do not follow the "
                        f"PSET/ZLD1 allocation order: {arb_rob_indices + [rob_idx]}"
                    )
                arb_rob_indices.append(rob_idx)
                dut._log.info(
                    "ARB[%d] cycle=%d %s rob=%d ack=1 hold=0 -> z%d PASS",
                    arb_index,
                    cycle,
                    case["name"],
                    rob_idx,
                    case["zreg"],
                )
                arb_index += 1
                active_arb_payload = None
        elif active_arb_payload is not None:
            raise AssertionError("LSU Arb valid dropped before acknowledge")

        if int(retire_we.value):
            assert retire_index < len(LOAD_CASES), "unexpected extra ZRF retire write"
            case = LOAD_CASES[retire_index]
            observed_data = int(retire_wdata.value) & ((1 << (VL_BYTES * 8)) - 1)
            assert int(retire_waddr.value) == case["zreg"]
            assert int(retire_we_byte.value) == (1 << VL_BYTES) - 1
            assert observed_data == bytes_to_le_int(expected_vectors[retire_index]), (
                f"{case['name']} retire data mismatch for z{case['zreg']}"
            )
            dut._log.info(
                "RETIRE[%d] cycle=%d %s -> z%d PASS",
                retire_index,
                cycle,
                case["name"],
                case["zreg"],
            )
            retire_index += 1

        if (
            request_index == len(expected_beats)
            and response_index == len(expected_beats)
            and arb_index == len(LOAD_CASES)
            and retire_index == len(LOAD_CASES)
        ):
            return arb_rob_indices

    raise AssertionError(
        f"protocol timeout: requests={request_index}/{len(expected_beats)}, "
        f"responses={response_index}/{len(expected_beats)}, "
        f"arb={arb_index}/{len(LOAD_CASES)}, "
        f"retires={retire_index}/{len(LOAD_CASES)}"
    )


async def run_until_halt_or_fault(fixture):
    dut = fixture.core_mini_axi.dut
    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    for cycle in range(1, TIMEOUT_CYCLES + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value):
            return "fault", cycle
        if int(dut.io_halted.value):
            return "halted", cycle
    return "timeout", TIMEOUT_CYCLES


@cocotb.test()
async def core_mini_matrix_lsu_load_zld1_sequence_dtc(dut):
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(SEQUENCE_ELF)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {SEQUENCE_ELF}"
    await load_and_check_elf(dut, fixture, elf_path)

    expected_vectors = []
    expected_beats = []
    for case_index, case in enumerate(LOAD_CASES):
        source = make_pattern(case_index, case["seed"])
        expected = apply_zeroing_predicate(
            source, case["element_bytes"], case["p_mask"]
        )
        aligned_base, memory_window = make_memory_window(case_index, case, source)
        request_beats = expected_request_beats(
            case_index, case, aligned_base, memory_window
        )
        expected_vectors.append(expected)
        expected_beats.extend(request_beats)
        await fixture.core_mini_axi.write(aligned_base, memory_window)
        dut._log.info(
            "%s source addr=0x%08x P%d=0x%016x requests=%d -> z%d",
            case["name"],
            case["address"],
            case["preg"],
            case["p_mask"],
            len(request_beats),
            case["zreg"],
        )

    protocol_task = cocotb.start_soon(
        observe_protocol(dut, expected_beats, expected_vectors)
    )
    cpu_state, elapsed_cycles = await run_until_halt_or_fault(fixture)
    arb_rob_indices = await protocol_task

    status_data = await fixture.read_word(STATUS_SYMBOL)
    status = int(status_data.view(np.uint32)[0])
    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles, status=0x{status:08x}"
    )
    assert status == 0x2000, f"status=0x{status:08x}, expected 0x00002000"

    zrf_mem = zrf_mem_handle(dut)
    await ReadOnly()
    for case, expected in zip(LOAD_CASES, expected_vectors):
        observed = int(zrf_mem[case["zreg"]].value)
        assert observed == bytes_to_le_int(expected), (
            f"final ZRF readback mismatch for {case['name']} z{case['zreg']}"
        )
        dut._log.info("final ZRF readback %s z%d PASS", case["name"], case["zreg"])

    dut._log.info(
        "ZLD1 sequence PASS: P0-P7, masks, request/response beats, "
        "Arb ROB indices=%s, retire, readback",
        arb_rob_indices,
    )
