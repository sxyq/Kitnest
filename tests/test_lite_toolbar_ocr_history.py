"""Lite toolbar source contracts and a synthetic staged-path transition model."""

import os
from pathlib import Path
import re
import unittest


ROOT = Path(os.environ.get("KITNEST_SOURCE_ROOT", Path(__file__).resolve().parents[1]))
SOURCES = ROOT / "apps/FrsetNext/Sources"
SCREENSHOT = SOURCES / "Features/Capture/Screenshot"
CHAIN = (SCREENSHOT / "CaptureActionChain.swift").read_text(encoding="utf-8")
MANAGER = (SCREENSHOT / "ScreenshotManager.swift").read_text(encoding="utf-8")
APP = (SOURCES / "App/FrsetNextApp.swift").read_text(encoding="utf-8")


def route_ocr(image, original_url, history_enqueued, action, latest_path_after_dismiss):
    if history_enqueued and action == "ocr":
        return ("explicit", image, original_url)
    return ("legacy", image, latest_path_after_dismiss)


class ToolbarOCRHistoryTests(unittest.TestCase):
    def test_all_three_ordinary_presenters_stage_and_enqueue_same_image_and_url(self):
        for image, rect, is_region in (
            ("cropped", "global", True),
            ("image", "global", False),
            ("composed", ".zero", False),
        ):
            with self.subTest(image=image):
                register = "registerCaptured(url: url, data: data, playSound: true"
                present = f"CaptureActionChain.present(image: {image}, url: url, selectionAppKit: {rect},"
                start = MANAGER.index(f"ImageProcessor.pngData({image})", MANAGER.index("func finishRegion"))
                end = MANAGER.index(present, start)
                flow = MANAGER[start : end + len(present) + 95]
                self.assertIn("stagePNG(data,", flow)
                self.assertLess(flow.index("stagePNG(data,"), flow.index(register))
                self.assertRegex(flow, re.escape(present) + r"\s+historyRecordEnqueued: true,")
                self.assertEqual("mode: modeTag" in flow, not is_region)

    def test_provenance_defaults_off_and_is_cleared_on_reuse(self):
        self.assertRegex(CHAIN, r"historyRecordEnqueued: Bool = false")
        self.assertEqual(2, CHAIN.count("historyRecordEnqueued: historyRecordEnqueued"))
        self.assertIn("currentHistoryPath = historyRecordEnqueued ? url.path : nil", CHAIN)
        self.assertIn("self.currentHistoryPath = nil", CHAIN)
        debug = re.search(r"CaptureActionChain\.present\([^\n]*\n[^\n]*", APP)
        self.assertIsNotNone(debug)
        self.assertNotIn("historyRecordEnqueued", debug.group(0))

    def test_execute_freezes_path_before_dismiss_and_only_overrides_ocr(self):
        execute = CHAIN.split("private func execute(toolID: String)", 1)[1]
        self.assertRegex(execute, r"let historyPath = currentHistoryPath\s+dismiss \{")
        self.assertRegex(execute, r'if toolID == "ocr", let historyPath \{\s+'
                                  r"ScreenshotManager\.shared\.recognize\(image, historyPath: historyPath\)"
                                  r"\s+\} else \{\s+CaptureActionChain\.perform\(id: toolID, image: image, url: url\)")

    def test_saved_copy_not_a_history_registration(self):
        saved = MANAGER.split("public func commitToSaveDirectory(staged url: URL)", 1)[1]
        saved = saved.split("private static func newFileName", 1)[0]
        self.assertIn("copyItem(at: url, to: dest)", saved)
        self.assertIn("lastHistoryPath = dest.path", saved)
        self.assertNotIn("registerCaptured", saved)
        self.assertNotIn("CaptureHistoryStore", saved)
        self.assertEqual(
            route_ocr("bitmap A", "/staging/A.png", True, "ocr", "/downloads/A.png"),
            ("explicit", "bitmap A", "/staging/A.png"),
        )

    def test_different_later_capture_cannot_replace_staged_target(self):
        self.assertEqual(
            route_ocr("bitmap A", "/staging/A.png", True, "ocr", "/staging/B.png"),
            ("explicit", "bitmap A", "/staging/A.png"),
        )

    def test_debug_edited_url_and_other_actions_keep_legacy_behavior(self):
        for path, known, action in (
            ("/staging/debug.png", False, "ocr"),
            ("/downloads/edited.png", False, "ocr"),
            ("/staging/A.png", True, "copyOCR"),
            ("/staging/A.png", True, "ocrTranslate"),
            ("/staging/A.png", True, "save"),
        ):
            with self.subTest(path=path, action=action):
                self.assertEqual(
                    route_ocr("bitmap", path, known, action, "/legacy/latest.png"),
                    ("legacy", "bitmap", "/legacy/latest.png"),
                )


if __name__ == "__main__":
    unittest.main()
