"""Backdoor access helpers for the TFLM-driven MobileNet MatrixCore flow."""

import re
from dataclasses import dataclass

import numpy as np
from cocotb.handle import Immediate


ZA_PE_ROWS = 16
ZA_PE_COLS = 16
ZA_CELL_BYTES = 4
ZA_MATRIX_BYTES = 64


@dataclass
class MatrixBackdoorHandles:
    zrf_mem: object
    prf_mem: object
    msrf_mem: object
    za_array: object


_INDEXED_CHILD_RE = re.compile(r"^([A-Za-z_][A-Za-z0-9_$]*)\[(\d+)\]$")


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


def resolve_dut_path(dut, candidates, label, log_success=True):
    for path in candidates:
        handle = dut
        walked = []
        try:
            names = path.split(".")
            for index, name in enumerate(names):
                walked.append(name)
                try:
                    handle = resolve_child(handle, name)
                except AttributeError as exc:
                    remaining = ".".join(names[index:])
                    try:
                        handle = resolve_literal_child(handle, remaining)
                        walked[-1] = remaining
                        break
                    except AttributeError:
                        raise exc
            if log_success:
                dut._log.info("resolved %s at dut.%s", label, path)
            return handle
        except AttributeError as exc:
            dut._log.warning(
                "resolve %s failed at dut.%s while checking dut.%s: %s",
                label,
                ".".join(walked),
                path,
                exc,
            )
    raise RuntimeError(f"cannot resolve {label}; checked: {candidates}")


class ZaFlatCellOutputs:
    def __init__(self, pe_array, row, col):
        prefix = f"ROW[{row}].COL[{col}]"
        self.o_za_val_0 = getattr(pe_array, f"{prefix}.pe_za_0")
        self.o_za_val_1 = getattr(pe_array, f"{prefix}.pe_za_1")
        self.o_za_val_2 = getattr(pe_array, f"{prefix}.pe_za_2")
        self.o_za_val_3 = getattr(pe_array, f"{prefix}.pe_za_3")
        self.za_slots = None
        for mem_name in (
            f"{prefix}.u_PE_Node.u_ZA_Mem",
            f"{prefix}.u_ZA_Mem",
        ):
            try:
                self.za_slots = resolve_za_slots_from_mem(
                    resolve_literal_child(pe_array, mem_name)
                )
                if self.za_slots is not None:
                    break
            except AttributeError:
                pass


def resolve_za_slots_from_mem(za_mem):
    slots_root = None
    try:
        slots_root = resolve_literal_child(za_mem, "za_slots")
    except AttributeError:
        pass

    slots = []
    for row in range(ZA_CELL_BYTES):
        slot_row = []
        for col in range(ZA_CELL_BYTES):
            candidates = []
            if slots_root is not None:
                candidates.append(lambda r=row, c=col: slots_root[r][c])
                candidates.append(lambda r=row, c=col: slots_root[r * ZA_CELL_BYTES + c])
            candidates.extend(
                [
                    lambda r=row, c=col: resolve_literal_child(za_mem, f"za_slots[{r}][{c}]"),
                    lambda r=row, c=col: resolve_literal_child(
                        za_mem, f"za_slots__BRA__{r}__KET____BRA__{c}__KET__"
                    ),
                ]
            )

            slot = None
            for candidate in candidates:
                try:
                    slot = candidate()
                    break
                except (AttributeError, TypeError, IndexError, KeyError):
                    continue
            if slot is None:
                return None
            slot_row.append(slot)
        slots.append(slot_row)
    return slots


def za_cell_slot_handles(cell):
    slots = getattr(cell, "za_slots", None)
    if slots is not None:
        return slots
    return resolve_za_slots_from_mem(cell)


