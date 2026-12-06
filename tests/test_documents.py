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


if __name__ == "__main__":
    unittest.main()
