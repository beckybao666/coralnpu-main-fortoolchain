"""Reusable passive monitors for the Matrix backend pipeline."""

from collections import Counter, defaultdict, deque
from dataclasses import dataclass, field
from enum import Enum
import csv
import json
import os
from pathlib import Path
import re
from typing import Callable

from cocotb.triggers import ReadOnly, RisingEdge
import numpy as np


class EventKind(str, Enum):
    FRONTDOOR = "frontdoor"
    FRONTDOOR_STALL = "frontdoor_stall"
    DISPATCH = "dispatch"
    MEMORY_REQUEST = "memory_request"
    MEMORY_REQUEST_STALL = "memory_request_stall"
    MEMORY_RESPONSE = "memory_response"
    MEMORY_FAULT = "memory_fault"
    LSU_WRITEBACK = "lsu_writeback"
    COMPUTE_WRITEBACK = "compute_writeback"
    LSU_DONE = "lsu_done"
    ROB_COMPLETE = "rob_complete"
    RETIRE = "retire"


@dataclass
class MatrixEvent:
    cycle: int
    kind: EventKind
    source: str
    pc: int | None = None
    inst: int | None = None
    rob_idx: int | None = None
    pipe: str | None = None
    payload: dict[str, object] = field(default_factory=dict)

    def to_dict(self):
        return {
            "cycle": self.cycle,
            "event": self.kind.value,
            "source": self.source,
            "pc": self.pc,
            "inst": self.inst,
            "rob_idx": self.rob_idx,
            "pipe": self.pipe,
            "payload": self.payload,
        }


@dataclass
class InstructionRecord:
    pc: int
    inst: int
    rob_idx: int
    pipe: str
    frontdoor_cycle: int | None
    dispatch_cycle: int
    dispatch_payload: dict[str, object]
    raw_events: list[MatrixEvent] = field(default_factory=list)
    completion_cycle: int | None = None
    completion_payload: dict[str, object] = field(default_factory=dict)
    retire_cycle: int | None = None
    commit_kinds: tuple[str, ...] = ()

    @property
    def raw_completion_cycle(self):
        if not self.raw_events:
            return None
        return min(event.cycle for event in self.raw_events)


class EventBus:
    """Synchronous equivalent of a UVM analysis port."""

    def __init__(self):
        self._subscribers: list[Callable[[MatrixEvent], None]] = []

    def subscribe(self, callback):
        self._subscribers.append(callback)

    def publish(self, event):
        for callback in self._subscribers:
            callback(event)


class InstructionProgressLogger:
    """Logs instruction progress immediately so simulator aborts stay diagnosable."""

    def __init__(self, log, expected_ops, stall_repeat=32):
        self.log = log
        self.expected_ops = tuple(expected_ops)
        self.stall_repeat = stall_repeat
        self.frontdoor_index = 0
        self.dispatch_index = 0
        self.retire_index = 0
        self._stall_key = None
        self._stall_repeats = 0

    def _op(self, index):
        if index >= len(self.expected_ops):
            return {"name": "<unexpected-extra-instruction>", "word": None}
        return self.expected_ops[index]

    def _next_name(self, index):
        if index >= len(self.expected_ops):
            return "<end>"
        return self.expected_ops[index]["name"]

    @staticmethod
    def _match(op, event):
        return op.get("word") == event.inst

    def _log_lifecycle(self, label, index, event, detail=""):
        op = self._op(index)
        next_name = self._next_name(index + 1)
        self.log.info(
            "RAW PROGRESS %s %d/%d cycle=%d pc=0x%08x "
            "inst=0x%08x op=%s match=%s%s next=%s",
            label,
            index + 1,
            len(self.expected_ops),
            event.cycle,
            event.pc or 0,
            event.inst or 0,
            op["name"],
            "yes" if self._match(op, event) else "NO",
            detail,
            next_name,
        )

    def _log_stall(self, event):
        index = self.frontdoor_index
        op = self._op(index)
        payload = event.payload
        self.log.info(
            "RAW PROGRESS STALL     pending=%d/%d cycle=%d pc=0x%08x "
            "inst=0x%08x op=%s match=%s repeats=%d "
            "ready(lsu=%s compute=%s rob=%s)",
            index + 1,
            len(self.expected_ops),
            event.cycle,
            event.pc or 0,
            event.inst or 0,
            op["name"],
            "yes" if self._match(op, event) else "NO",
            self._stall_repeats,
            payload.get("lsu_ready", "?"),
            payload.get("compute_ready", "?"),
            payload.get("rob_ready", "?"),
        )

    def on_event(self, event):
        if event.kind == EventKind.FRONTDOOR_STALL:
            key = (self.frontdoor_index, event.pc, event.inst)
            if key != self._stall_key:
                self._stall_key = key
                self._stall_repeats = 1
                self._log_stall(event)
            else:
                self._stall_repeats += 1
                if (
                    self.stall_repeat > 0
                    and self._stall_repeats % self.stall_repeat == 0
                ):
                    self._log_stall(event)
            return

        if event.kind == EventKind.FRONTDOOR:
            index = self.frontdoor_index
            self.frontdoor_index += 1
            self._stall_key = None
            self._stall_repeats = 0
            self._log_lifecycle("FRONTDOOR", index, event)
            return

        if event.kind == EventKind.DISPATCH:
            index = self.dispatch_index
            self.dispatch_index += 1
            self._log_lifecycle(
                "DISPATCH",
                index,
                event,
                f" pipe={event.pipe} rob={event.rob_idx}",
            )
            return

        if event.kind == EventKind.RETIRE:
            index = self.retire_index
            self.retire_index += 1
            commit = ",".join(event.payload.get("commit_kinds", ())) or "none"
            self._log_lifecycle(
                "RETIRE",
                index,
                event,
                f" rob={event.rob_idx} commit={commit}",
            )


