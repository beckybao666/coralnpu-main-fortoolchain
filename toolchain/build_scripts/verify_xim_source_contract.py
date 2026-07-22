#!/usr/bin/env python3
"""Static source-contract checks for the CoralNPU XIM toolchain integration.

This checker does not replace a Linux toolchain build.  It catches source-tree
drift that is otherwise easy to miss on Windows: incomplete opcode/test
coverage, overlapping fields, mnemonic-to-oracle mismatches, GCC interface
count drift, accidental .word use in normal matrix programs, and changes to
the read-only cocotb/RTL baseline outside the instruction-emission layer.
"""

from __future__ import annotations

import argparse
import hashlib
import re
import sys
from pathlib import Path


EXPECTED_MNEMONICS = (
    "addha addva fmopah fmopas fmopsh fmopss fmopa fmops bfmopa bfmops "
    "smopa smops sumopa sumops umopa umops usmopa usmops "
    "fdot.2 fdot.4 fmla.2s fmla.2sh fmla.4s fmla.4sh fmlal.2d fmlal.4d "
    "sdot.2 sdot.4 udot.2 udot.4 smlal.2 smlal.4 smlall.2 smlall.4 "
    "umlal.2 umlal.4 umlall.2 umlall.4 "
    "mova.tvs8 mova.tvs16 mova.tvs32 mova.tvs64 mova.tvs128 "
    "mova.vts8 mova.vts16 mova.vts32 mova.vts64 mova.vts128 "
    "mova.tvr8 mova.tvr16 mova.tvr32 mova.tvr64 "
    "mova.vtr8 mova.vtr16 mova.vtr32 mova.vtr64 mova.av mova.va "
    "ld1b ld1d ld1h ld1q ld1w ldr st1b st1d st1h st1q st1w str "
    "lim zero "
    "zld1b zld1h zld1w zld1d zldr pldr "
    "zst1b zst1h zst1w zst1d zstr pstr"
).split()
EXPECTED_OPCODE_COUNT = len(EXPECTED_MNEMONICS)
GNU_TOOLCHAIN_REL = Path("toolchain/build_scripts/riscv-gnu-toolchain")

ALLOWED_MATRIX_DIFFS = {
    "tests/cocotb/matrix/ml_ops/BUILD",
    "tests/cocotb/matrix/ml_ops/matrix_instr_asm.h",
    "tests/cocotb/matrix/ml_ops/matrix_frontdoor_encoding.h",
    "tests/cocotb/matrix/ml_ops/matrix_instr_steps.cc",
    "tests/cocotb/matrix/ml_ops/matrix_instr_accum_steps.cc",
    "tests/cocotb/matrix/ml_ops/matrix_instr_sequence_steps.cc",
    "tests/cocotb/matrix/ml_ops/matrix_instr_sequence_encoding.h",
    "tests/cocotb/matrix/ml_ops/matrix_frontdoor_data_path.cc",
    "tests/cocotb/matrix_ml_ops_sequence_cocotb_test.py",
    "tests/cocotb/matrix_frontdoor_data_path_cocotb_test.py",
    "tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.cc",
}

BASELINE_EXPLICIT_FILES = (
    "tests/cocotb/BUILD",
    "tests/cocotb/matrix_ml_ops_cocotb_test.py",
    "tests/cocotb/matrix_ml_ops_accumulate_cocotb_test.py",
    "tests/cocotb/matrix_ml_ops_sequence_cocotb_test.py",
    "tests/cocotb/matrix_frontdoor_data_path_cocotb_test.py",
    "tests/cocotb/matrix_nn_mobilenet_tflm_cocotb_test.py",
)


class Audit:
    def __init__(self) -> None:
        self.failures: list[str] = []
        self.passes: list[str] = []

    def check(self, condition: bool, success: str, failure: str) -> None:
        if condition:
            self.passes.append(success)
        else:
            self.failures.append(failure)

    def fail(self, message: str) -> None:
        self.failures.append(message)


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for block in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def parse_number_macros(text: str, prefix: str) -> dict[str, int]:
    pattern = re.compile(
        rf"^#define\s+{re.escape(prefix)}(\w+)\s+"
        rf"(0x[0-9a-fA-F]+|\d+)\s*(?:/\*.*?\*/\s*)?$",
        re.M,
    )
    return {name: int(value, 0) for name, value in pattern.findall(text)}


