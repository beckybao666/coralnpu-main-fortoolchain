"""Stage-1 calibration for reusable Matrix pipeline monitors."""

import cocotb
import numpy as np
from bazel_tools.tools.python.runfiles import runfiles
from cocotb.triggers import ClockCycles, RisingEdge
from coralnpu_test_utils.sim_test_fixture import Fixture
from elftools.elf.elffile import ELFFile

from matrix_pipeline_monitor import EventKind, MatrixMonitorSuite, resolve_dut_path


ELF_RUNFILE = (
    "coralnpu_hw/tests/cocotb/matrix/ml_ops/"
    "matrix_compute_lsu_stage1_trace_dtc.elf"
)
STATUS_SYMBOL = "matrix_compute_lsu_stage1_trace_status"
START_SYMBOL = "matrix_compute_lsu_stage1_trace_start"
START_MAGIC = 0xC0DEC0DE

INPUT_ADDR = 0x0001_4000
OUTPUT_ADDR = 0x0001_4100
VECTOR_BYTES = 64
BEAT_BYTES = 32
GUARD_BYTES = 32
GUARD_VALUE = 0xA5

STARTUP_TIMEOUT_CYCLES = 5000
TRACE_TIMEOUT_CYCLES = 30000
EXEC_TIMEOUT_CYCLES = 30000


def fp32_vector():
    return np.frombuffer(
        np.arange(1, 17, dtype="<f4").tobytes(), dtype=np.uint8
    ).copy()


INPUT_VECTOR = fp32_vector()
# FMOPAS computes outer(Z0, Z0). ZA0.S row 0 is 1.0 * Z0.
EXPECTED_OUTPUT = INPUT_VECTOR.copy()


def encode_mlim(rd, imm12, hi):
    return (
        (0x3C << 25)
        | ((imm12 & 0xFFF) << 13)
        | ((hi & 1) << 12)
        | ((rd & 0x1F) << 7)
        | 0x2B
    )


def encode_pset(pd, pattern):
    return (
        (0x3D << 25)
        | ((pattern & 0xF) << 13)
        | ((pd & 0x7) << 7)
        | 0x5B
    )