def _int(handle, name):
    return int(getattr(handle, name).value)


def _optional_int(handle, name, default=0):
    signal = getattr(handle, name, None)
    if signal is None:
        return default
    return int(signal.value)


def _resolve_literal_child(handle, name):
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


_INDEXED_CHILD_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_$]*)\[(\d+)\]$")


def _resolve_child(handle, name):
    match = _INDEXED_CHILD_RE.match(name)
    if match:
        base_name = match.group(1)
        index = int(match.group(2))
        try:
            return _resolve_literal_child(handle, base_name)[index]
        except (AttributeError, TypeError, IndexError, KeyError):
            pass
        try:
            return handle[index]
        except (AttributeError, TypeError, IndexError, KeyError):
            pass
    return _resolve_literal_child(handle, name)


def resolve_dut_path(dut, candidates, label):
    for path in candidates:
        handle = dut
        try:
            names = path.split(".")
            for index, name in enumerate(names):
                try:
                    handle = _resolve_child(handle, name)
                except AttributeError as exc:
                    remaining = ".".join(names[index:])
                    try:
                        handle = _resolve_literal_child(handle, remaining)
                        break
                    except AttributeError:
                        raise exc
            dut._log.info("resolved %s at dut.%s", label, path)
            return handle
        except AttributeError:
            continue
    raise RuntimeError(f"cannot resolve {label}; checked: {candidates}")


class _ZaFlatCellOutputs:
    def __init__(self, pe_array, row, col):
        prefix = f"ROW[{row}].COL[{col}]"
        self.o_za_val_0 = _resolve_literal_child(
            pe_array, f"{prefix}.pe_za_0"
        )
        self.o_za_val_1 = _resolve_literal_child(
            pe_array, f"{prefix}.pe_za_1"
        )
        self.o_za_val_2 = _resolve_literal_child(
            pe_array, f"{prefix}.pe_za_2"
        )
        self.o_za_val_3 = _resolve_literal_child(
            pe_array, f"{prefix}.pe_za_3"
        )