def operand_field(token: str) -> str:
    if not token.startswith("Xp"):
        raise ValueError(f"not an XIM operand token: {token}")
    code = token[2:]
    if code.startswith("f"):
        code = code[1:]
    direct = {
        "z": "ZADA",
        "t": "ZN",
        "k": "ZM",
        "v": "RV",
        "sz": "SZ",
        "d": "ZD",
        "g": "PG",
        "r": "RS",
        "i": "V",
        "b": "RN",
        "c": "IMX",
        "e": "LIM_HI",
        "x": "ZMEM_ZN",
        "y": "ZMEM_ZT",
        "h": "ZMEM_P",
        "q": "ZMEM_IMM9",
    }
    if code in direct:
        return direct[code]
    if re.fullmatch(r"n[345]", code):
        return ("RN5" if code == "n5" else "ZN" + code[1])
    if re.fullmatch(r"m[345]", code):
        return ("RM5" if code == "m5" else "ZM" + code[1])
    if code == "n":
        return "PN"
    if code == "m":
        return "PM"
    if re.fullmatch(r"t[1234]", code):
        return "ZAT" + code[1]
    if re.fullmatch(r"[aojl][1234]", code):
        family = {"a": "ZAN", "j": "ZAD", "o": "OFF", "l": "OFFL"}[code[0]]
        if code == "o1":
            return "O1"
        if code == "l1":
            return "OL1"
        return family + code[1]
    if code == "li":
        return "VL"
    if code == "d3":
        return "ZD3"
    raise ValueError(f"unknown XIM operand token: {token}")


def parse_opcodes(text: str) -> list[tuple[str, list[str], str, str]]:
    begin = text.index("/* extensions_xim.  */")
    end = text.index("/* Zbb or zbkb instructions.  */", begin)
    block = text[begin:end]
    pattern = re.compile(
        r'^\{"([^"]+)",\s*0,\s*INSN_CLASS_XIM,\s*"([^"]*)",\s*'
        r"MATCH_(\w+),\s*MASK_(\w+),",
        re.M,
    )
    result = []
    for mnemonic, operands, match_name, mask_name in pattern.findall(block):
        result.append((mnemonic, operands.split(",") if operands else [], match_name, mask_name))
    return result


def encode_operands(match: int, tokens: list[str], values: list[int], masks: dict[str, int], shifts: dict[str, int]) -> int:
    if len(tokens) != len(values):
        raise ValueError(f"operand count {len(values)} does not match template count {len(tokens)}")
    word = match
    for token, value in zip(tokens, values):
        field = operand_field(token)
        if value < 0 or value > masks[field]:
            raise ValueError(f"{token}={value} is outside 0..{masks[field]}")
        word |= value << shifts[field]
    return word & 0xFFFFFFFF


