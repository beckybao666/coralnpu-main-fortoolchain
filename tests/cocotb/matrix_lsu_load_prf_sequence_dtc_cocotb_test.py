"""End-to-end PLDR sequence test for architectural P0-P7."""

import re

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ReadOnly, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile


SEQUENCE_ELF = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_lsu_load_prf_sequence_dtc.elf"
)
STATUS_SYMBOL = "matrix_lsu_load_prf_sequence_status"
PREDICATE_BYTES = 8
BEAT_BYTES = 32
TIMEOUT_CYCLES = 20000

# PLDR computes MSRF[Rn] + sign_extend(imm9) * (VL / 64). With VL=512,
# one predicate register occupies 8 bytes. Bases are initialized through the
# exposed MSRF storage so the test can cover legal non-page-aligned addresses.
LOAD_CASES = (
    {"rn": 1, "base": 0x00015024, "imm9": -256, "preg": 0, "seed": 0x11},
    {"rn": 2, "base": 0x00014A24, "imm9": -17, "preg": 1, "seed": 0x29},
    {"rn": 3, "base": 0x00014B24, "imm9": -1, "preg": 2, "seed": 0x43},
    {"rn": 4, "base": 0x00014C20, "imm9": 0, "preg": 3, "seed": 0x5D},
    {"rn": 5, "base": 0x00014D24, "imm9": 1, "preg": 4, "seed": 0x77},
    {"rn": 6, "base": 0x00014E24, "imm9": 3, "preg": 5, "seed": 0x91},
    {"rn": 7, "base": 0x00014E24, "imm9": 128, "preg": 6, "seed": 0xAB},
    {"rn": 8, "base": 0x00014F24, "imm9": 255, "preg": 7, "seed": 0xC5},
)

_INDEXED_CHILD_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_$]*)\[(\d+)\]$")


def bytes_to_le_int(data):
    return int.from_bytes(bytes(data), byteorder="little")


def effective_address(case):
    return (case["base"] + case["imm9"] * PREDICATE_BYTES) & 0xFFFF_FFFF


def make_predicate(case_index, seed):
    return np.array(
        [(seed + 0x17 * case_index + 0x1D * byte) & 0xFF
         for byte in range(PREDICATE_BYTES)],
        dtype=np.uint8,
    )


def make_memory_window(case_index, case, predicate):
    address = effective_address(case)
    aligned_base = address & ~(BEAT_BYTES - 1)
    byte_offset = address & (BEAT_BYTES - 1)
    window_size = (
        (byte_offset + PREDICATE_BYTES + BEAT_BYTES - 1) // BEAT_BYTES
    ) * BEAT_BYTES
    window = np.array(
        [(0xD1 + 0x25 * case_index + 7 * byte) & 0xFF
         for byte in range(window_size)],
        dtype=np.uint8,
    )
    window[byte_offset : byte_offset + PREDICATE_BYTES] = predicate
    return aligned_base, window


def expected_request_beats(case_index, case, aligned_base, memory_window):
    return [
        {
            "case_index": case_index,
            "address": aligned_base + beat * BEAT_BYTES,
            "last": beat == len(memory_window) // BEAT_BYTES - 1,
            "data": bytes_to_le_int(
                memory_window[beat * BEAT_BYTES : (beat + 1) * BEAT_BYTES]
            ),
        }
        for beat in range(len(memory_window) // BEAT_BYTES)
    ]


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


def msrf_mem_handle(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_msrf.mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_msrf.mem",
            "matrixCore.wrapper.u_backend.u_msrf.mem",
        ],
        "MSRF storage",
    )


def prf_mem_handle(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
            "matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
        ],
        "PRF storage",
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


async def initialize_msrf(dut):
    msrf_mem = msrf_mem_handle(dut)
    for case in LOAD_CASES:
        msrf_mem[case["rn"]].value = case["base"]
    await RisingEdge(dut.io_aclk)
    for case in LOAD_CASES:
        observed = int(msrf_mem[case["rn"]].value)
        assert observed == case["base"], (
            f"MSRF R{case['rn']} initialization mismatch: "
            f"0x{observed:08x} != 0x{case['base']:08x}"
        )