def resolve_za_cell_handles(dut):
    """Resolve the 16x16 PE-local ZA row-word outputs."""

    flat_paths = [
        "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array.u_pe_array",
        (
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_compute."
            "u_pe_za_array.u_pe_array"
        ),
        "matrixCore.wrapper.u_backend.u_compute.u_pe_za_array.u_pe_array",
    ]
    try:
        pe_array = resolve_dut_path(dut, flat_paths, "ZA PE array root")
        _resolve_literal_child(pe_array, "ROW[0].COL[0].pe_za_0")
        return [
            [_ZaFlatCellOutputs(pe_array, row, col) for col in range(16)]
            for row in range(16)
        ]
    except (RuntimeError, AttributeError):
        pass

    path_patterns = [
        (
            "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array."
            "u_pe_array.ROW[{row}].COL[{col}].u_PE_Node.u_ZA_Mem"
        ),
        (
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_compute."
            "u_pe_za_array.u_pe_array.ROW[{row}].COL[{col}]."
            "u_PE_Node.u_ZA_Mem"
        ),
        (
            "matrixCore.wrapper.u_backend.u_compute.u_pe_za_array."
            "u_pe_array.ROW[{row}].COL[{col}].u_PE_Node.u_ZA_Mem"
        ),
    ]
    for pattern in path_patterns:
        try:
            first = resolve_dut_path(
                dut,
                [pattern.format(row=0, col=0)],
                "ZA[0][0] cell",
            )
            getattr(first, "o_za_val_0")
        except (RuntimeError, AttributeError):
            continue

        cells = []
        for row in range(16):
            cells.append(
                [
                    resolve_dut_path(
                        dut,
                        [pattern.format(row=row, col=col)],
                        f"ZA[{row}][{col}] cell",
                    )
                    for col in range(16)
                ]
            )
        return cells

    raise RuntimeError("cannot resolve complete ZA cell outputs")


def read_za_64x64_bytes(za_cells):
    """Return physical ZA as global rows and byte columns."""

    za = np.zeros((64, 64), dtype=np.uint8)
    for pe_row in range(16):
        for pe_col in range(16):
            cell = za_cells[pe_row][pe_col]
            for local_row in range(4):
                word = int(
                    getattr(cell, f"o_za_val_{local_row}").value
                ) & 0xFFFF_FFFF
                begin = pe_col * 4
                za[pe_row * 4 + local_row, begin : begin + 4] = (
                    np.frombuffer(word.to_bytes(4, "little"), dtype=np.uint8)
                )
    return za


def resolve_matrix_backend(dut):
    return resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend",
            "matrixCore.wrapper.u_backend",
        ],
        "Matrix backend",
    )


class PassiveMonitor:
    def __init__(self, backend, bus):
        self.backend = backend
        self.bus = bus

    def emit(self, cycle, kind, source, **kwargs):
        self.bus.publish(
            MatrixEvent(cycle=cycle, kind=kind, source=source, **kwargs)
        )


class InstructionMonitor(PassiveMonitor):
    def sample(self, cycle):
        if not _int(self.backend, "i_inst_valid"):
            return

        if _int(self.backend, "dispatch_ready"):
            self.emit(
                cycle,
                EventKind.FRONTDOOR,
                "frontdoor",
                pc=_int(self.backend, "i_inst_pc"),
                inst=_int(self.backend, "i_inst_inst"),
            )
            return

        self.emit(
            cycle,
            EventKind.FRONTDOOR_STALL,
            "frontdoor",
            pc=_int(self.backend, "i_inst_pc"),
            inst=_int(self.backend, "i_inst_inst"),
            payload={
                "lsu_ready": _optional_int(self.backend, "lsu_disp_ready"),
                "compute_ready": _optional_int(
                    self.backend, "comp_disp_ready"
                ),
                "rob_ready": _optional_int(self.backend, "alloc_ready"),
            },
        )


class DispatchMonitor(PassiveMonitor):
    def sample(self, cycle):
        if not (
            _int(self.backend, "alloc_valid")
            and _int(self.backend, "alloc_ready")
        ):
            return

        comp_valid = _int(self.backend, "comp_disp_valid")
        lsu_valid = _int(self.backend, "lsu_disp_valid")
        if comp_valid:
            pipe = "compute"
        elif lsu_valid:
            pipe = "lsu"
        else:
            pipe = "immediate"

        self.emit(
            cycle,
            EventKind.DISPATCH,
            "dispatch",
            pc=_int(self.backend, "alloc_pc"),
            inst=_int(self.backend, "alloc_inst"),
            rob_idx=_int(self.backend, "alloc_idx"),
            pipe=pipe,
            payload={
                "compute_valid": comp_valid,
                "lsu_valid": lsu_valid,
                "compute_rob_idx": _optional_int(
                    self.backend, "comp_disp_rob_idx"
                ),
                "lsu_rob_idx": _optional_int(
                    self.backend, "lsu_disp_rob_idx"
                ),
                "src_z_ready": _optional_int(
                    self.backend, "comp_disp_src_z_ready"
                ),
                "src_z_rob_tags": _optional_int(
                    self.backend, "comp_disp_src_z_rob_idx"
                ),
            },
        )