def audit_binutils(root: Path, audit: Audit) -> dict[str, tuple[list[str], int, int]]:
    b = root / GNU_TOOLCHAIN_REL / "binutils"
    opc_c = read(b / "opcodes/riscv-opc.c")
    opc_h = read(b / "include/opcode/riscv-opc.h")
    fields_h = read(b / "include/opcode/riscv.h")
    matches = parse_number_macros(opc_h, "MATCH_")
    fixed_masks = parse_number_macros(opc_h, "MASK_")
    field_masks = parse_number_macros(fields_h, "OP_MASK_")
    field_shifts = parse_number_macros(fields_h, "OP_SH_")
    rows = parse_opcodes(opc_c)
    names = [row[0] for row in rows]
    audit.check(
        len(rows) == EXPECTED_OPCODE_COUNT,
        f"binutils opcode count: {EXPECTED_OPCODE_COUNT}",
        f"binutils opcode count is {len(rows)}, expected {EXPECTED_OPCODE_COUNT}",
    )
    audit.check(
        names == EXPECTED_MNEMONICS,
        "binutils mnemonic order/set: exact",
        f"binutils mnemonic order/set differs from the frozen {EXPECTED_OPCODE_COUNT}-entry contract",
    )

    result: dict[str, tuple[list[str], int, int]] = {}
    for mnemonic, tokens, match_name, mask_name in rows:
        if match_name not in matches or mask_name not in fixed_masks:
            audit.fail(f"{mnemonic}: missing MATCH/MASK macro")
            continue
        match = matches[match_name]
        fixed = fixed_masks[mask_name]
        used = 0
        try:
            for token in tokens:
                field = operand_field(token)
                operand_bits = field_masks[field] << field_shifts[field]
                if used & operand_bits:
                    audit.fail(f"{mnemonic}: operand fields overlap at 0x{used & operand_bits:08x}")
                if fixed & operand_bits:
                    audit.fail(f"{mnemonic}: operand {token} overlaps fixed mask at 0x{fixed & operand_bits:08x}")
                used |= operand_bits
        except KeyError as error:
            audit.fail(f"{mnemonic}: undefined field macro {error}")
            continue
        except ValueError as error:
            audit.fail(f"{mnemonic}: {error}")
            continue
        if (used | fixed) != 0xFFFFFFFF:
            audit.fail(f"{mnemonic}: fields+mask cover 0x{used | fixed:08x}, not 0xffffffff")
        if match & ~fixed:
            audit.fail(f"{mnemonic}: MATCH sets non-fixed bits 0x{match & ~fixed:08x}")
        result[mnemonic] = (tokens, match, fixed)

    opcode_overlap_errors: list[str] = []
    opcode_items = list(result.items())
    for index, (name_a, (_, match_a, mask_a)) in enumerate(opcode_items):
        for name_b, (_, match_b, mask_b) in opcode_items[index + 1:]:
            common_fixed = mask_a & mask_b
            if ((match_a ^ match_b) & common_fixed) == 0:
                opcode_overlap_errors.append(
                    f"{name_a}<->{name_b}: "
                    f"match/mask 0x{match_a:08x}/0x{mask_a:08x} and "
                    f"0x{match_b:08x}/0x{mask_b:08x} overlap"
                )

    audit.check(
        not opcode_overlap_errors,
        "XIM opcode pairwise overlap: none",
        "XIM opcode overlap: " + "; ".join(opcode_overlap_errors[:8]),
    )

    audit.check(
        not any("overlap" in failure or "cover" in failure or "non-fixed" in failure for failure in audit.failures),
        f"binutils {EXPECTED_OPCODE_COUNT}-entry field/mask coverage: exact",
        "binutils field/mask coverage has errors",
    )

    gas_source = read(b / "gas/testsuite/gas/riscv/xim.s")
    gas_rows: list[str] = []
    for line in gas_source.splitlines():
        code = line.split("#", 1)[0].strip()
        if not code or code.endswith(":"):
            continue
        if code.split()[0] in EXPECTED_MNEMONICS:
            gas_rows.append(code)
    gas_names = [code.split()[0] for code in gas_rows]
    missing_gas = [name for name in EXPECTED_MNEMONICS if name not in gas_names]
    audit.check(
        not missing_gas,
        f"GAS/objdump positive opcode coverage: {EXPECTED_OPCODE_COUNT}/{EXPECTED_OPCODE_COUNT}",
        f"GAS positive test misses: {', '.join(missing_gas)}",
    )
    gas_expected = read(b / "gas/testsuite/gas/riscv/xim.d")
    dump_rows = [
        (word, mnemonic.replace(r"\.", "."))
        for word, mnemonic in re.findall(
            r"\+([0-9a-fA-F]{8})\[.*?\]\+([a-z][a-z0-9]*(?:\\\.[a-z0-9]+)?)",
            gas_expected,
        )
    ]
    roundtrip_errors = []
    encoded_rows: list[tuple[int, str]] = []
    for assembly in gas_rows:
        parts = assembly.replace(",", " ").split()
        mnemonic = parts[0]
        try:
            values = [int(value, 0) for value in parts[1:]]
            tokens, match, _ = result[mnemonic]
            encoded_rows.append((encode_operands(match, tokens, values, field_masks, field_shifts), mnemonic))
        except (KeyError, ValueError) as error:
            roundtrip_errors.append(f"{assembly}: {error}")
    if len(encoded_rows) == len(dump_rows):
        for index, ((actual_word, actual_name), (dump_word, dump_name)) in enumerate(zip(encoded_rows, dump_rows), 1):
            if actual_word != int(dump_word, 16) or actual_name != dump_name:
                roundtrip_errors.append(
                    f"row {index}: source {actual_name}/0x{actual_word:08x}, dump {dump_name}/0x{dump_word}"
                )
    else:
        roundtrip_errors.append(f"xim.s rows={len(encoded_rows)}, xim.d rows={len(dump_rows)}")
    audit.check(not roundtrip_errors and len(encoded_rows) == EXPECTED_OPCODE_COUNT,
                f"GAS source -> machine word -> objdump oracle: {EXPECTED_OPCODE_COUNT}/{EXPECTED_OPCODE_COUNT}",
                "GAS/objdump roundtrip mismatch: " + "; ".join(roundtrip_errors[:8]))
    return result


def audit_mnemonic_oracles(root: Path, opcodes: dict[str, tuple[list[str], int, int]], audit: Audit) -> None:
    asm_header = root / "tests/cocotb/matrix/ml_ops/matrix_instr_asm.h"
    if not asm_header.exists():
        audit.fail(f"missing mnemonic oracle map: {asm_header}")
        return
    pattern = re.compile(r'^#define\s+MATRIX_XIM_ASM_(0x[0-9A-Fa-f]+)\s+"([^"]+)"', re.M)
    entries = pattern.findall(read(asm_header))
    audit.check(len(entries) == 56, "single/sequence mnemonic oracle map: 56 entries", f"mnemonic oracle map has {len(entries)} entries, expected 56")
    for encoded, assembly in entries:
        parts = assembly.replace(",", " ").split()
        mnemonic = parts[0]
        try:
            values = [int(value, 0) for value in parts[1:]]
            tokens, match, _ = opcodes[mnemonic]
            actual = encode_operands(match, tokens, values, _field_masks(root), _field_shifts(root))
            expected = int(encoded, 0)
            if actual != expected:
                audit.fail(f"{assembly}: encodes 0x{actual:08x}, oracle is 0x{expected:08x}")
        except (KeyError, ValueError) as error:
            audit.fail(f"cannot validate mnemonic oracle '{assembly}': {error}")
    audit.check(
        not any("oracle" in failure or "cannot validate mnemonic" in failure for failure in audit.failures),
        "56 mnemonic strings encode to the unchanged expected words",
        "one or more mnemonic strings do not encode to their expected words",
    )