def resolve_za_cell_handles(dut):
    flat_array_path = "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array.u_pe_array"
    try:
        pe_array = resolve_dut_path(dut, [flat_array_path], "ZA PE array root")
        getattr(pe_array, "ROW[0].COL[0].pe_za_0")
        dut._log.info("resolved ZA cells through flattened PE pe_za_* outputs")
        return [
            [ZaFlatCellOutputs(pe_array, row, col) for col in range(ZA_PE_COLS)]
            for row in range(ZA_PE_ROWS)
        ]
    except (RuntimeError, AttributeError) as exc:
        dut._log.warning("flattened ZA pe_za_* resolution unavailable: %s", exc)

    path_patterns = [
        (
            "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array."
            "u_pe_array.ROW[{row}].COL[{col}].u_PE_Node.u_ZA_Mem"
        ),
        (
            "core.matrixCore.wrapper.u_backend.u_compute.u_pe_za_array."
            "u_pe_array.ROW__BRA__{row}__KET__.COL__BRA__{col}__KET__."
            "u_PE_Node.u_ZA_Mem"
        ),
    ]

    last_error = None
    for pattern in path_patterns:
        try:
            handle = resolve_dut_path(
                dut,
                [pattern.format(row=0, col=0)],
                "ZA[0][0] cell",
                log_success=False,
            )
            getattr(handle, "o_za_val_0")
        except (RuntimeError, AttributeError) as exc:
            last_error = exc
            continue

        dut._log.info("resolved ZA cells through hierarchical ZA memory outputs")
        return [
            [
                resolve_dut_path(
                    dut,
                    [pattern.format(row=row, col=col)],
                    f"ZA[{row}][{col}] cell",
                    log_success=False,
                )
                for col in range(ZA_PE_COLS)
            ]
            for row in range(ZA_PE_ROWS)
        ]

    raise RuntimeError(f"cannot resolve ZA cell outputs: {last_error}")


def _za_slot_cell_count(za_array):
    count = 0
    for row in range(ZA_PE_ROWS):
        for col in range(ZA_PE_COLS):
            try:
                if za_cell_slot_handles(za_array[row][col]) is not None:
                    count += 1
            except AttributeError:
                pass
    return count


def find_matrix_handles(dut):
    zrf_mem = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
            "matrixCore.wrapper.u_backend.u_zrf.u_zrf.mem",
        ],
        "ZRF memory",
    )
    prf_mem = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
            "matrixCore.wrapper.u_backend.u_prf.u_prf.mem",
        ],
        "PRF memory",
    )
    msrf_mem = resolve_dut_path(
        dut,
        [
            "core.matrixCore.wrapper.u_backend.u_msrf.mem",
            "MatrixRvvCoreMini.core.matrixCore.wrapper.u_backend.u_msrf.mem",
            "matrixCore.wrapper.u_backend.u_msrf.mem",
        ],
        "MSRF memory",
    )
    za_array = resolve_za_cell_handles(dut)
    slot_cells = _za_slot_cell_count(za_array)
    dut._log.info(
        "Matrix TFLM backdoor handles: zrf=ok prf=ok msrf=ok "
        "za_read=%dx%d za_write_slots=%d/%d clear_mode=ZERO_TILES",
        ZA_PE_ROWS,
        ZA_PE_COLS,
        slot_cells,
        ZA_PE_ROWS * ZA_PE_COLS,
    )
    return MatrixBackdoorHandles(zrf_mem, prf_mem, msrf_mem, za_array)


def write_packed(handle, value):
    if hasattr(handle, "set"):
        handle.set(Immediate(value))
    else:
        handle.value = value


def write_zrf_checked(handles, reg, value):
    write_packed(handles.zrf_mem[reg], value)
    readback = int(handles.zrf_mem[reg].value)
    assert readback == value, (
        f"ZRF preload/readback mismatch for Z{reg}: "
        f"read=0x{readback:0128x}, expected=0x{value:0128x}"
    )


def write_zrf(handles, reg, value):
    write_packed(handles.zrf_mem[reg], value)