class MemoryMonitor(PassiveMonitor):
    def sample(self, cycle):
        req_valid = _int(self.backend, "o_mem_req_valid")
        req_ready = _int(self.backend, "i_mem_req_ready")
        if req_valid and req_ready:
            self.emit(
                cycle,
                EventKind.MEMORY_REQUEST,
                "memory",
                pipe="lsu",
                payload={
                    "write": _int(self.backend, "o_mem_req_write"),
                    "address": _int(self.backend, "o_mem_req_addr"),
                    "data": _int(self.backend, "o_mem_req_data"),
                    "wstrb": _int(self.backend, "o_mem_req_wstrb"),
                    "last": _int(self.backend, "o_mem_req_last"),
                },
            )
        elif req_valid:
            self.emit(
                cycle,
                EventKind.MEMORY_REQUEST_STALL,
                "memory",
                pipe="lsu",
                payload={
                    "write": _int(self.backend, "o_mem_req_write"),
                    "address": _int(self.backend, "o_mem_req_addr"),
                    "last": _int(self.backend, "o_mem_req_last"),
                },
            )

        if _int(self.backend, "i_lsu_valid"):
            self.emit(
                cycle,
                EventKind.MEMORY_RESPONSE,
                "memory",
                pipe="lsu",
                payload={
                    "data": _int(self.backend, "i_lsu_data"),
                    "last": _int(self.backend, "i_lsu_last"),
                },
            )

        if _int(self.backend, "i_mem_fault_valid"):
            self.emit(
                cycle,
                EventKind.MEMORY_FAULT,
                "memory",
                pipe="lsu",
                payload={
                    "cause": _optional_int(self.backend, "i_mem_fault_cause"),
                },
            )


class WritebackMonitor(PassiveMonitor):
    def sample(self, cycle):
        if _int(self.backend, "lsu_wb_we") and _int(
            self.backend, "lsu_wb_ack"
        ):
            self.emit(
                cycle,
                EventKind.LSU_WRITEBACK,
                "lsu_arb",
                rob_idx=_int(self.backend, "lsu_wb_rob_idx"),
                pipe="lsu",
                payload={
                    "waddr": _int(self.backend, "lsu_wb_waddr"),
                    "we_byte": _int(self.backend, "lsu_wb_we_byte"),
                    "exception": _int(self.backend, "lsu_wb_exception"),
                    "cause": _int(self.backend, "lsu_wb_cause"),
                },
            )

        if _int(self.backend, "comp_wb_we") and _int(
            self.backend, "comp_wb_ack"
        ):
            self.emit(
                cycle,
                EventKind.COMPUTE_WRITEBACK,
                "compute_arb",
                rob_idx=_int(self.backend, "comp_wb_rob_idx"),
                pipe="compute",
                payload={
                    "waddr": _int(self.backend, "comp_wb_waddr"),
                    "we_byte": _int(self.backend, "comp_wb_we_byte"),
                    "exception": _int(self.backend, "comp_wb_exception"),
                    "cause": _int(self.backend, "comp_wb_cause"),
                },
            )

        if _int(self.backend, "lsu_done_raw_valid"):
            self.emit(
                cycle,
                EventKind.LSU_DONE,
                "lsu_done",
                rob_idx=_int(self.backend, "lsu_done_raw_rob_idx"),
                pipe="lsu",
            )

        if _int(self.backend, "wb_valid"):
            if _optional_int(self.backend, "arb_wb_valid"):
                source = "arb"
            elif _optional_int(self.backend, "lsu_done_valid"):
                source = "lsu_done"
            else:
                source = "immediate"
            self.emit(
                cycle,
                EventKind.ROB_COMPLETE,
                source,
                rob_idx=_int(self.backend, "wb_idx"),
                payload={
                    "exception": _int(self.backend, "wb_exception"),
                    "cause": _int(self.backend, "wb_cause"),
                    "fflags": _int(self.backend, "wb_fflags"),
                },
            )