def audit_accum_oracles(root: Path, opcodes: dict[str, tuple[list[str], int, int]], audit: Audit) -> None:
    """Rebuild all 36 x 10 accumulate words through the GAS operand contract."""
    base_header = read(root / "tests/cocotb/matrix/ml_ops/matrix_instr_accum_encoding.h")
    emitter = read(root / "tests/cocotb/matrix/ml_ops/matrix_instr_accum_steps.cc")
    base_pattern = re.compile(
        r"return\s+\{(\d+),\s*(kMatrixAccum\w+),\s*0x([0-9A-Fa-f]+),\s*"
        r"(\d+),\s*(\d+),\s*(\d+)\};"
    )
    bases = [
        (int(base), kind, int(funct7, 16), int(zada), int(rv), int(offset))
        for base, kind, funct7, zada, rv, offset in base_pattern.findall(base_header)
    ]
    branch_pattern = re.compile(
        r"funct7\s*==\s*0x([0-9a-fA-F]+)u\).*?"
        r"(MATRIX_ACCUM_EMIT_[A-Z0-9_]+)\(\"([^\"]+)\"\)",
        re.S,
    )
    branch_map = {
        int(funct7, 16): (emitter_macro, mnemonic)
        for funct7, emitter_macro, mnemonic in branch_pattern.findall(emitter)
    }
    audit.check(len(bases) == 36, "accumulate base descriptors: 36", f"accumulate base descriptor count is {len(bases)}, expected 36")
    audit.check(len(branch_map) == 36, "accumulate funct7-to-mnemonic branches: 36", f"accumulate mnemonic branch count is {len(branch_map)}, expected 36")

    masks = _field_masks(root)
    shifts = _field_shifts(root)
    checked = 0
    errors: list[str] = []
    two_vector = {"kMatrixAccumInner2VOff3", "kMatrixAccumInner2VOff2", "kMatrixAccumInner2VO1"}
    for base, kind, funct7, zada, rv, offset in bases:
        branch = branch_map.get(funct7)
        if branch is None:
            errors.append(f"base {base}: no opcode mnemonic for funct7 0x{funct7:02x}")
            continue
        emitter_macro, mnemonic = branch
        if mnemonic not in opcodes:
            errors.append(f"base {base}: unknown opcode mnemonic {mnemonic}")
            continue
        tokens, match, _ = opcodes[mnemonic]
        if (match >> 25) != funct7:
            errors.append(f"base {base}: {mnemonic} MATCH funct7 differs from 0x{funct7:02x}")
            continue
        for repeat in range(10):
            if kind == "kMatrixAccumOuter":
                zn = (2 * base + 3 * repeat) & 31
                zm = (zn + 17) & 31
                pn = (base + repeat) & 7
                pm = (pn + 3 + (repeat >> 3)) & 7
                word = ((funct7 & 0x7F) << 25) | (zn << 20) | (pm << 17) | (pn << 14) | (zm << 9) | (zada << 7) | 0x2B
            else:
                if kind in two_vector:
                    zn = (2 * base + 2 * repeat) & 30
                    zm = (zn + 16) & 30
                    zn_field, zm_field = (zn >> 1) & 0xF, (zm >> 1) & 0xF
                else:
                    zn = (4 * base + 4 * repeat) & 28
                    zm = (zn + 16) & 28
                    zn_field, zm_field = (zn >> 2) & 0x7, (zm >> 2) & 0x7
                word = ((funct7 & 0x7F) << 25) | (zm_field << 21) | (zn_field << 15) | ((rv & 3) << 13) | 0x2B
                if kind.endswith("Off3"):
                    word |= (offset & 7) << 9
                elif kind.endswith("Off2"):
                    word |= (offset & 3) << 9
                else:
                    word |= (offset & 1) << 12
            try:
                emitter_fields = {
                    "MATRIX_ACCUM_EMIT_OUTER": ((7, 0x3), (14, 0x7), (17, 0x7), (20, 0x1F), (9, 0x1F)),
                    "MATRIX_ACCUM_EMIT_INNER_2V_OFF3": ((13, 0x3), (9, 0x7), (15, 0xF), (21, 0xF)),
                    "MATRIX_ACCUM_EMIT_INNER_4V_OFF3": ((13, 0x3), (9, 0x7), (15, 0x7), (21, 0x7)),
                    "MATRIX_ACCUM_EMIT_INNER_2V_OFF3_SZ": ((13, 0x3), (9, 0x7), (19, 0x1), (15, 0xF), (21, 0xF)),
                    "MATRIX_ACCUM_EMIT_INNER_4V_OFF3_SZ": ((13, 0x3), (9, 0x7), (19, 0x1), (15, 0x7), (21, 0x7)),
                    "MATRIX_ACCUM_EMIT_INNER_2V_OFF2": ((13, 0x3), (9, 0x3), (15, 0xF), (21, 0xF)),
                    "MATRIX_ACCUM_EMIT_INNER_4V_OFF2": ((13, 0x3), (9, 0x3), (15, 0x7), (21, 0x7)),
                    "MATRIX_ACCUM_EMIT_INNER_2V_OFF2_SZ": ((13, 0x3), (9, 0x3), (19, 0x1), (15, 0xF), (21, 0xF)),
                    "MATRIX_ACCUM_EMIT_INNER_4V_OFF2_SZ": ((13, 0x3), (9, 0x3), (19, 0x1), (15, 0x7), (21, 0x7)),
                    "MATRIX_ACCUM_EMIT_INNER_2V_O1_SZ": ((13, 0x3), (19, 0x1), (12, 0x1), (15, 0xF), (21, 0xF)),
                    "MATRIX_ACCUM_EMIT_INNER_4V_O1_SZ": ((13, 0x3), (19, 0x1), (12, 0x1), (15, 0x7), (21, 0x7)),
                }
                values = [
                    (word >> shift) & mask
                    for shift, mask in emitter_fields[emitter_macro]
                ]
                rebuilt = encode_operands(match, tokens, values, masks, shifts)
            except (KeyError, ValueError) as error:
                errors.append(f"base {base} repeat {repeat}: {error}")
                continue
            if rebuilt != word:
                errors.append(
                    f"base {base} repeat {repeat}: {mnemonic} rebuilt 0x{rebuilt:08x}, oracle 0x{word:08x}"
                )
            checked += 1
    audit.check(not errors and checked == 360,
                "accumulate mnemonic/oracle re-encoding: 360/360",
                "accumulate re-encoding errors: " + "; ".join(errors[:8]))