async def observe_protocol(dut, expected_beats, expected_values):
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
    mem_fault_cause = backend.i_mem_fault_cause
    msrf_mem = msrf_mem_handle(dut)

    lsu_wb_valid = backend.lsu_wb_we
    lsu_wb_ack = backend.lsu_wb_ack
    lsu_wb_hold = backend.lsu_hold
    lsu_wb_rob_idx = backend.lsu_wb_rob_idx
    lsu_wb_waddr = backend.lsu_wb_waddr
    lsu_wb_wdata = backend.lsu_wb_wdata
    lsu_wb_we_byte = backend.lsu_wb_we_byte
    lsu_wb_exception = backend.lsu_wb_exception
    lsu_wb_cause = backend.lsu_wb_cause

    retire_we = backend.retire_prf_we
    retire_waddr = backend.retire_prf_waddr
    retire_wdata = backend.retire_prf_wdata
    retire_zrf_we = backend.retire_zrf_we
    retire_msrf_we = backend.retire_msrf_we
    za_lsu_valid = backend.za_lsu_valid

    request_index = 0
    response_index = 0
    arb_index = 0
    retire_index = 0
    active_arb_payload = None
    arb_rob_indices = []

    for cycle in range(TIMEOUT_CYCLES):
        await RisingEdge(dut.io_aclk)
        if int(mem_fault_valid.value):
            case = LOAD_CASES[min(request_index, len(LOAD_CASES) - 1)]
            raise AssertionError(
                "unexpected PLDR memory fault: "
                f"req_valid={int(req_valid.value)} "
                f"req_addr=0x{int(req_addr.value):08x} "
                f"cause=0x{int(mem_fault_cause.value):08x} "
                f"MSRF[R{case['rn']}]=0x{int(msrf_mem[case['rn']].value):08x}"
            )
        assert int(retire_zrf_we.value) == 0, "PLDR incorrectly wrote ZRF"
        assert int(retire_msrf_we.value) == 0, "PLDR incorrectly wrote MSRF"
        assert int(za_lsu_valid.value) == 0, "PLDR incorrectly entered ZA path"

        if int(req_valid.value) and int(req_ready.value):
            assert request_index < len(expected_beats), "extra PLDR request"
            expected = expected_beats[request_index]
            case = LOAD_CASES[expected["case_index"]]
            assert int(req_write.value) == 0, "PLDR issued a store request"
            assert int(req_addr.value) == expected["address"], (
                f"request[{request_index}] address 0x{int(req_addr.value):08x}, "
                f"expected 0x{expected['address']:08x}"
            )
            assert int(req_last.value) == int(expected["last"])
            assert int(req_wstrb.value) == 0xFFFF_FFFF
            dut._log.info(
                "REQ[%d] cycle=%d P%d imm=%d addr=0x%08x last=%d",
                request_index,
                cycle,
                case["preg"],
                case["imm9"],
                expected["address"],
                expected["last"],
            )
            request_index += 1

        if int(rsp_valid.value):
            assert response_index < len(expected_beats), "extra PLDR response"
            expected = expected_beats[response_index]
            assert int(rsp_data.value) == expected["data"], (
                f"response[{response_index}] data mismatch"
            )
            assert int(rsp_last.value) == int(expected["last"])
            response_index += 1

        if int(lsu_wb_valid.value):
            assert arb_index < len(LOAD_CASES), "extra PLDR Arb writeback"
            case = LOAD_CASES[arb_index]
            expected_value = expected_values[arb_index]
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
                    "PLDR Arb payload changed before acknowledge"
                )

            assert observed_payload[1] == case["preg"]
            assert observed_payload[2] & ((1 << 64) - 1) == expected_value
            assert observed_payload[3] == 0xFF
            assert observed_payload[4] == 0
            assert observed_payload[5] == 0

            if int(lsu_wb_ack.value) and not int(lsu_wb_hold.value):
                if arb_rob_indices:
                    assert ((observed_payload[0] - arb_rob_indices[-1]) & 0xF) == 1, (
                        "PLDR ROB indices are not consecutive"
                    )
                arb_rob_indices.append(observed_payload[0])
                dut._log.info(
                    "ARB[%d] cycle=%d rob=%d -> P%d data=0x%016x PASS",
                    arb_index,
                    cycle,
                    observed_payload[0],
                    case["preg"],
                    expected_value,
                )
                arb_index += 1
                active_arb_payload = None
        elif active_arb_payload is not None:
            raise AssertionError("PLDR Arb valid dropped before acknowledge")

        if int(retire_we.value):
            assert retire_index < len(LOAD_CASES), "extra PRF retire write"
            case = LOAD_CASES[retire_index]
            assert int(retire_waddr.value) == case["preg"]
            assert int(retire_wdata.value) == expected_values[retire_index]
            dut._log.info(
                "RETIRE[%d] cycle=%d -> P%d PASS",
                retire_index,
                cycle,
                case["preg"],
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


async def wait_until_halt_or_fault(fixture):
    dut = fixture.core_mini_axi.dut
    for cycle in range(1, TIMEOUT_CYCLES + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value):
            return "fault", cycle
        if int(dut.io_halted.value):
            return "halted", cycle
    return "timeout", TIMEOUT_CYCLES


@cocotb.test()
async def core_mini_matrix_lsu_load_prf_sequence_dtc(dut):
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(SEQUENCE_ELF)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {SEQUENCE_ELF}"
    await load_and_check_elf(dut, fixture, elf_path)

    expected_values = []
    expected_beats = []
    for case_index, case in enumerate(LOAD_CASES):
        predicate = make_predicate(case_index, case["seed"])
        aligned_base, memory_window = make_memory_window(
            case_index, case, predicate
        )
        request_beats = expected_request_beats(
            case_index, case, aligned_base, memory_window
        )
        expected_values.append(bytes_to_le_int(predicate))
        expected_beats.extend(request_beats)
        await fixture.core_mini_axi.write(aligned_base, memory_window)
        dut._log.info(
            "PLDR P%d R%d=0x%08x imm=%d -> 0x%08x requests=%d",
            case["preg"],
            case["rn"],
            case["base"],
            case["imm9"],
            effective_address(case),
            len(request_beats),
        )

    protocol_task = cocotb.start_soon(
        observe_protocol(dut, expected_beats, expected_values)
    )
    # execute_from() deasserts the core-control reset. MSRF is reset together
    # with the core, so test-only backdoor values must be deposited afterward.
    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    await initialize_msrf(dut)
    cpu_state, elapsed_cycles = await wait_until_halt_or_fault(fixture)
    arb_rob_indices = await protocol_task

    status_data = await fixture.read_word(STATUS_SYMBOL)
    status = int(status_data.view(np.uint32)[0])
    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles, status=0x{status:08x}"
    )
    assert status == 0x2000, f"status=0x{status:08x}, expected 0x00002000"

    prf_mem = prf_mem_handle(dut)
    await ReadOnly()
    for case, expected in zip(LOAD_CASES, expected_values):
        observed = int(prf_mem[case["preg"]].value)
        assert observed == expected, (
            f"final PRF readback mismatch for P{case['preg']}: "
            f"0x{observed:016x} != 0x{expected:016x}"
        )
        dut._log.info("final PRF readback P%d PASS", case["preg"])

    assert len(arb_rob_indices) == len(LOAD_CASES)
    dut._log.info(
        "PLDR sequence PASS: P0-P7, imm9 boundaries/sign, aligned/cross-beat "
        "requests, LSU Arb, ROB/Retire and PRF readback; ROB indices=%s",
        arb_rob_indices,
    )
