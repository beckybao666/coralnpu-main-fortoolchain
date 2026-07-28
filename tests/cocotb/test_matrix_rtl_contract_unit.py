import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parent
DISPATCH = ROOT / "硬件" / "matrix_backend_dispatch.sv"
LSU = ROOT / "硬件" / "matrix_lsu.sv"


def compact(path: Path) -> str:
    return re.sub(r"\s+", " ", path.read_text(encoding="utf-8"))


class MatrixRtlContractTest(unittest.TestCase):
    def test_mova_does_not_depend_on_unused_pn(self):
        rtl = compact(DISPATCH)

        self.assertIn("wire is_mova =", rtl)
        self.assertIn(
            "(is_valid_custom1 && !is_mova && prf_busy[uop_pn])",
            rtl,
        )
        self.assertIn(
            "(is_valid_custom1 && !is_mova_4v && prf_busy[uop_pm])",
            rtl,
        )
        self.assertNotIn(
            "(is_valid_custom1 && (prf_busy[uop_pm] || prf_busy[uop_pn]))",
            rtl,
        )

    def test_unaligned_zldr_uses_aligned_extra_beat_window(self):
        rtl = compact(LSU)

        self.assertIn("wire incoming_is_unpredicated_zrf_load =", rtl)
        self.assertIn("(incoming_funct == FUNCT_ZLDR)", rtl)
        self.assertIn(
            "wire incoming_is_full_vector_load = "
            "incoming_is_predicated_vector_load || "
            "incoming_is_unpredicated_zrf_load;",
            rtl,
        )
        self.assertIn(
            "incoming_is_full_vector_load || incoming_is_prf_load ||",
            rtl,
        )
        self.assertIn(
            "((incoming_is_full_vector_load && "
            "(incoming_eff_addr[4:0] != 5'd0)) ? 4'd1 : 4'd0)",
            rtl,
        )


if __name__ == "__main__":
    unittest.main()