def audit_frontdoor_oracles(root: Path, opcodes: dict[str, tuple[list[str], int, int]], audit: Audit) -> None:
    expected = (
        ("lim 1, 21, 1", 0x7802B0AB),
        ("lim 2, 0, 0", 0x7800012B),
        ("lim 3, 21, 1", 0x7802B1AB),
        ("lim 4, 256, 0", 0x7820022B),
        ("lim 5, 21, 1", 0x7802B2AB),
        ("lim 6, 512, 0", 0x7840032B),
        ("lim 7, 21, 1", 0x7802B3AB),
        ("lim 8, 1024, 0", 0x7880042B),
        ("lim 9, 21, 1", 0x7802B4AB),
        ("lim 10, 1536, 0", 0x78C0052B),
        ("lim 12, 0, 0", 0x7800062B),
        ("zero", 0x7600002B),
        ("ldr 1, 2, 0, 0", 0x308000DB),
        ("str 3, 4, 0, 0", 0x610001DB),
        ("zero", 0x7600002B),
        ("ld1b 5, 6, 0, 0, 0, 0", 0x098002DB),
        ("mova.tvs8 0, 0, 0, 0, 0", 0x2600002B),
        ("ld1b 7, 8, 0, 0, 0, 0", 0x0A0003DB),
        ("mova.tvs8 1, 0, 0, 0, 0", 0x2610002B),
        ("zero", 0x7600002B),
        ("smopa 0, 1, 2, 0, 1", 0x1604422B),
        ("st1w 0, 9, 10, 0, 3, 0, 0", 0x5A8184DB),
    )
    source = read(root / "tests/cocotb/matrix/ml_ops/matrix_frontdoor_data_path.cc")
    actual_asm = [item for item in re.findall(r'asm volatile\("([^"\\]+)\\n"', source) if item != "ebreak"]
    errors = []
    for assembly, expected_word in expected:
        parts = assembly.replace(",", " ").split()
        mnemonic = parts[0]
        try:
            values = [int(value, 0) for value in parts[1:]]
            tokens, match, _ = opcodes[mnemonic]
            actual_word = encode_operands(match, tokens, values, _field_masks(root), _field_shifts(root))
            if actual_word != expected_word:
                errors.append(f"{assembly}: 0x{actual_word:08x} != 0x{expected_word:08x}")
        except (KeyError, ValueError) as error:
            errors.append(f"{assembly}: {error}")
    audit.check(actual_asm == [assembly for assembly, _ in expected] and not errors,
                "frontdoor baseline words via mnemonics: 22/22",
                "frontdoor mnemonic/oracle mismatch: " + "; ".join(errors[:8]))


