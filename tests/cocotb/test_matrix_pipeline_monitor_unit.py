"""Static contract tests for the reusable Matrix monitor helpers."""

import ast
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path
import unittest


SOURCE = Path(__file__).with_name("matrix_pipeline_monitor.py")
RAW_TEST_SOURCE = Path(__file__).with_name(
    "matrix_compute_lsu_stage2_raw_dtc_cocotb_test.py"
)
STAGE3_TEST_SOURCE = Path(__file__).with_name(
    "matrix_compute_lsu_stage3_waw_war_dtc_cocotb_test.py"
)
STAGE3_CPP_SOURCE = Path(__file__).with_name(
    "matrix_compute_lsu_stage3_waw_war_dtc.cc"
)
BUILD_TOP = Path(__file__).with_name("BUILD_TOP") / "BUILD"
BUILD_MLOPS = Path(__file__).with_name("BUILD_mlops") / "BUILD"


class MatrixPipelineMonitorContractTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tree = ast.parse(SOURCE.read_text(encoding="utf-8"))

    def test_frontdoor_stall_event_is_declared(self):
        event_kind = next(
            node
            for node in self.tree.body
            if isinstance(node, ast.ClassDef) and node.name == "EventKind"
        )
        members = {
            target.id
            for statement in event_kind.body
            if isinstance(statement, ast.Assign)
            for target in statement.targets
            if isinstance(target, ast.Name)
        }
        self.assertIn("FRONTDOOR_STALL", members)

    def test_functional_coverage_model_is_declared(self):
        classes = {
            node.name
            for node in self.tree.body
            if isinstance(node, ast.ClassDef)
        }
        self.assertIn("FunctionalCoverageBin", classes)
        self.assertIn("FunctionalCoverageModel", classes)

    def test_mandatory_coverage_requires_evidence(self):
        selected = [
            node
            for node in self.tree.body
            if isinstance(node, ast.ClassDef)
            and node.name in ("FunctionalCoverageBin", "FunctionalCoverageModel")
        ]
        namespace = {
            "dataclass": dataclass,
            "field": field,
            "Path": Path,
        }
        exec(
            compile(
                ast.Module(body=selected, type_ignores=[]),
                str(SOURCE),
                "exec",
            ),
            namespace,
        )
        model = namespace["FunctionalCoverageModel"]("raw")
        model.define_bin("RAW-Z0-gap0", resource="zrf")
        with self.assertRaises(AssertionError):
            model.assert_complete()
        model.hit("RAW-Z0-gap0", producer_rob=3)
        model.assert_complete()
        self.assertEqual(model.summary()["mandatory_hit"], 1)

    def test_instruction_progress_logger_reports_stall_and_lifecycle(self):
        selected_names = {
            "EventKind",
            "MatrixEvent",
            "InstructionProgressLogger",
        }
        selected = [
            node
            for node in self.tree.body
            if isinstance(node, ast.ClassDef) and node.name in selected_names
        ]
        namespace = {
            "dataclass": dataclass,
            "field": field,
            "Enum": Enum,
        }
        exec(
            compile(
                ast.Module(body=selected, type_ignores=[]),
                str(SOURCE),
                "exec",
            ),
            namespace,
        )

        class FakeLog:
            def __init__(self):
                self.messages = []

            def info(self, message, *args):
                self.messages.append(message % args)

        event_kind = namespace["EventKind"]
        matrix_event = namespace["MatrixEvent"]
        log = FakeLog()
        progress = namespace["InstructionProgressLogger"](
            log,
            [
                {"name": "M1 blocker ZLDR", "word": 0x8801D05B},
                {"name": "M1 producer MLIM", "word": 0x7800062B},
            ],
        )

        stall = matrix_event(
            cycle=10,
            kind=event_kind.FRONTDOOR_STALL,
            source="frontdoor",
            pc=0x100,
            inst=0x8801D05B,
            payload={"lsu_ready": 1, "compute_ready": 1, "rob_ready": 1},
        )
        progress.on_event(stall)
        progress.on_event(stall)
        progress.on_event(
            matrix_event(
                cycle=11,
                kind=event_kind.FRONTDOOR,
                source="frontdoor",
                pc=0x100,
                inst=0x8801D05B,
            )
        )
        progress.on_event(
            matrix_event(
                cycle=11,
                kind=event_kind.DISPATCH,
                source="dispatch",
                pc=0x100,
                inst=0x8801D05B,
                rob_idx=3,
                pipe="lsu",
            )
        )
        progress.on_event(
            matrix_event(
                cycle=20,
                kind=event_kind.RETIRE,
                source="retire",
                pc=0x100,
                inst=0x8801D05B,
                rob_idx=3,
                payload={"commit_kinds": ["zrf"]},
            )
        )

        self.assertEqual(
            sum("RAW PROGRESS STALL" in message for message in log.messages),
            1,
        )
        self.assertTrue(
            any(
                "FRONTDOOR 1/2" in message
                and "M1 blocker ZLDR" in message
                and "next=M1 producer MLIM" in message
                for message in log.messages
            )
        )
        self.assertTrue(
            any(
                "DISPATCH 1/2" in message and "rob=3" in message
                for message in log.messages
            )
        )
        self.assertTrue(
            any(
                "RETIRE 1/2" in message and "commit=zrf" in message
                for message in log.messages
            )
        )

    def test_stage2_zldr_blocker_addresses_are_dbus_aligned(self):
        tree = ast.parse(RAW_TEST_SOURCE.read_text(encoding="utf-8"))
        rn_addr_assign = next(
            node
            for node in tree.body
            if isinstance(node, ast.Assign)
            and any(
                isinstance(target, ast.Name) and target.id == "RN_ADDR"
                for target in node.targets
            )
        )
        rn_addr = {
            ast.literal_eval(key): ast.literal_eval(value)
            for key, value in zip(
                rn_addr_assign.value.keys,
                rn_addr_assign.value.values,
            )
            if isinstance(key, ast.Constant)
            and isinstance(value, ast.Constant)
        }
        for register in (29, 30, 31):
            self.assertEqual(
                rn_addr[register] & 0x1F,
                0,
                f"R{register} ZLDR blocker address must be 32-byte aligned",
            )

    def test_stage3_declares_all_mandatory_dependency_bins(self):
        self.assertTrue(STAGE3_TEST_SOURCE.exists(), "stage3 cocotb test missing")
        source = STAGE3_TEST_SOURCE.read_text(encoding="utf-8")
        required_bins = {
            "WAW-P0",
            "WAW-P1",
            "WAW-Z0",
            "WAW-Z1",
            "WAW-Z2",
            "WAW-A0",
            "WAW-A1",
            "WAW-A2",
            "WAR-Z0",
            "WAR-Z1",
            "WAR-P0",
            "WAR-A0",
            "OVL-0",
            "OVL-1",
            "OVL-2",
            "IND-P",
            "IND-Z",
            "IND-M",
            "ZA-GLOBAL",
        }
        for bin_name in required_bins:
            self.assertIn(f'"{bin_name}"', source)
        self.assertIn("coverage.assert_complete()", source)

    def test_stage3_sources_are_registered_in_bazel(self):
        self.assertTrue(STAGE3_CPP_SOURCE.exists(), "stage3 C++ source missing")
        top = BUILD_TOP.read_text(encoding="utf-8")
        mlops = BUILD_MLOPS.read_text(encoding="utf-8")
        self.assertIn(
            "matrix_compute_lsu_stage3_waw_war_dtc_cocotb_test",
            top,
        )
        self.assertIn("matrix_compute_lsu_stage3_waw_war_dtc", mlops)

    def test_stage3_commit_snapshots_are_delayed_until_after_write_edge(self):
        source = STAGE3_TEST_SOURCE.read_text(encoding="utf-8")
        self.assertIn("cycle > retire_cycle", source)
        self.assertIn("self.pending.append", source)

    def test_stage3_memory_mismatch_reports_payload_and_indices(self):
        source = STAGE3_TEST_SOURCE.read_text(encoding="utf-8")
        self.assertIn("mismatch_indices", source)
        self.assertIn("actual_payload=", source)
        self.assertIn("expected_payload=", source)

    def test_stage3_observes_xzerot_decode_and_physical_clear(self):
        source = STAGE3_TEST_SOURCE.read_text(encoding="utf-8")
        self.assertIn("observe_xzerot_execution", source)
        self.assertIn("comp_ex_uop", source)
        self.assertIn("XZEROT physical clear failed", source)

    def test_stage2_checks_all_five_raw_consumer_result_classes(self):
        source = RAW_TEST_SOURCE.read_text(encoding="utf-8")
        self.assertIn("RAW_RESULT_SNAPSHOT_SPECS", source)
        for case_name in ("M1", "A0", "P2", "Z1", "Z3"):
            self.assertIn(f'"{case_name}-', source)
        self.assertIn("validate_raw_consumer_results", source)
        self.assertIn("expected_fdot_rows", source)

    def test_stage3_checks_za_waw_intermediate_values(self):
        source = STAGE3_TEST_SOURCE.read_text(encoding="utf-8")
        self.assertIn("ZA_INTERMEDIATE_SNAPSHOT_SPECS", source)
        self.assertIn('"WAW-A0 producer LD1B A"', source)
        self.assertIn('"WAW-A1 producer FMOPAS"', source)
        self.assertIn('"WAW-A2 producer FMOPAS"', source)
        self.assertIn("validate_za_waw_intermediate_values", source)

    def test_stage3_waw_stalls_require_scoreboard_only_cycles(self):
        source = STAGE3_TEST_SOURCE.read_text(encoding="utf-8")
        self.assertIn("scoreboard_only_stalls", source)
        self.assertIn('event.payload["rob_ready"]', source)
        self.assertIn("event.payload[ready_key]", source)

    def test_stage3_collects_compute_lsu_execution_overlap(self):
        source = STAGE3_TEST_SOURCE.read_text(encoding="utf-8")
        self.assertIn("observe_compute_lsu_execution_overlap", source)
        self.assertIn("lsu_exec_valid", source)
        self.assertIn("comp_ex_valid", source)
        self.assertIn('("OVL-0 LSU ZLD1B", "OVL-0 Compute FMOPAS")', source)
        self.assertIn(
            '("OVL-2 independent ZLDR Z26", "OVL-2 first Compute")',
            source,
        )


if __name__ == "__main__":
    unittest.main()