class RetireMonitor(PassiveMonitor):
    _COMMIT_SIGNALS = (
        ("zrf", "retire_zrf_we"),
        ("prf", "retire_prf_we"),
        ("msrf", "retire_msrf_we"),
        ("za", "retire_za_commit_valid"),
    )

    def sample(self, cycle):
        if not (
            _int(self.backend, "retire_valid")
            and _int(self.backend, "retire_ready")
        ):
            return

        commit_kinds = [
            name
            for name, signal in self._COMMIT_SIGNALS
            if _optional_int(self.backend, signal)
        ]
        self.emit(
            cycle,
            EventKind.RETIRE,
            "retire",
            pc=_int(self.backend, "retire_pc"),
            inst=_int(self.backend, "retire_inst"),
            payload={
                "commit_kinds": commit_kinds,
                "exception": _optional_int(
                    self.backend, "retire_exception"
                ),
                "zrf_waddr": _optional_int(
                    self.backend, "retire_zrf_waddr"
                ),
                "prf_waddr": _optional_int(
                    self.backend, "retire_prf_waddr"
                ),
            },
        )


class PipelineCollector:
    """Correlates passive events into per-instruction lifecycles."""

    _RAW_KINDS = {
        EventKind.LSU_WRITEBACK,
        EventKind.COMPUTE_WRITEBACK,
        EventKind.LSU_DONE,
    }

    def __init__(self):
        self.frontdoor_events: list[MatrixEvent] = []
        self._frontdoor_pending = defaultdict(deque)
        self.all_records: list[InstructionRecord] = []
        self.active_by_rob: dict[int, InstructionRecord] = {}
        self.allocation_order: deque[InstructionRecord] = deque()
        self.retired: list[InstructionRecord] = []

    def on_event(self, event):
        if event.kind == EventKind.FRONTDOOR:
            self.frontdoor_events.append(event)
            self._frontdoor_pending[(event.pc, event.inst)].append(event.cycle)
            return

        if event.kind == EventKind.DISPATCH:
            pending = self._frontdoor_pending[(event.pc, event.inst)]
            frontdoor_cycle = pending.popleft() if pending else None
            record = InstructionRecord(
                pc=event.pc,
                inst=event.inst,
                rob_idx=event.rob_idx,
                pipe=event.pipe,
                frontdoor_cycle=frontdoor_cycle,
                dispatch_cycle=event.cycle,
                dispatch_payload=dict(event.payload),
            )
            self.all_records.append(record)
            self.active_by_rob[event.rob_idx] = record
            self.allocation_order.append(record)
            return

        if event.kind in self._RAW_KINDS:
            record = self.active_by_rob.get(event.rob_idx)
            if record is not None:
                record.raw_events.append(event)
            return

        if event.kind == EventKind.ROB_COMPLETE:
            record = self.active_by_rob.get(event.rob_idx)
            if record is not None and record.completion_cycle is None:
                record.completion_cycle = event.cycle
                record.completion_payload = dict(event.payload)
            return

        if event.kind == EventKind.RETIRE and self.allocation_order:
            record = self.allocation_order.popleft()
            event.rob_idx = record.rob_idx
            record.retire_cycle = event.cycle
            record.commit_kinds = tuple(event.payload["commit_kinds"])
            self.active_by_rob.pop(record.rob_idx, None)
            self.retired.append(record)

    def records_for_inst(self, inst):
        return [record for record in self.retired if record.inst == inst]

    def retired_at_least(self, expected_words):
        expected = Counter(expected_words)
        observed = Counter(record.inst for record in self.retired)
        return all(observed[word] >= count for word, count in expected.items())