def _field_masks(root: Path) -> dict[str, int]:
    path = root / GNU_TOOLCHAIN_REL / "binutils/include/opcode/riscv.h"
    return parse_number_macros(read(path), "OP_MASK_")


def _field_shifts(root: Path) -> dict[str, int]:
    path = root / GNU_TOOLCHAIN_REL / "binutils/include/opcode/riscv.h"
    return parse_number_macros(read(path), "OP_SH_")


def audit_gcc(root: Path, audit: Audit) -> None:
    g = root / GNU_TOOLCHAIN_REL / "gcc/gcc/config/riscv"
    builtin_text = read(g / "riscv-xim.def")
    md_text = read(g / "riscv-xim.md")
    header_text = read(g / "riscv_xim.h")
    builtin_names = re.findall(r"RISCV_BUILTIN_NO_PREFIX\s*\(\s*([a-zA-Z0-9_]+)\s*,", builtin_text)
    md_names = re.findall(r'^\(define_insn\s+"([^"]+)"', md_text, re.M)
    header_names = re.findall(r'^#define\s+__riscv_xim_([a-zA-Z0-9_]+)\(', header_text, re.M)
    expected = [name.replace(".", "_") for name in EXPECTED_MNEMONICS]
    expected_set = set(expected)
    audit.check(len(builtin_names) == EXPECTED_OPCODE_COUNT and set(builtin_names) == expected_set,
                f"GCC builtin definitions: exact {EXPECTED_OPCODE_COUNT}",
                f"GCC builtin set/count differs: {len(builtin_names)} entries")
    audit.check(len(md_names) == EXPECTED_OPCODE_COUNT and set(md_names) == expected_set,
                f"GCC machine patterns: exact {EXPECTED_OPCODE_COUNT}",
                f"GCC MD pattern set/count differs: {len(md_names)} entries")
    audit.check(len(header_names) == EXPECTED_OPCODE_COUNT and set(header_names) == expected_set,
                f"public riscv_xim.h aliases: exact {EXPECTED_OPCODE_COUNT}",
                f"riscv_xim.h alias set/count differs: {len(header_names)} entries")
    audit.check("const_int_operand" in md_text and '"=r"' not in md_text and '"=f"' not in md_text,
                "GCC XIM operands use explicit constants, not GPR/FPR outputs",
                "GCC XIM patterns are not consistently explicit-constant/void patterns")


def audit_word_use(root: Path, audit: Audit) -> None:
    normal_files = (
        "tests/cocotb/matrix/ml_ops/matrix_instr_steps.cc",
        "tests/cocotb/matrix/ml_ops/matrix_instr_accum_steps.cc",
        "tests/cocotb/matrix/ml_ops/matrix_frontdoor_data_path.cc",
        "tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.cc",
    )
    for relative in normal_files:
        text = read(root / relative)
        audit.check(".word" not in text and "MATRIX_EMIT_WORD" not in text,
                    f"normal program has no hardcoded word emitter: {relative}",
                    f"normal program still hardcodes matrix words: {relative}")

    sequence = read(root / "tests/cocotb/matrix/ml_ops/matrix_instr_sequence_steps.cc")
    normal_uses = [
        use.strip()
        for use in re.findall(r"MATRIX_EMIT_XIM_ONLY\s*\(([^)]+)\)", sequence)
        if use.strip() != "word"
    ]
    illegal_uses = [
        use.strip()
        for use in re.findall(r"MATRIX_EMIT_ILLEGAL_WORD_ONLY\s*\(([^)]+)\)", sequence)
        if use.strip() != "word"
    ]
    legacy_uses = re.findall(r"MATRIX_EMIT_WORD_ONLY\s*\(([^)]+)\)", sequence)
    audit.check(
        len(normal_uses) == 44 and not legacy_uses,
        "sequence normal XIM emission uses mnemonics: 44/44",
        f"sequence normal/legacy emitter counts are {len(normal_uses)}/{len(legacy_uses)}, expected 44/0",
    )
    audit.check(
        len(illegal_uses) == 5
        and all("ILLEGAL" in use for use in illegal_uses)
        and sequence.count('asm volatile(".word ') == 1,
        "sequence raw XIM words are exactly the 5 intentional illegal injections",
        "sequence raw-word contract differs from 5 intentional illegal injections",
    )