def write_prf_checked(handles, reg, value):
    write_packed(handles.prf_mem[reg], value)
    readback = int(handles.prf_mem[reg].value)
    assert readback == value, (
        f"PRF preload/readback mismatch for P{reg}: "
        f"read=0x{readback:016x}, expected=0x{value:016x}"
    )


def write_prf(handles, reg, value):
    write_packed(handles.prf_mem[reg], value)


def write_msrf_checked(handles, reg, value):
    write_packed(handles.msrf_mem[reg], value)
    readback = int(handles.msrf_mem[reg].value)
    assert readback == value, (
        f"MSRF preload/readback mismatch for M{reg}: "
        f"read=0x{readback:08x}, expected=0x{value:08x}"
    )


def write_msrf(handles, reg, value):
    write_packed(handles.msrf_mem[reg], value)


def write_za_64x64_backdoor_checked(handles, za):
    missing = []
    for pe_row in range(ZA_PE_ROWS):
        for pe_col in range(ZA_PE_COLS):
            slots = za_cell_slot_handles(handles.za_array[pe_row][pe_col])
            if slots is None:
                missing.append((pe_row, pe_col))
                continue
            for local_row in range(ZA_CELL_BYTES):
                for local_col in range(ZA_CELL_BYTES):
                    value = int(
                        za[
                            pe_row * ZA_CELL_BYTES + local_row,
                            pe_col * ZA_CELL_BYTES + local_col,
                        ]
                    )
                    write_packed(slots[local_row][local_col], value)
    if missing:
        raise RuntimeError(f"ZA slot backdoor unavailable for PE cells: {missing[:8]}")


def read_za_64x64_bytes(handles):
    za = np.zeros((ZA_MATRIX_BYTES, ZA_MATRIX_BYTES), dtype=np.uint8)
    for pe_row in range(ZA_PE_ROWS):
        for pe_col in range(ZA_PE_COLS):
            cell = handles.za_array[pe_row][pe_col]
            for local_row in range(ZA_CELL_BYTES):
                word = int(getattr(cell, f"o_za_val_{local_row}").value) & 0xFFFF_FFFF
                for local_col in range(ZA_CELL_BYTES):
                    za[
                        pe_row * ZA_CELL_BYTES + local_row,
                        pe_col * ZA_CELL_BYTES + local_col,
                    ] = (word >> (8 * local_col)) & 0xFF
    return za


def clear_za_s32_plane0(handles):
    write_za_64x64_backdoor_checked(
        handles, np.zeros((ZA_MATRIX_BYTES, ZA_MATRIX_BYTES), dtype=np.uint8)
    )


def read_za_s32_tile_plane0(handles):
    za = read_za_64x64_bytes(handles)
    out = np.zeros((16, 16), dtype=np.int32)
    for row in range(16):
        for col in range(16):
            b0 = int(za[4 * row + 0, 4 * col + 0])
            b1 = int(za[4 * row + 0, 4 * col + 1])
            b2 = int(za[4 * row + 0, 4 * col + 2])
            b3 = int(za[4 * row + 0, 4 * col + 3])
            word = b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
            if word & 0x8000_0000:
                word -= 0x1_0000_0000
            out[row, col] = word
    return out


def write_mobile_smopa_operands(handles, packed, sentinel, verify=True):
    write_zrf_fn = write_zrf_checked if verify else write_zrf
    write_prf_fn = write_prf_checked if verify else write_prf
    write_msrf_fn = write_msrf_checked if verify else write_msrf
    write_zrf_fn(handles, 2, packed["z2"])
    write_zrf_fn(handles, 3, packed["z3"])
    write_prf_fn(handles, 5, packed["p5"])
    write_prf_fn(handles, 7, packed["p7"])
    for index in range(16):
        write_msrf_fn(
            handles,
            index,
            (int(sentinel) ^ (index * 0x01010101)) & 0xFFFF_FFFF,
        )