class LifecycleChecker:
    """Checks protocol invariants without knowing any instruction encoding."""

    _RAW_KINDS = PipelineCollector._RAW_KINDS

    def __init__(self, collector):
        self.collector = collector
        self.errors: list[str] = []

    def _error(self, event, message):
        self.errors.append(f"cycle {event.cycle}: {message}")

    def on_event(self, event):
        if event.kind == EventKind.DISPATCH:
            if event.rob_idx in self.collector.active_by_rob:
                self._error(event, f"ROB {event.rob_idx} reallocated before retire")
            route_count = int(event.payload["compute_valid"]) + int(
                event.payload["lsu_valid"]
            )
            if route_count > 1:
                self._error(event, "instruction dispatched to Compute and LSU together")
            return

        if event.kind in self._RAW_KINDS:
            if event.rob_idx not in self.collector.active_by_rob:
                self._error(
                    event,
                    f"{event.kind.value} references inactive ROB {event.rob_idx}",
                )
            return

        if event.kind == EventKind.ROB_COMPLETE:
            record = self.collector.active_by_rob.get(event.rob_idx)
            if record is None:
                self._error(event, f"completion references inactive ROB {event.rob_idx}")
            elif record.completion_cycle is not None:
                self._error(event, f"duplicate completion for ROB {event.rob_idx}")
            return

        if event.kind == EventKind.RETIRE:
            if not self.collector.allocation_order:
                self._error(event, "retire without an allocated instruction")
                return
            record = self.collector.allocation_order[0]
            if (event.pc, event.inst) != (record.pc, record.inst):
                self._error(
                    event,
                    "retire order mismatch: "
                    f"got pc=0x{event.pc:08x}/inst=0x{event.inst:08x}, "
                    f"expected pc=0x{record.pc:08x}/inst=0x{record.inst:08x}",
                )
            if record.completion_cycle is None:
                self._error(event, f"ROB {record.rob_idx} retired before completion")

    def assert_clean(self):
        if self.errors:
            raise AssertionError(
                "Matrix lifecycle violations:\n" + "\n".join(self.errors)
            )


class CoverageCollector:
    def __init__(self):
        self.events = Counter()
        self.dispatch_pipes = Counter()
        self.commit_kinds = Counter()

    def on_event(self, event):
        self.events[event.kind.value] += 1
        if event.kind == EventKind.DISPATCH:
            self.dispatch_pipes[event.pipe] += 1
        if event.kind == EventKind.RETIRE:
            for kind in event.payload["commit_kinds"]:
                self.commit_kinds[kind] += 1

    def summary(self):
        return {
            "events": dict(self.events),
            "dispatch_pipes": dict(self.dispatch_pipes),
            "commit_kinds": dict(self.commit_kinds),
        }


@dataclass
class FunctionalCoverageBin:
    """One directed functional-coverage bin with reproducible evidence."""

    name: str
    mandatory: bool = True
    metadata: dict[str, object] = field(default_factory=dict)
    hit_count: int = 0
    evidence: list[dict[str, object]] = field(default_factory=list)

    def to_dict(self):
        return {
            "name": self.name,
            "mandatory": self.mandatory,
            "metadata": self.metadata,
            "hit_count": self.hit_count,
            "evidence": self.evidence,
        }


class FunctionalCoverageModel:
    """Small UVM-style covergroup equivalent for directed cocotb tests."""

    def __init__(self, name):
        self.name = name
        self.bins: dict[str, FunctionalCoverageBin] = {}

    def define_bin(self, name, *, mandatory=True, **metadata):
        if name in self.bins:
            raise ValueError(f"duplicate coverage bin: {name}")
        self.bins[name] = FunctionalCoverageBin(
            name=name,
            mandatory=mandatory,
            metadata=dict(metadata),
        )

    def hit(self, name, **evidence):
        if name not in self.bins:
            raise KeyError(f"unknown coverage bin: {name}")
        coverage_bin = self.bins[name]
        coverage_bin.hit_count += 1
        coverage_bin.evidence.append(dict(evidence))

    def missing_mandatory(self):
        return [
            name
            for name, coverage_bin in self.bins.items()
            if coverage_bin.mandatory and coverage_bin.hit_count == 0
        ]

    def assert_complete(self):
        missing = self.missing_mandatory()
        if missing:
            raise AssertionError(
                f"{self.name} missing mandatory coverage bins: {missing}"
            )

    def summary(self):
        hit = sum(coverage_bin.hit_count > 0 for coverage_bin in self.bins.values())
        mandatory = sum(
            coverage_bin.mandatory for coverage_bin in self.bins.values()
        )
        mandatory_hit = sum(
            coverage_bin.mandatory and coverage_bin.hit_count > 0
            for coverage_bin in self.bins.values()
        )
        return {
            "name": self.name,
            "bins": len(self.bins),
            "hit": hit,
            "mandatory": mandatory,
            "mandatory_hit": mandatory_hit,
            "missing_mandatory": self.missing_mandatory(),
        }

    def write_artifacts(self, stem):
        output_dir = Path(
            os.environ.get("TEST_UNDECLARED_OUTPUTS_DIR", os.getcwd())
        )
        output_dir.mkdir(parents=True, exist_ok=True)
        json_path = output_dir / f"{stem}_coverage.json"
        markdown_path = output_dir / f"{stem}_coverage.md"

        payload = {
            "summary": self.summary(),
            "bins": [coverage_bin.to_dict() for coverage_bin in self.bins.values()],
        }
        with json_path.open("w", encoding="utf-8") as stream:
            json.dump(payload, stream, indent=2, sort_keys=True)

        with markdown_path.open("w", encoding="utf-8") as stream:
            summary = payload["summary"]
            stream.write(f"# {self.name}\n\n")
            stream.write(
                f"Mandatory bins: {summary['mandatory_hit']}/"
                f"{summary['mandatory']}\n\n"
            )
            stream.write("| Bin | Status | Hits | Metadata |\n")
            stream.write("| --- | --- | ---: | --- |\n")
            for coverage_bin in self.bins.values():
                status = "HIT" if coverage_bin.hit_count else "MISS"
                metadata = json.dumps(
                    coverage_bin.metadata, sort_keys=True
                ).replace("|", "\\|")
                stream.write(
                    f"| {coverage_bin.name} | {status} | "
                    f"{coverage_bin.hit_count} | `{metadata}` |\n"
                )
        return json_path, markdown_path