def audit_server_regression(root: Path, audit: Audit) -> None:
    script = read(root / "toolchain/build_scripts/xim_server_regression.sh")
    required = (
        'RUN_COCOTB_REGRESSION=${RUN_COCOTB_REGRESSION:-1}',
        'BAZEL_TOOLCHAIN_OVERRIDE="--override_repository=toolchain_coralnpu_v2=${TOOLCHAIN_OUT_DIR}"',
        "bazel_with_xim()",
        "bazel_with_xim build ${BAZEL_TARGETS}",
        'bazel_with_xim cquery --output=files "${bazel_target}"',
        "bazel_with_xim test --test_env=MATRIX_STEP_GROUP=all_matrix",
        "matrix_ml_ops_accumulate_cocotb_test_core_mini_matrix_instr_accumulate_sequence_smoke",
        "bazel_with_xim test --test_env=MATRIX_SEQUENCE_GROUP=all",
        "matrix_frontdoor_data_path_cocotb_test_core_mini_matrix_frontdoor_data_path_smoke",
        "MATRIX_SEQUENCE_ENABLE_FAULT_CASES=1",
        'sh "${SCRIPT_DIR}/prepare_linux_after_zip.sh" --quiet',
    )
    builder = read(root / "toolchain/build_scripts/coralnpu_v2_toolchain_build.sh")
    builder_required = (
        'GNU_TOOLCHAIN_SRC=${GNU_TOOLCHAIN_SRC:-"${SCRIPT_DIR}/riscv-gnu-toolchain"}',
        "write_bazel_repository_files()",
        '"${TOOLCHAIN_OUT_DIR}/WORKSPACE"',
        '"${TOOLCHAIN_OUT_DIR}/BUILD.bazel"',
        'name = "all_files"',
        "write_bazel_repository_files\n\n# Front-door smoke",
        'sh "${SCRIPT_DIR}/prepare_linux_after_zip.sh" --quiet',
    )
    prepare = read(root / "toolchain/build_scripts/prepare_linux_after_zip.sh")
    prepare_required = (
        'GNU_TOOLCHAIN_SRC=${GNU_TOOLCHAIN_SRC:-"${SCRIPT_DIR}/riscv-gnu-toolchain"}',
        "restore_git_executables()",
        'ls-files --stage',
        'gawk \'$1 == "100755"',
        '"${GNU_TOOLCHAIN_SRC}/gdb"',
        "for spec in gmp:23 mpfr:17 mpc:12 isl:24; do",
        'LC_ALL=C find "${tree}" -type f -exec gawk',
        '"${GNU_TOOLCHAIN_SRC}/gcc/mpfr/tools/get_patches.sh"',
        '"${GNU_TOOLCHAIN_SRC}/gdb/configure"',
        'toolchain/wrappers',
        'utils/get_workspace_status.sh',
    )
    audit.check(
        all(fragment in script for fragment in required)
        and all(fragment in builder for fragment in builder_required)
        and all(fragment in prepare for fragment in prepare_required)
        and "riscv-gnu-toolchain.zip/riscv-gnu-toolchain" not in builder
        and "riscv-gnu-toolchain.zip/riscv-gnu-toolchain" not in prepare,
        "server regression pins Bazel to XIM, repairs ZIP modes, and runs cocotb acceptance",
        "server regression is missing the XIM override, ZIP mode repair, repository metadata, or cocotb coverage",
    )


def candidate_baseline_files(root: Path) -> set[str]:
    files = {
        relative
        for relative in BASELINE_EXPLICIT_FILES
        if relative not in ALLOWED_MATRIX_DIFFS
    }
    for subdir in ("hdl/verilog/matrix", "tests/cocotb/matrix"):
        base = root / subdir
        if not base.exists():
            continue
        for path in base.rglob("*"):
            if not path.is_file():
                continue
            relative = path.relative_to(root).as_posix()
            if relative in ALLOWED_MATRIX_DIFFS:
                continue
            if "__pycache__" in path.parts or ".bak" in path.name:
                continue
            files.add(relative)
    return files


def audit_baseline(root: Path, reference: Path, audit: Audit) -> None:
    if not reference.exists():
        audit.passes.append(f"read-only baseline skipped because it is absent: {reference}")
        return
    mismatches = []
    missing = []
    checked = 0
    for relative in sorted(candidate_baseline_files(root)):
        current = root / relative
        original = reference / relative
        if not current.exists() or not original.exists():
            missing.append(relative)
            continue
        checked += 1
        if sha256(current) != sha256(original):
            mismatches.append(relative)
    audit.check(not missing, f"baseline counterpart existence: {checked} files", f"baseline counterpart missing: {', '.join(missing)}")
    audit.check(not mismatches, f"non-emission RTL/cocotb baseline SHA256: {checked}/{checked} identical", "non-emission baseline differs: " + ", ".join(mismatches))


def code_shape(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r"//.*", "", text)
    return re.sub(r"\s+", "", text)


