"""Window logic without Qt: finding the game, states of the installed co-op, Russian texts. Run: python3 -I -W ignore::ResourceWarning tests/test_service.py"""
import functools
import http.server
import json
import os
import shutil
import sys
import tempfile
import threading
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from coopupd import core, publish, service  # noqa: E402
from test_roundtrip import KORD, Quiet, make_pack, w  # noqa: E402


class S(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.mkdtemp()
        self.pack, self.tree, self.game = (os.path.join(self.d, x) for x in ("pack", "tree", "game"))
        make_pack(self.pack)
        self.kord(KORD)
        w(os.path.join(self.game, "bin", "xrGame.dll"), b"KORD")
        self.srvs = []
        self.dry = "Nothing to do: every edit is already applied."
        self.code = 0

    def tearDown(self):
        for s in self.srvs:
            s.shutdown()
            s.server_close()
        shutil.rmtree(self.d, ignore_errors=True)

    def kord(self, v):
        w(os.path.join(self.game, ".launcher", "installed-state.json"), json.dumps({"version": v}).encode())

    def src(self):
        srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=self.tree))
        self.srvs.append(srv)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        return core.Source(["http://127.0.0.1:%d/" % srv.server_address[1]], retries=1, timeout=3)

    def runner(self, cmd):
        if "-DryRun" in cmd:
            return self.code, self.dry
        return 0, "DONE"

    def status(self, src=None):
        return service.check_status(self.game, src or self.src(), self.runner)

    def install(self, src):
        st = service.check_status(self.game, src, self.runner)
        core.install(self.game, src, st["manifest"], runner=self.runner)

    def test_find_game_and_settings(self):
        other = os.path.join(self.d, "other")
        self.assertFalse(service.is_game_dir(other))
        self.assertTrue(service.is_game_dir(self.game))
        st = service.Settings(os.path.join(self.d, "cfg", "s.json"))
        self.assertIsNone(service.find_game(None, st, None))
        st.set("game_dir", self.game)
        self.assertEqual(service.Settings(st.path).get("game_dir"), self.game)
        self.assertEqual(service.find_game(None, service.Settings(st.path), other), os.path.abspath(self.game))
        self.assertEqual(service.find_game(self.game, None, None), os.path.abspath(self.game))

    def test_texts(self):
        self.assertEqual(service.fmt_size(9 * 1024 * 1024), "9,0 МБ")
        self.assertEqual(service.fmt_size(2048), "2 КБ")
        self.assertIn("ничего не изменено", service.human("cancelled"))
        self.assertIn("другой апдейтер", service.human("another updater is working in this game folder"))
        self.assertIn("dev.139", service.human("game version dev.139, release built for dev.148"))
        self.assertIn("bin/xrGame.dll", service.human("file is in use (close the game): bin/xrGame.dll"))
        self.assertIn("зеркала", service.human("all sources failed for latest.json: x"))
        self.assertIn("повреждены", service.human("unsafe path in manifest: '../x'"))
        self.assertTrue(service.human("something new").startswith("Ошибка:"))

    def test_states(self):
        dead = core.Source(["http://127.0.0.1:9/"], retries=1, timeout=1)
        st = self.status(dead)
        self.assertEqual(st["state"], "offline")
        self.assertTrue(st["error"].startswith("all sources failed"))
        self.assertEqual(service.describe(st)["action"], "retry")

        publish.build_release(self.pack, self.tree, "v0.1.0-alpha", KORD)
        src = self.src()
        st = self.status(src)
        self.assertEqual(st["state"], "not_installed")
        d = service.describe(st)
        self.assertEqual((d["action"], d["button"]), ("install", "Установить"))
        self.assertIn("v0.1.0-alpha (dev.148)", d["text"])

        self.install(src)
        st = self.status(src)
        self.assertEqual(st["state"], "ok")
        self.assertEqual(st["installed_label"], "v0.1.0-alpha (dev.148)")
        d = service.describe(st)
        self.assertEqual((d["action"], d["tone"], d["restore"]), (None, "ok", True))

        self.dry = "DRY RUN: 2 file(s) would be changed"  # Kord's launcher reverted files the patcher changes
        self.assertEqual(self.status(src)["state"], "patch")
        self.code = 1
        self.dry = "[STOP] anchor not found"
        st = self.status(src)
        self.assertEqual(st["state"], "patch_problem")
        self.assertEqual(service.describe(st)["action"], "repair")
        self.code, self.dry = 0, "Nothing to do: every edit is already applied."

        w(os.path.join(self.game, "gamedata", "scripts", "coop_net.script"), b"reverted")
        st = self.status(src)
        self.assertEqual(st["state"], "repair")
        self.assertEqual(len(st["plan"]["todo"]), 1)
        self.install(src)
        self.assertEqual(self.status(src)["state"], "ok")

        make_pack(self.pack, dll=b"DLL-v2" * 1000)
        publish.build_release(self.pack, self.tree, "v0.2.0-alpha", KORD)
        st = self.status(src)
        self.assertEqual(st["state"], "update")
        self.assertEqual(st["installed_label"], "v0.1.0-alpha (dev.148)")
        self.assertIn("v0.2.0-alpha", service.describe(st)["text"])
        self.assertEqual([r["id"] for r in st["releases"]], ["v0.2.0-alpha", "v0.1.0-alpha"])

        self.kord("2026.12.20-dev.150")
        st = self.status(src)
        self.assertEqual((st["state"], st["mismatch"][0]), ("mismatch", "newer"))
        self.assertIsNone(service.describe(st)["action"])
        self.kord("2026.11.20-dev.139")
        self.assertEqual(self.status(src)["mismatch"][0], "older")
        shutil.rmtree(os.path.join(self.game, ".launcher"))
        st = self.status(src)
        self.assertEqual((st["state"], st["mismatch"][0]), ("mismatch", "unknown"))

    def test_updater_offer(self):
        exe = os.path.join(self.d, "CoopUpdater.exe")
        w(exe, b"MZ" + b"x" * 1000)
        publish.build_release(self.pack, self.tree, "v0.1.0-alpha", KORD, updater={"version": "1.0.0", "exe": exe})
        self.assertIsNone(self.status()["updater"])  # the same version as this updater
        publish.build_release(self.pack, self.tree, "v0.1.1-alpha", KORD, updater={"version": "9.0.0", "exe": exe})
        self.assertEqual(self.status()["updater"]["version"], "9.0.0")


if __name__ == "__main__":
    unittest.main(verbosity=2)