class EventLogger:
    def __init__(self):
        self.events: list[MatrixEvent] = []

    def on_event(self, event):
        self.events.append(event)

    def write_artifacts(self, stem):
        output_dir = Path(
            os.environ.get("TEST_UNDECLARED_OUTPUTS_DIR", os.getcwd())
        )
        output_dir.mkdir(parents=True, exist_ok=True)
        json_path = output_dir / f"{stem}.json"
        csv_path = output_dir / f"{stem}.csv"

        with json_path.open("w", encoding="utf-8") as stream:
            json.dump(
                [event.to_dict() for event in self.events],
                stream,
                indent=2,
                sort_keys=True,
            )

        with csv_path.open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(
                stream,
                fieldnames=[
                    "cycle",
                    "event",
                    "source",
                    "pc",
                    "inst",
                    "rob_idx",
                    "pipe",
                    "payload",
                ],
            )
            writer.writeheader()
            for event in self.events:
                row = event.to_dict()
                row["payload"] = json.dumps(row["payload"], sort_keys=True)
                writer.writerow(row)
        return json_path, csv_path


class MatrixMonitorSuite:
    """Samples every Matrix interface on one shared cycle timeline."""

    def __init__(self, dut):
        self.dut = dut
        self.backend = resolve_matrix_backend(dut)
        self.bus = EventBus()
        self.collector = PipelineCollector()
        self.checker = LifecycleChecker(self.collector)
        self.logger = EventLogger()
        self.coverage = CoverageCollector()

        # Checker observes pre-update state; Collector enriches retire events
        # with the ROB index before Logger and Coverage receive them.
        self.bus.subscribe(self.checker.on_event)
        self.bus.subscribe(self.collector.on_event)
        self.bus.subscribe(self.logger.on_event)
        self.bus.subscribe(self.coverage.on_event)

        self.monitors = [
            InstructionMonitor(self.backend, self.bus),
            DispatchMonitor(self.backend, self.bus),
            MemoryMonitor(self.backend, self.bus),
            WritebackMonitor(self.backend, self.bus),
            RetireMonitor(self.backend, self.bus),
        ]

    async def run_until(self, stop_when, timeout_cycles):
        for cycle in range(1, timeout_cycles + 1):
            await RisingEdge(self.dut.io_aclk)
            await ReadOnly()
            for monitor in self.monitors:
                monitor.sample(cycle)
            if stop_when():
                return cycle
        raise AssertionError(
            f"Matrix monitor timeout after {timeout_cycles} cycles"
        )

    def write_artifacts(self, stem):
        paths = self.logger.write_artifacts(stem)
        self.dut._log.info(
            "Matrix event logs: json=%s csv=%s", paths[0], paths[1]
        )
        return paths

    def log_summary(self):
        summary = self.coverage.summary()
        self.dut._log.info(
            "MATRIX MONITOR SUMMARY events=%s pipes=%s commits=%s",
            summary["events"],
            summary["dispatch_pipes"],
            summary["commit_kinds"],
        )