def audit_emission_only_changes(root: Path, reference: Path, audit: Audit) -> None:
    """Prove control flow below each replaced emitter is unchanged."""
    if not reference.exists():
        audit.passes.append("emission-only control-flow comparison skipped because baseline is absent")
        return

    checks: list[tuple[str, bool]] = []
    step_rel = "tests/cocotb/matrix/ml_ops/matrix_instr_steps.cc"
    old = read(reference / step_rel)
    new = read(root / step_rel)
    old_tail = old[old.index("__attribute__((noinline))") :]
    new_tail = new[new.index("__attribute__((noinline))") :]
    new_tail = new_tail.replace("MATRIX_EMIT_XIM_STATUS_AND_EBREAK", "MATRIX_EMIT_WORD_STATUS_AND_EBREAK")
    new_tail = new_tail.replace("MATRIX_EMIT_XIM_ONLY", "MATRIX_EMIT_WORD_ONLY")
    checks.append(("single-instruction functions/switch/status/ebreak", code_shape(old_tail) == code_shape(new_tail)))

    sequence_rel = "tests/cocotb/matrix/ml_ops/matrix_instr_sequence_steps.cc"
    old = read(reference / sequence_rel)
    new = read(root / sequence_rel)
    old_tail = old[old.index('extern "C" void MatrixRunSequenceOpNoEbreak') :]
    new_tail = new[new.index('extern "C" void MatrixRunSequenceOpNoEbreak') :]
    new_tail = new_tail.replace("MATRIX_EMIT_XIM_ONLY", "MATRIX_EMIT_WORD_ONLY")
    new_tail = new_tail.replace("MATRIX_EMIT_ILLEGAL_WORD_ONLY", "MATRIX_EMIT_WORD_ONLY")
    deprecated_pset_case = re.compile(
        r"case 50:\s*"
        r"MATRIX_EMIT_WORD_ONLY\(MATRIX_WORD_ILLEGAL_CUSTOM2_PSET_BAD\);\s*"
        r"break;"
    )
    old_tail = deprecated_pset_case.sub("", old_tail)
    new_tail = deprecated_pset_case.sub("", new_tail)
    checks.append(("mixed-sequence case ids/order/control flow", code_shape(old_tail) == code_shape(new_tail)))

    accum_rel = "tests/cocotb/matrix/ml_ops/matrix_instr_accum_steps.cc"
    old = read(reference / accum_rel)
    new = read(root / accum_rel)
    old_tail = old[old.index('extern "C" void MatrixRunSelectedAccumStepNoEbreak') :]
    new_tail = new[new.index('extern "C" void MatrixRunSelectedAccumStepNoEbreak') :]
    new_tail = new_tail.replace("MatrixEmitAccumMnemonicOnly", "MatrixEmitAccumWordOnly")
    checks.append(("accumulate 36x10 cases/order/control flow", code_shape(old_tail) == code_shape(new_tail)))

    front_rel = "tests/cocotb/matrix/ml_ops/matrix_frontdoor_data_path.cc"
    old = read(reference / front_rel)
    new = read(root / front_rel)
    old_prefix = old[: old.index("static void ProgramMsrfAndPrf")]
    new_prefix = new[: new.index("static void ProgramMsrfAndPrf")]
    old_main = old[old.index('extern "C" int main') :]
    new_main = new[new.index('extern "C" int main') :]
    checks.append(("frontdoor buffers/checksum/main/status/ebreak", code_shape(old_prefix + old_main) == code_shape(new_prefix + new_main)))

    mobile_rel = "tests/cocotb/matrix/matrix_nn/mobilenet/matrix_nn_tflm_kernels.cc"
    old = read(reference / mobile_rel)
    new = read(root / mobile_rel)
    emitter_block = re.compile(
        r"static inline void EmitSmopa\(\)\s*\{.*?\}\s*"
        r"static inline void EmitZeroTiles\(\)\s*\{.*?\}", re.S
    )
    checks.append(("MobileNet non-emission source", code_shape(emitter_block.sub("<XIM_EMITTERS>", old)) == code_shape(emitter_block.sub("<XIM_EMITTERS>", new))))

    for label, same in checks:
        audit.check(same, f"baseline control flow unchanged: {label}", f"baseline control flow differs: {label}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument(
        "--reference",
        type=Path,
        default=Path(r"C:\Users\ghw\Desktop\SME\coral npu集成1.0\coralnpu-main-forfpga"),
    )
    args = parser.parse_args()
    root = args.root.resolve()
    audit = Audit()
    opcodes = audit_binutils(root, audit)
    audit_mnemonic_oracles(root, opcodes, audit)
    audit_accum_oracles(root, opcodes, audit)
    audit_frontdoor_oracles(root, opcodes, audit)
    audit_gcc(root, audit)
    audit_word_use(root, audit)
    audit_server_regression(root, audit)
    audit_baseline(root, args.reference, audit)
    audit_emission_only_changes(root, args.reference, audit)

    print("XIM source contract audit")
    for message in audit.passes:
        print(f"PASS: {message}")
    for message in audit.failures:
        print(f"FAIL: {message}")
    print(f"SUMMARY: pass={len(audit.passes)} fail={len(audit.failures)}")
    return 1 if audit.failures else 0


if __name__ == "__main__":
    sys.exit(main())