def encode_zldr(rn, imm9, zt):
    return (
        (0x11 << 27)
        | ((imm9 & 0x1FF) << 18)
        | ((zt & 0x1F) << 12)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


def encode_fmopas(zn, pm, pn, zm, zada):
    return (
        (0x04 << 25)
        | ((zn & 0x1F) << 20)
        | ((pm & 0x7) << 17)
        | ((pn & 0x7) << 14)
        | ((zm & 0x1F) << 9)
        | ((zada & 0x3) << 7)
        | 0x2B
    )


def encode_st1w(rn, rm, pg, rs, zada, slice2, vertical):
    return (
        (0x0B << 27)
        | ((rm & 0x1F) << 22)
        | ((zada & 0x3) << 20)
        | ((slice2 & 0x3) << 18)
        | ((pg & 0x7) << 15)
        | ((rs & 0x3) << 13)
        | ((vertical & 1) << 12)
        | ((rn & 0x1F) << 7)
        | 0x5B
    )


WORD_ZLDR = encode_zldr(1, 0, 0)
WORD_FMOPAS = encode_fmopas(0, 0, 0, 0, 0)
WORD_ST1W = encode_st1w(1, 3, 0, 0, 0, 0, 0)

EXPECTED_MATRIX_WORDS = (
    encode_mlim(1, 0x014, 1),
    encode_mlim(3, 0x040, 0),
    encode_mlim(12, 0x000, 0),
    encode_pset(0, 0x1),
    0x7600002B,
    WORD_ZLDR,
    WORD_FMOPAS,
    WORD_ST1W,
)

TARGET_SPECS = {
    WORD_ZLDR: ("ZLDR", "lsu", EventKind.LSU_WRITEBACK, "zrf"),
    WORD_FMOPAS: (
        "FMOPAS",
        "compute",
        EventKind.COMPUTE_WRITEBACK,
        "za",
    ),
    WORD_ST1W: ("ST1W", "lsu", EventKind.LSU_DONE, "za"),
}


async def load_and_check_elf(dut, fixture, elf_path):
    await fixture.load_elf_and_lookup_symbols(
        elf_path, [STATUS_SYMBOL, START_SYMBOL]
    )
    with open(elf_path, "rb") as elf_file:
        elf = ELFFile(elf_file)
        segment = next(elf.iter_segments(type="PT_LOAD"))
        load_addr = int(segment["p_paddr"])
        expected = np.frombuffer(segment.data()[:16], dtype=np.uint8)
    actual = await fixture.core_mini_axi.read(load_addr, len(expected))
    assert np.array_equal(actual, expected), "ELF load readback mismatch"
    dut._log.info("ELF readback PASS at 0x%08x", load_addr)


async def read_status(fixture):
    value = await fixture.read_word(STATUS_SYMBOL)
    return int(value.view(np.uint32)[0])


async def wait_for_status(dut, fixture, expected):
    last = 0
    for cycle in range(STARTUP_TIMEOUT_CYCLES):
        if cycle % 16 == 0:
            last = await read_status(fixture)
            if last == expected:
                return cycle
        await RisingEdge(dut.io_aclk)
    raise AssertionError(
        f"status timeout: expected=0x{expected:08x}, last=0x{last:08x}"
    )


async def wait_until_halt_or_fault(dut):
    for cycle in range(1, EXEC_TIMEOUT_CYCLES + 1):
        await RisingEdge(dut.io_aclk)
        if int(dut.io_fault.value):
            return "fault", cycle
        if int(dut.io_halted.value):
            return "halted", cycle
    return "timeout", EXEC_TIMEOUT_CYCLES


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


def validate_pipeline(dut, suite):
    collector = suite.collector
    frontdoor_words = tuple(
        event.inst for event in collector.frontdoor_events
    )
    assert frontdoor_words == EXPECTED_MATRIX_WORDS, (
        "Matrix frontdoor sequence mismatch: "
        f"observed={[hex(word) for word in frontdoor_words]}"
    )

    records = []
    for word, (name, pipe, raw_kind, commit_kind) in TARGET_SPECS.items():
        matches = collector.records_for_inst(word)
        assert len(matches) == 1, f"expected one retired {name}, got {len(matches)}"
        record = matches[0]
        assert record.pipe == pipe, f"{name} routed to {record.pipe}, expected {pipe}"
        assert record.frontdoor_cycle is not None
        assert record.completion_cycle is not None
        assert record.retire_cycle is not None
        assert any(event.kind == raw_kind for event in record.raw_events), (
            f"{name} missing {raw_kind.value} event"
        )
        assert commit_kind in record.commit_kinds, (
            f"{name} commits={record.commit_kinds}, expected {commit_kind}"
        )
        assert record.frontdoor_cycle <= record.dispatch_cycle
        assert record.dispatch_cycle <= record.raw_completion_cycle
        assert record.raw_completion_cycle <= record.completion_cycle
        assert record.completion_cycle <= record.retire_cycle
        records.append(record)

    zldr, fmopas, st1w = records
    assert fmopas.pc == zldr.pc + 4
    assert st1w.pc == fmopas.pc + 4
    assert fmopas.rob_idx == ((zldr.rob_idx + 1) & 0xF)
    assert st1w.rob_idx == ((fmopas.rob_idx + 1) & 0xF)

    ready = int(fmopas.dispatch_payload["src_z_ready"])
    tags = int(fmopas.dispatch_payload["src_z_rob_tags"])
    for source_lane in (0, 4):
        assert not ((ready >> source_lane) & 1), (
            f"FMOPAS ZRF source lane {source_lane} unexpectedly ready"
        )
        tag = (tags >> (source_lane * 4)) & 0xF
        assert tag == zldr.rob_idx, (
            f"FMOPAS source lane {source_lane} producer ROB {tag}, "
            f"expected {zldr.rob_idx}"
        )

    dut._log.info("PIPELINE TRACE SUMMARY")
    for record, (name, _, _, _) in zip(records, TARGET_SPECS.values()):
        dut._log.info(
            "%s pc=0x%08x rob=%d pipe=%s frontdoor=%d dispatch=%d "
            "raw_complete=%d rob_complete=%d retire=%d commits=%s",
            name,
            record.pc,
            record.rob_idx,
            record.pipe,
            record.frontdoor_cycle,
            record.dispatch_cycle,
            record.raw_completion_cycle,
            record.completion_cycle,
            record.retire_cycle,
            record.commit_kinds,
        )
    dut._log.info(
        "FMOPAS dispatch sources: ready=0x%02x producer_tags=0x%08x",
        ready,
        tags,
    )
    return records


def validate_memory_events(suite):
    requests = [
        event
        for event in suite.logger.events
        if event.kind == EventKind.MEMORY_REQUEST
    ]
    responses = [
        event
        for event in suite.logger.events
        if event.kind == EventKind.MEMORY_RESPONSE
    ]
    faults = [
        event
        for event in suite.logger.events
        if event.kind == EventKind.MEMORY_FAULT
    ]

    expected_requests = (
        (0, INPUT_ADDR, bytes(INPUT_VECTOR[:BEAT_BYTES]), 0),
        (0, INPUT_ADDR + BEAT_BYTES, bytes(INPUT_VECTOR[BEAT_BYTES:]), 1),
        (1, OUTPUT_ADDR, bytes(EXPECTED_OUTPUT[:BEAT_BYTES]), 0),
        (1, OUTPUT_ADDR + BEAT_BYTES, bytes(EXPECTED_OUTPUT[BEAT_BYTES:]), 1),
    )
    assert len(requests) == len(expected_requests)
    for index, (event, expected) in enumerate(zip(requests, expected_requests)):
        write, address, data, last = expected
        payload = event.payload
        assert payload["write"] == write
        assert payload["address"] == address
        assert payload["last"] == last
        if write:
            observed = int(payload["data"]).to_bytes(BEAT_BYTES, "little")
            assert observed == data, f"store request {index} data mismatch"
            assert payload["wstrb"] == 0xFFFF_FFFF

    assert len(responses) == 2
    for index, event in enumerate(responses):
        expected = bytes(
            INPUT_VECTOR[index * BEAT_BYTES : (index + 1) * BEAT_BYTES]
        )
        observed = int(event.payload["data"]).to_bytes(BEAT_BYTES, "little")
        assert observed == expected, f"load response {index} data mismatch"
        assert event.payload["last"] == int(index == 1)
    assert not faults, f"unexpected memory faults: {faults}"
    return len(requests), len(responses)


@cocotb.test()
async def core_mini_matrix_compute_lsu_stage1_trace_dtc(dut):
    dut._log.info("Matrix stage-1 monitor calibration: ZLDR -> FMOPAS -> ST1W")
    fixture = await Fixture.Create(dut)
    elf_path = runfiles.Create().Rlocation(ELF_RUNFILE)
    assert elf_path is not None, f"ELF missing from Bazel runfiles: {ELF_RUNFILE}"
    await load_and_check_elf(dut, fixture, elf_path)

    await fixture.core_mini_axi.write(INPUT_ADDR, INPUT_VECTOR)
    input_readback = await fixture.core_mini_axi.read(INPUT_ADDR, VECTOR_BYTES)
    assert np.array_equal(input_readback, INPUT_VECTOR)

    output_base = OUTPUT_ADDR - GUARD_BYTES
    output_size = GUARD_BYTES + VECTOR_BYTES + GUARD_BYTES
    initial_output = np.full(output_size, GUARD_VALUE, dtype=np.uint8)
    await fixture.core_mini_axi.write(output_base, initial_output)
    await fixture.write_word(START_SYMBOL, 0)

    await fixture.core_mini_axi.execute_from(fixture.entry_point)
    await wait_for_status(dut, fixture, 0x1000)

    suite = MatrixMonitorSuite(dut)
    monitor_task = cocotb.start_soon(
        suite.run_until(
            lambda: suite.collector.retired_at_least(TARGET_SPECS.keys()),
            TRACE_TIMEOUT_CYCLES,
        )
    )
    await fixture.write_word(START_SYMBOL, START_MAGIC)

    cpu_state, elapsed_cycles = await wait_until_halt_or_fault(dut)
    monitor_cycles = await monitor_task
    status = await read_status(fixture)

    assert cpu_state == "halted", (
        f"CPU {cpu_state} after {elapsed_cycles} cycles, status=0x{status:08x}"
    )
    assert status == 0x2000, f"stage-1 status=0x{status:08x}"

    suite.checker.assert_clean()
    validate_pipeline(dut, suite)
    request_count, response_count = validate_memory_events(suite)

    expected_region = initial_output.copy()
    expected_region[GUARD_BYTES : GUARD_BYTES + VECTOR_BYTES] = EXPECTED_OUTPUT
    actual_region = await fixture.core_mini_axi.read(output_base, output_size)
    assert np.array_equal(actual_region, expected_region), (
        "ST1W output or guard region mismatch"
    )

    final_input = await fixture.core_mini_axi.read(INPUT_ADDR, VECTOR_BYTES)
    assert np.array_equal(final_input, INPUT_VECTOR), "ZLDR source was modified"

    zrf = zrf_mem_handle(dut)
    z0 = int(zrf[0].value).to_bytes(VECTOR_BYTES, "little")
    assert z0 == bytes(INPUT_VECTOR), "final ZRF Z0 mismatch"

    suite.log_summary()
    suite.write_artifacts("matrix_compute_lsu_stage1_trace")
    await ClockCycles(dut.io_aclk, 2)
    dut._log.info(
        "Matrix stage-1 PASS: retired=%d requests=%d responses=%d "
        "monitor_cycles=%d cpu_cycles=%d",
        len(suite.collector.retired),
        request_count,
        response_count,
        monitor_cycles,
        elapsed_cycles,
    )
