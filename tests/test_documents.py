"""Document import smoke tests; standard library only, no model downloads."""

from pathlib import Path
import sys
import tempfile
import unittest
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "daemon"))
import doc_import
import tts_server


class DocumentTests(unittest.TestCase):
    def test_utf8_text_import(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "Bäume.txt"
            path.write_text("Bäume wachsen hier. Grüße aus Köln!", encoding="utf-8")
            result = doc_import.import_file(str(path))
            self.assertTrue(result["ok"])
            self.assertEqual(result["chapters"][0]["text"], "Bäume wachsen hier. Grüße aus Köln!")

    def test_empty_text_is_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "empty.txt"
            path.write_text(" \n\t")
            with self.assertRaises(ValueError):
                doc_import.import_file(str(path))

    def test_markdown_chapters_and_links(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "book.md"
            path.write_text("# First\nThis is the [first chapter](https://example.com).\n\n# Second\nThis is the second chapter of this book.\n")
            chapters = doc_import.import_file(str(path))["chapters"]
            self.assertEqual([c["title"] for c in chapters], ["First", "Second"])
            self.assertNotIn("https://", chapters[0]["text"])

    def test_markdown_keeps_short_chapters_and_skips_empty_wrapper_heading(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "short.md"
            path.write_text("# Buchtitel\n\n## Kapitel 1\nHallo Welt.\n\n## Epilog\nEnde.\n", encoding="utf-8")
            chapters = doc_import.import_file(str(path))["chapters"]
            self.assertEqual([c["title"] for c in chapters], ["Kapitel 1", "Epilog"])
            self.assertIn("Ende.", chapters[1]["text"])

    def test_epub_nested_spine_order(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "book.epub"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>')
                archive.writestr("OPS/book.opf", '<package><metadata><title>Example</title></metadata><manifest><item id="a" href="a.xhtml" media-type="application/xhtml+xml"/><item id="b" href="b.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="b"/><itemref idref="a"/></spine></package>')
                for name in ("a", "b"):
                    archive.writestr(f"OPS/{name}.xhtml", f"<html><body><h1>Chapter {name}</h1><p>This chapter contains enough readable words to represent an ordinary book chapter with a complete sentence and some detail.</p></body></html>")
            chapters = doc_import.import_file(str(path))["chapters"]
            self.assertEqual(len(chapters), 2)
            self.assertIn("Chapter b", chapters[0]["text"])
            self.assertIn("Chapter a", chapters[1]["text"])

    def test_epub_filters_frontmatter_stubs_but_keeps_short_toc_chapters(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "toc_short.epub"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="OPS/book.opf"/></rootfiles></container>')
                archive.writestr(
                    "OPS/book.opf",
                    '<package><metadata><title>Gedichtband</title></metadata><manifest>'
                    '<item id="cov" href="cover.xhtml" media-type="application/xhtml+xml"/>'
                    '<item id="nav" href="nav.xhtml" properties="nav" media-type="application/xhtml+xml"/>'
                    '<item id="ded" href="dedication.xhtml" media-type="application/xhtml+xml"/>'
                    '<item id="div" href="part1.xhtml" media-type="application/xhtml+xml"/>'
                    '<item id="c1" href="ch1.xhtml" media-type="application/xhtml+xml"/>'
                    '</manifest><spine><itemref idref="cov"/><itemref idref="nav"/><itemref idref="ded"/><itemref idref="div"/><itemref idref="c1"/></spine></package>',
                )
                archive.writestr("OPS/cover.xhtml", "<html><body><p>Cover</p></body></html>")
                archive.writestr("OPS/nav.xhtml", '<html><body><nav><ol><li><a href="dedication.xhtml">Widmung</a></li><li><a href="ch1.xhtml">Kapitel 1</a></li></ol></nav></body></html>')
                archive.writestr("OPS/dedication.xhtml", "<html><body><p>Für meine Eltern.</p></body></html>")
                archive.writestr("OPS/part1.xhtml", "<html><body><h2>Teil I</h2></body></html>")
                archive.writestr("OPS/ch1.xhtml", "<html><body><h1>Kapitel 1</h1><p>Dies ist ein vollwertiges Kapitel mit ausreichend Wörtern für einen normalen Romanabschnitt im Test.</p></body></html>")
            chapters = doc_import.import_file(str(path))["chapters"]
            self.assertEqual([c["title"] for c in chapters], ["Widmung", "Kapitel 1"])
            self.assertIn("Für meine Eltern.", chapters[0]["text"])

    def test_epub_tiny_book_falls_back_instead_of_failing(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "tiny.epub"
            with zipfile.ZipFile(path, "w") as archive:
                archive.writestr("META-INF/container.xml", '<container><rootfiles><rootfile full-path="book.opf"/></rootfiles></container>')
                archive.writestr("book.opf", '<package><metadata><title>Mini</title></metadata><manifest><item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="p1"/></spine></package>')
                archive.writestr("p1.xhtml", "<html><body><p>Hallo Welt.</p></body></html>")
            chapters = doc_import.import_file(str(path))["chapters"]
            self.assertEqual(len(chapters), 1)
            self.assertEqual(chapters[0]["text"], "Hallo Welt.")

    def test_download_plan_covers_builtin_and_custom_model_families(self):
        mini_cfg = {
            "type": "KITTEN2_TINY",
            "vocab": "vocab.json",
            "languages": {
                "de": {"model_file": "kitten_tts_2_mini.onnx", "voices": "voices_de.npz"},
                "en": {"model_file": "kitten_tts_2_mini.onnx", "voices": "voices_en.npz"},
                "fr": {"model_file": "kitten_tts_2_mini.onnx", "voices": "voices_fr.npz"},
            },
        }
        pats, extra = tts_server._download_plan_from_config(mini_cfg, "de")
        self.assertEqual(pats, ["config.json", "vocab.json", "kitten_tts_2_mini.onnx", "voices_de.npz", "voices_en.npz"])
        self.assertEqual(extra, [])

        custom_tiny_fr = {
            "type": "KITTEN2_TINY",
            "vocab": "custom_vocab.json",
            "default_language": "fr",
            "languages": {"fr": {"model_file": "fr.onnx", "voices": "v_fr.npz"}},
        }
        pats_fr, _ = tts_server._download_plan_from_config(custom_tiny_fr, "de")
        self.assertEqual(pats_fr, ["config.json", "custom_vocab.json", "fr.onnx", "v_fr.npz"])

        custom_k2 = {
            "type": "KITTEN2",
            "lm_dir": "weights_lm",
            "speaker_embedding": "spk/embed.safetensors",
            "voices": "voice_bank/voices.json",
        }
        pats_k2, extra_k2 = tts_server._download_plan_from_config(custom_k2, "de")
        self.assertEqual(pats_k2, ["config.json", "weights_lm/*", "spk/*", "voice_bank/*"])
        self.assertEqual(len(extra_k2), 1)
        self.assertEqual(extra_k2[0][0], "ResembleAI/chatterbox-turbo")

        onnx2_cfg = {"type": "ONNX2", "model_file": "model.onnx", "voices": "voices.npz"}
        pats_o2, extra_o2 = tts_server._download_plan_from_config(onnx2_cfg, "de")
        self.assertEqual(pats_o2, ["config.json", "model.onnx", "voices.npz"])
        self.assertEqual(extra_o2, [])

        pats_st, _ = tts_server._download_plan_from_config(None, "de", siblings=["onnx/vocoder.onnx", "onnx/tts.json"])
        self.assertIn("onnx/*", pats_st)

    def test_local_and_non_http_urls_are_rejected(self):
        for url in ("file:///etc/passwd", "http://localhost/", "http://127.0.0.1/", "http://[::1]/"):
            with self.subTest(url=url), self.assertRaises(ValueError):
                doc_import._validate_public_url(url)

    def test_hf_cache_blobs_bytes_handles_symlinks_incomplete_and_dangling(self):
        import os
        import tts_server

        old_home = os.environ.get("HOME")
        with tempfile.TemporaryDirectory() as tmp:
            try:
                os.environ["HOME"] = tmp
                hub = os.path.join(tmp, ".cache", "huggingface", "hub")
                os.makedirs(os.path.join(hub, "blobs", "ab"))
                repo_blobs = os.path.join(hub, "models--KittenML--test-repo", "blobs")
                os.makedirs(repo_blobs)
                real_blob = os.path.join(hub, "blobs", "ab", "real1")
                with open(real_blob, "wb") as f:
                    f.write(b"x" * 4096)
                os.symlink("../../blobs/ab/real1", os.path.join(repo_blobs, "sym1"))
                os.symlink("../../blobs/ab/real1", os.path.join(repo_blobs, "sym1_dup"))
                os.symlink("../../blobs/ab/missing", os.path.join(repo_blobs, "dangling"))
                with open(os.path.join(repo_blobs, "part.incomplete"), "wb") as f:
                    f.write(b"y" * 1024)
                self.assertEqual(tts_server._hf_cache_blobs_bytes("KittenML/test-repo"), 5120)
            finally:
                if old_home is not None:
                    os.environ["HOME"] = old_home

    def test_mini_threads_scaling_for_apple_silicon_pcores(self):
        self.assertEqual(tts_server._mini_threads_for_pcores(4), 3)
        self.assertEqual(tts_server._mini_threads_for_pcores(5), 4)
        self.assertEqual(tts_server._mini_threads_for_pcores(6), 6)
        self.assertEqual(tts_server._mini_threads_for_pcores(8), 6)
        self.assertEqual(tts_server._mini_threads_for_pcores(10), 8)
        self.assertEqual(tts_server._mini_threads_for_pcores(12), 8)
        self.assertEqual(tts_server._mini_threads_for_pcores(16), 8)
        self.assertEqual(tts_server._mini_threads_for_pcores(24), 8)

    def test_offline_scope_preserves_existing_env_and_flag(self):
        import os
        import types

        fake_mod = types.ModuleType("huggingface_hub.constants")
        fake_mod.HF_HUB_OFFLINE = True
        prev_mod = sys.modules.get("huggingface_hub.constants")
        prev_env = os.environ.get("HF_HUB_OFFLINE")
        mgr = tts_server.ModelManager(bundled_nano_dir="")
        try:
            sys.modules["huggingface_hub.constants"] = fake_mod
            os.environ["HF_HUB_OFFLINE"] = "1"
            with mgr._offline_scope(True):
                self.assertEqual(os.environ.get("HF_HUB_OFFLINE"), "1")
                self.assertTrue(fake_mod.HF_HUB_OFFLINE)
                with mgr._offline_scope(False):
                    self.assertIsNone(os.environ.get("HF_HUB_OFFLINE"))
                    self.assertFalse(fake_mod.HF_HUB_OFFLINE)
                self.assertEqual(os.environ.get("HF_HUB_OFFLINE"), "1")
                self.assertTrue(fake_mod.HF_HUB_OFFLINE)
            self.assertEqual(os.environ.get("HF_HUB_OFFLINE"), "1")
            self.assertTrue(fake_mod.HF_HUB_OFFLINE)

            os.environ.pop("HF_HUB_OFFLINE", None)
            fake_mod.HF_HUB_OFFLINE = False
            with mgr._offline_scope(True):
                self.assertEqual(os.environ.get("HF_HUB_OFFLINE"), "1")
                self.assertTrue(fake_mod.HF_HUB_OFFLINE)
            self.assertIsNone(os.environ.get("HF_HUB_OFFLINE"))
            self.assertFalse(fake_mod.HF_HUB_OFFLINE)
        finally:
            if prev_env is None:
                os.environ.pop("HF_HUB_OFFLINE", None)
            else:
                os.environ["HF_HUB_OFFLINE"] = prev_env
            if prev_mod is None:
                sys.modules.pop("huggingface_hub.constants", None)
            else:
                sys.modules["huggingface_hub.constants"] = prev_mod

    def test_engine_status_engine_type_matches_mlx_availability(self):
        orig = tts_server._has_bundled_pure_mlx
        try:
            tts_server._has_bundled_pure_mlx = lambda: False
            st_off = tts_server.get_engine_status(None)
            self.assertEqual(st_off["mode"], "onnx-only")
            self.assertFalse(st_off["mlxAvailable"])
            self.assertEqual(st_off["engineType"], "onnx")

            tts_server._has_bundled_pure_mlx = lambda: True
            st_on = tts_server.get_engine_status(None)
            self.assertEqual(st_on["mode"], "ready")
            self.assertTrue(st_on["mlxAvailable"])
            self.assertEqual(st_on["engineType"], "pure-mlx")
        finally:
            tts_server._has_bundled_pure_mlx = orig

    def test_worker_controller_app_error_and_disconnect_cancellation(self):
        import json
        import os
        import socket
        import subprocess
        import time

        fake_worker = (
            "import json, sys, time\n"
            "for raw in sys.stdin:\n"
            "    req = json.loads(raw)\n"
            "    cmd = req.get('cmd')\n"
            "    if cmd == 'QUIT':\n"
            "        break\n"
            "    if cmd == 'FAIL':\n"
            "        sys.stdout.write(json.dumps({'ok': False, 'error': 'bad model'}) + '\\n')\n"
            "        sys.stdout.flush()\n"
            "    elif cmd == 'OK':\n"
            "        sys.stdout.write(json.dumps({'ok': True, 'val': 1}) + '\\n')\n"
            "        sys.stdout.flush()\n"
            "    elif cmd == 'SLOW_STREAM':\n"
            "        sys.stdout.write(json.dumps({'ok': True, 'type': 'chunk', 'n': 1}) + '\\n')\n"
            "        sys.stdout.flush()\n"
            "        time.sleep(req.get('sleep', 2.0))\n"
            "        sys.stdout.write(json.dumps({'ok': True, 'type': 'chunk', 'n': 2}) + '\\n')\n"
            "        sys.stdout.write(json.dumps({'ok': True, 'type': 'end'}) + '\\n')\n"
            "        sys.stdout.flush()\n"
        )

        class StubWorker(tts_server.WorkerController):
            def _ensure_started(self, target_model=None):
                if self.is_alive() and target_model and self.active_model and self.active_model != target_model:
                    self.stop()
                if self.is_alive():
                    return
                self.stop()
                self.proc = subprocess.Popen(
                    [sys.executable, "-B", "-c", fake_worker],
                    stdin=subprocess.PIPE,
                    stdout=subprocess.PIPE,
                    bufsize=0,
                )
                self.active_model = None
                self._stdout_buf.clear()
                self.last_active = time.monotonic()

        ctrl = StubWorker(idle_ttl_s=60)
        try:
            # Failed SYNTH keeps worker alive and does NOT mark rejected model active.
            r_fail = ctrl.call({"cmd": "FAIL"}, target_model="bad-model")
            self.assertFalse(r_fail["ok"])
            self.assertTrue(ctrl.is_alive())
            self.assertIsNone(ctrl.active_model)
            pid1 = ctrl.proc.pid

            # Same application error on SYNTH_STREAM keeps the same worker alive.
            with self.assertRaises(tts_server._WorkerAppError):
                list(ctrl.call_stream({"cmd": "FAIL"}, target_model="bad-model"))
            self.assertTrue(ctrl.is_alive())
            self.assertEqual(ctrl.proc.pid, pid1)
            self.assertIsNone(ctrl.active_model)

            # Successful call marks model active on the same warm worker.
            r_ok = ctrl.call({"cmd": "OK"}, target_model="good-model")
            self.assertTrue(r_ok["ok"])
            self.assertEqual(ctrl.proc.pid, pid1)
            self.assertEqual(ctrl.active_model, "good-model")

            # Half-close (SHUT_WR) still receives all stream chunks without false abort.
            c_half, s_half = socket.socketpair(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                c_half.shutdown(socket.SHUT_WR)
                chunks = list(
                    ctrl.call_stream({"cmd": "SLOW_STREAM", "sleep": 0.05}, target_model="good-model", cancel_sock=s_half)
                )
                self.assertEqual([c["n"] for c in chunks], [1, 2])
                self.assertTrue(ctrl.is_alive())
            finally:
                c_half.close()
                s_half.close()

            # Full client close aborts slow chunk 2 promptly instead of waiting 2.0s.
            c_abort, s_abort = socket.socketpair(socket.AF_UNIX, socket.SOCK_STREAM)
            try:
                gen = ctrl.call_stream({"cmd": "SLOW_STREAM", "sleep": 2.0}, target_model="good-model", cancel_sock=s_abort)
                first = next(gen)
                self.assertEqual(first["n"], 1)
                c_abort.close()
                t0 = time.monotonic()
                with self.assertRaises(tts_server._ClientDisconnected):
                    next(gen)
                elapsed = time.monotonic() - t0
                gen.close()
                self.assertLess(elapsed, 0.8)
                self.assertFalse(ctrl.is_alive())
            finally:
                c_abort.close()
                s_abort.close()
        finally:
            ctrl.stop(immediate=True)

    def test_is_mini_onnx_model_ignores_parent_folder_names(self):
        class DummyTTS:
            def __init__(self, cfg):
                self.config = cfg

        self.assertFalse(
            tts_server.ModelManager._is_mini_onnx_model(DummyTTS({"family": "nano"}), "/tmp/Mini Projekt/nano")
        )
        self.assertTrue(
            tts_server.ModelManager._is_mini_onnx_model(DummyTTS({"family": "mini"}), "/tmp/Normal/weights")
        )
        self.assertFalse(
            tts_server.ModelManager._is_mini_onnx_model(DummyTTS({}), "/Users/dominik/custom_voice")
        )
        self.assertTrue(
            tts_server.ModelManager._is_mini_onnx_model(DummyTTS({}), "/opt/models/kitten-tts-2-mini")
        )

    def test_local_onnx_quality_reports_actual_present_quantization(self):
        class DummyTTS:
            config = {
                "languages": {
                    "en": {
                        "model_file": "nano_en.onnx",
                        "model_files": {"int8": "nano_en.onnx", "int4": "nano_en_int4.onnx"},
                    }
                }
            }

        with tempfile.TemporaryDirectory() as folder:
            (Path(folder) / "nano_en.onnx").write_bytes(b"int8")
            self.assertEqual(
                tts_server.ModelManager._resolve_local_onnx_quality(DummyTTS(), "en", "int4", folder),
                "int8",
            )
            (Path(folder) / "nano_en_int4.onnx").write_bytes(b"int4")
            self.assertEqual(
                tts_server.ModelManager._resolve_local_onnx_quality(DummyTTS(), "en", "int4", folder),
                "int4",
            )

    def test_should_retry_online_and_shared_non_streaming_retry_policy(self):
        import inspect

        class LocalEntryNotFoundError(FileNotFoundError):
            pass

        self.assertFalse(tts_server._should_retry_online(LocalEntryNotFoundError("miss"), is_local_dir=True))
        self.assertTrue(tts_server._should_retry_online(LocalEntryNotFoundError("miss"), is_local_dir=False))
        self.assertFalse(tts_server._should_retry_online(FileNotFoundError("missing ref"), is_local_dir=False))
        self.assertFalse(tts_server._should_retry_online(RuntimeError("INVALID_PROTOBUF"), is_local_dir=False))

        mgr = tts_server.ModelManager(bundled_nano_dir="")
        calls = 0

        class BrokenLocalTTS:
            sample_rate = 24000
            available_voices = {"en": ["Eleanor"]}

            def generate(self, text, voice="Eleanor", language="en", speed=1.0):
                nonlocal calls
                calls += 1
                raise RuntimeError("INVALID_PROTOBUF")

        with tempfile.TemporaryDirectory() as folder:
            mgr.loaded_target = folder
            tts = BrokenLocalTTS()
            params = inspect.signature(tts.generate).parameters
            with self.assertRaises(RuntimeError):
                tts_server._run_non_streaming_tts(mgr, tts, params, "Hi", "Eleanor", "en", 1.0)
            self.assertEqual(calls, 1)

        # Remote cache-miss error retries exactly once online.
        remote_calls = 0

        class RemoteMissOnceTTS:
            sample_rate = 24000
            available_voices = {"en": ["Eleanor"]}

            def generate(self, text, voice="Eleanor", language="en", speed=1.0):
                nonlocal remote_calls
                remote_calls += 1
                if remote_calls == 1:
                    raise LocalEntryNotFoundError("not cached yet")
                return [0.0, 0.1]

        mgr.loaded_target = "KittenML/kitten-tts-2-mini"
        rtts = RemoteMissOnceTTS()
        rparams = inspect.signature(rtts.generate).parameters
        audio, sr, _, _ = tts_server._run_non_streaming_tts(mgr, rtts, rparams, "Hi", "Eleanor", "en", 1.0)
        self.assertEqual(remote_calls, 2)
        self.assertEqual(sr, 24000)
        self.assertEqual(audio, [0.0, 0.1])

    def test_hardware_profile_env_overrides_and_mlx_cache_eviction(self):
        import os

        prev_nt = os.environ.get("KITTEN_NANO_THREADS")
        prev_mt = os.environ.get("KITTEN_MINI_THREADS")
        try:
            os.environ["KITTEN_NANO_THREADS"] = "99"
            os.environ["KITTEN_MINI_THREADS"] = "5"
            prof = tts_server.detect_hardware_profile()
            self.assertEqual(prof["nanoThreads"], prof["totalCores"])
            if prof["appleSilicon"] and prof["eCores"] > 0 and prof["nanoThreads"] > prof["eCores"]:
                self.assertFalse(prof["nanoUseECores"])
            self.assertEqual(prof["miniThreads"], min(5, prof["totalCores"]))
            if prof["ramGB"] <= 16:
                self.assertEqual(prof["mlxCacheLimitMB"], 64)
        finally:
            if prev_nt is None:
                os.environ.pop("KITTEN_NANO_THREADS", None)
            else:
                os.environ["KITTEN_NANO_THREADS"] = prev_nt
            if prev_mt is None:
                os.environ.pop("KITTEN_MINI_THREADS", None)
            else:
                os.environ["KITTEN_MINI_THREADS"] = prev_mt

        # Verify _evict_mlx_ref_caches bounds both caches to maxRefCache.
        class FakeCodec:
            def __init__(self):
                self._ref_cache = {f"c{i}": i for i in range(5)}

        class FakeTTS:
            def __init__(self):
                self._reference_cache = {f"r{i}": i for i in range(5)}
                self.codec = FakeCodec()

        mgr = tts_server.ModelManager(bundled_nano_dir="")
        mgr.hw = dict(mgr.hw, maxRefCache=2)
        ftts = FakeTTS()
        tts_server._evict_mlx_ref_caches(mgr, ftts)
        self.assertEqual(len(ftts._reference_cache), 2)
        self.assertEqual(len(ftts.codec._ref_cache), 2)

    def test_txt_and_markdown_import_preserves_numbers_and_decodes_utf16_bom(self):
        with tempfile.TemporaryDirectory() as folder:
            rep = Path(folder) / "report.txt"
            rep.write_text("Jahresbericht\n\n2026\n\nErgebnis ist stabil.\n\n12345\n\n· · ·\n\nEnde.\n", encoding="utf-8")
            text = doc_import.import_file(str(rep))["chapters"][0]["text"]
            self.assertIn("2026", text)
            self.assertIn("12345", text)
            self.assertNotIn("· · ·", text)

            # Aggressive web cleaning still removes pagination counters like "1 / 12", non-aggressive keeps them.
            self.assertNotIn("1 / 12", doc_import._clean_article_text("Titel\n\n1 / 12\n\nAbsatz.", aggressive=True))
            self.assertIn("1 / 12", doc_import._clean_article_text("Titel\n\n1 / 12\n\nAbsatz.", aggressive=False))

            # UTF-16 LE & BE with BOM import cleanly with 0 NUL bytes.
            sample = "Hallo Welt aus einer UTF-16 Datei mit BOM."
            for enc, name in (("utf-16", "u16le.txt"), ("utf-16-be", "u16be.txt")):
                p = Path(folder) / name
                raw = (b"\xfe\xff" + sample.encode("utf-16-be")) if enc == "utf-16-be" else sample.encode("utf-16")
                p.write_bytes(raw)
                res = doc_import.import_file(str(p))
                self.assertEqual(res["chapters"][0]["text"], sample)
                self.assertNotIn("\x00", res["chapters"][0]["text"])

            md = Path(folder) / "u16.md"
            md.write_bytes("# Kapitel\n\nHallo Markdown UTF-16.\n".encode("utf-16"))
            md_res = doc_import.import_file(str(md))
            self.assertIn("Hallo Markdown UTF-16.", md_res["chapters"][0]["text"])
            self.assertNotIn("\x00", md_res["chapters"][0]["text"])

            # Binary file with NUL bytes is rejected honestly instead of returning ok=True.
            bin_p = Path(folder) / "binary.txt"
            bin_p.write_bytes(b"abc\x00def\x00ghi")
            with self.assertRaises(ValueError):
                doc_import.import_file(str(bin_p))

            # Oversized TXT and Markdown files are rejected instead of silently truncated.
            orig_max = doc_import.MAX_DOC_BYTES
            try:
                doc_import.MAX_DOC_BYTES = 64
                for ext in ("txt", "md"):
                    ok_p = Path(folder) / f"exact.{ext}"
                    ok_p.write_text("A" * 64, encoding="utf-8")
                    self.assertEqual(doc_import.import_file(str(ok_p))["chapters"][0]["text"], "A" * 64)

                    big_p = Path(folder) / f"too_big.{ext}"
                    big_p.write_text("A" * 65, encoding="utf-8")
                    with self.assertRaises(ValueError):
                        doc_import.import_file(str(big_p))
            finally:
                doc_import.MAX_DOC_BYTES = orig_max

    def test_supertonic_splitting_and_currency_thousands_normalization(self):
        import supertonic3

        base = "Dies ist ein langer deutscher Absatz ohne jedes Satzzeichen der die Aufteilung prueft "
        para = (base * 12)[:959].strip()
        chunks = supertonic3._split_long_chunk(para, max_len=260)
        self.assertGreater(len(chunks), 3)
        self.assertTrue(all(len(c) <= 260 for c in chunks))
        self.assertEqual(" ".join(chunks), para)

        # Hard-split fallback for a single spaceless token longer than max_len.
        hard = supertonic3._split_long_chunk("x" * 600, max_len=260)
        self.assertEqual([len(c) for c in hard], [260, 260, 80])

        usd_1k = supertonic3._normalize_text("$1,000.50", "en")
        self.assertNotIn(",000", usd_1k)
        self.assertIn("dollars", usd_1k)
        self.assertIn("dollar.", supertonic3._normalize_text("$1", "en"))
        self.assertNotIn("dollars", supertonic3._normalize_text("$1", "en"))
        self.assertIn(", which is cheap.", supertonic3._normalize_text("It costs $5, which is cheap.", "en"))

        eur_1k = supertonic3._normalize_text("1.000,50 €", "de")
        self.assertNotIn("1.null", eur_1k)
        self.assertNotIn("1.0", eur_1k)
        self.assertIn("Euro", eur_1k)


if __name__ == "__main__":
    unittest.main()
