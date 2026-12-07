"""Lite OCR history-path contract checks and an isolated completion-order model.

These tests inspect the Swift source and model just request path selection using
synthetic screenshots. They do not compile or execute the macOS application.
"""

import asyncio
from pathlib import Path
import unittest


SOURCE = (Path(__file__).resolve().parents[1] /
          "apps/FrsetNext/Sources/Features/Capture/Screenshot/ScreenshotManager.swift")


class RequestModel:
    def __init__(self, mode="request"):
        self.mode = mode
        self.latest = None
        self.history = {}
        self.notifications = []

    def start(self, path, result, finish):
        resolved = path if path is not None else self.latest

        async def complete():
            await finish.wait()
            selected = resolved if self.mode == "request" else self.latest
            if result:
                self.notifications.append((selected or "", result))
                if selected is not None:
                    self.history[selected] = result

        return asyncio.create_task(complete())


class LiteOCRHistoryContractTests(unittest.TestCase):
    def setUp(self):
        source = SOURCE.read_text()
        self.apply_image = source.split(
            "    public func apply(_ action: CaptureDefaultAction, to image: CGImage, url: URL) {"
        )[1].split("    public func apply(_ action:", 1)[0]
        self.cg = source.split("    public func recognize(_ image: CGImage", 1)[1].split(
            "    public func recognizeAndTranslate", 1)[0]
        self.data = source.split("    public func recognize(imageData: Data,", 1)[1].split(
            "    public func copyOCRText", 1)[0]

    def test_apply_uses_the_url_of_the_image_not_shared_state(self):
        ocr = self.apply_image.split("case .ocr:", 1)[1].split("case .pin:", 1)[0]
        self.assertEqual(ocr.strip(), "recognize(image, historyPath: url.path)")
        self.assertIn("historyPath: String? = nil", self.cg)
        self.assertIn("recognize(imageData: data, historyPath: historyPath)", self.cg)

    def test_recent_url_overload_preserves_the_selected_url(self):
        url_apply = SOURCE.read_text().split(
            "    public func apply(_ action: CaptureDefaultAction, to url: URL) {", 1
        )[1].split("    // MARK:", 1)[0]
        self.assertIn("ImageProcessor.cgImage(from: url)", url_apply)
        self.assertIn("apply(action, to: image, url: url)", url_apply)

    def test_completion_sinks_use_the_pre_task_snapshot(self):
        self.assertIn("historyPath: String? = nil", self.data)
        snapshot = "let requestHistoryPath = historyPath ?? lastHistoryPath"
        self.assertEqual(self.data.count("lastHistoryPath"), 1)
        self.assertLess(self.data.index(snapshot), self.data.index("isRecognizing = true"))
        self.assertLess(self.data.index(snapshot), self.data.index("Task { @MainActor in"))
        self.assertLess(self.data.index("await OCRService"), self.data.index('["path": requestHistoryPath ?? ""]'))
        self.assertIn("if let p = requestHistoryPath {\n                        "
                      "CaptureHistoryStore.shared.updateOCR(path: p, text: text)", self.data)
        self.assertIn("if !text.isEmpty {", self.data)
        self.assertIn("guard !Task.isCancelled else { return }", self.data)


class LiteOCRHistoryOrderingTests(unittest.IsolatedAsyncioTestCase):
    async def check_reverse_completion(self, mode):
        scenario = RequestModel(mode=mode)
        a_finish, b_finish = asyncio.Event(), asyncio.Event()
        scenario.latest = "/synthetic/A.png"
        a = scenario.start("/synthetic/A.png", "A text", a_finish)
        scenario.latest = "/synthetic/B.png"
        b = scenario.start(None, "B text", b_finish)
        b_finish.set()
        await b
        a_finish.set()
        await a
        return scenario

    async def test_reversed_completion_preserves_each_history_and_notice(self):
        scenario = await self.check_reverse_completion("request")
        self.assertEqual(scenario.history, {"/synthetic/A.png": "A text", "/synthetic/B.png": "B text"})
        self.assertEqual(scenario.notifications, [("/synthetic/B.png", "B text"), ("/synthetic/A.png", "A text")])

    async def test_old_completion_lookup_would_overwrite_newer_history(self):
        scenario = await self.check_reverse_completion("completion")
        self.assertEqual(scenario.history, {"/synthetic/B.png": "A text"})
        self.assertEqual(scenario.notifications, [("/synthetic/B.png", "B text"), ("/synthetic/B.png", "A text")])

    async def test_explicit_older_image_path_beats_newer_latest_path(self):
        scenario = RequestModel()
        finish = asyncio.Event()
        scenario.latest = "/synthetic/B.png"
        task = scenario.start("/synthetic/A.png", "A text", finish)
        finish.set()
        await task
        self.assertEqual(scenario.history, {"/synthetic/A.png": "A text"})
        self.assertEqual(scenario.notifications, [("/synthetic/A.png", "A text")])

    async def test_no_path_at_request_does_not_claim_later_capture(self):
        scenario = RequestModel()
        finish = asyncio.Event()
        task = scenario.start(None, "detached", finish)
        scenario.latest = "/synthetic/B.png"
        finish.set()
        await task
        self.assertEqual(scenario.history, {})
        self.assertEqual(scenario.notifications, [("", "detached")])


if __name__ == "__main__":
    unittest.main()
