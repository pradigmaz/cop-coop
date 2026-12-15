"""Round trip of the updater core against a local fake server. Run: python3 -I tests/test_roundtrip.py"""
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
from coopupd import core, publish  # noqa: E402

KORD = "2026.12.14-dev.148"


def w(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)


def make_pack(root, dll=b"DLL-v1" * 50000, script=b"line1\r\nline2\r\n"):
    w(os.path.join(root, "game", "bin", "xrGame.dll"), dll)
    w(os.path.join(root, "game", "gamedata", "scripts", "coop_net.script"), script)
    w(os.path.join(root, "game", "ixr_addons", "zzzz_coop", "addon.init"), b"addon\n")
    w(os.path.join(root, "apply_coop_patch.ps1"), b"# patcher\n")


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a):
        pass


class T(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.mkdtemp()
        self.pack = os.path.join(self.d, "pack")
        self.tree = os.path.join(self.d, "tree")
        self.game = os.path.join(self.d, "game")
        make_pack(self.pack)
        w(os.path.join(self.game, ".launcher", "installed-state.json"), json.dumps({"version": KORD}).encode())
        w(os.path.join(self.game, "bin", "xrGame.dll"), b"KORD-ORIGINAL-DLL")
        self.calls = []
        self.srv = None

    def tearDown(self):
        if self.srv:
            self.srv.shutdown()
        shutil.rmtree(self.d, ignore_errors=True)

    def publish(self, rid="v0.1.0-alpha", **kw):
        return publish.build_release(self.pack, self.tree, rid, KORD, **kw)

    def serve(self):
        h = functools.partial(Quiet, directory=self.tree)
        self.srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), h)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        return core.Source("http://127.0.0.1:%d/" % self.srv.server_address[1], retries=1)

    def runner(self, cmd):
        self.calls.append(cmd)
        return 0, "Nothing to do: every edit is already applied." if "-DryRun" in cmd else "DONE: 2 file(s) patched."

    def manifest(self, src):
        c = src.catalog()
        return src.manifest(c["releases"][0])

    def test_01_install_repeat_repair(self):
        s = self.publish()
        self.assertEqual(s["files"], 3)
        src = self.serve()
        m = self.manifest(src)
        ev = []
        r = core.install(self.game, src, m, progress=ev.append, runner=self.runner)
        self.assertEqual(r["changed"], 3)
        self.assertEqual(r["patcher"], "ok")
        for rel in ("bin/xrGame.dll", "gamedata/scripts/coop_net.script", "ixr_addons/zzzz_coop/addon.init"):
            a = open(os.path.join(self.pack, "game", *rel.split("/")), "rb").read()
            b = open(os.path.join(self.game, *rel.split("/")), "rb").read()
            self.assertEqual(a, b, rel)  # byte for byte, CRLF kept
        self.assertTrue(r["backup"])
        self.assertEqual(open(os.path.join(r["backup"], "bin", "xrGame.dll"), "rb").read(), b"KORD-ORIGINAL-DLL")
        rec = core.read_installed(self.game)
        self.assertEqual(rec["release"], "v0.1.0-alpha")
        self.assertEqual(os.listdir(os.path.join(self.game, ".coop", "cache")).__len__(), 3)
        self.assertTrue(any(e["type"] == "download" for e in ev))
        # second run: nothing to do, nothing downloaded, no backup
        ev2 = []
        r2 = core.install(self.game, src, m, progress=ev2.append, runner=self.runner)
        self.assertEqual(r2["changed"], 0)
        self.assertIsNone(r2["backup"])
        self.assertFalse(any(e["type"] == "download" for e in ev2))
        # tamper (like Kord's launcher reverting a file) -> scan sees it, repair fixes it
        p = os.path.join(self.game, "gamedata", "scripts", "coop_net.script")
        w(p, b"reverted")
        st = dict((rel, s_) for rel, s_, _ in core.scan(self.game, m))
        self.assertEqual(st["gamedata/scripts/coop_net.script"], "different")
        r3 = core.install(self.game, src, m, runner=self.runner)
        self.assertEqual(r3["changed"], 1)
        self.assertEqual(open(p, "rb").read(), b"line1\r\nline2\r\n")
        self.assertEqual(core.patcher_status(self.game, m, self.runner)[0], "ok")

    def test_02_wrong_game_version(self):
        self.publish()
        src = self.serve()
        m = self.manifest(src)
        w(os.path.join(self.game, ".launcher", "installed-state.json"), json.dumps({"version": "2026.12.05-dev.138"}).encode())
        self.assertEqual(core.check_compat(m, core.read_kord_state(self.game))[0], "mismatch")
        with self.assertRaises(core.UpdaterError):
            core.install(self.game, src, m, runner=self.runner)
        self.assertEqual(open(os.path.join(self.game, "bin", "xrGame.dll"), "rb").read(), b"KORD-ORIGINAL-DLL")
        os.remove(os.path.join(self.game, ".launcher", "installed-state.json"))
        self.assertEqual(core.check_compat(m, core.read_kord_state(self.game))[0], "unknown")

    def test_03_corrupted_blob_changes_nothing(self):
        self.publish()
        src = self.serve()
        m = self.manifest(src)
        bad = [f for f in m["files"] if f["path"].endswith(".script")][0]
        bp = os.path.join(self.tree, *core.blob_rel(bad["sha256"]).split("/"))
        w(bp, b"X" * bad["size"])  # same size, other bytes
        with self.assertRaises(core.UpdaterError) as c:
            core.install(self.game, src, m, runner=self.runner)
        self.assertIn("checksum", str(c.exception))
        self.assertEqual(open(os.path.join(self.game, "bin", "xrGame.dll"), "rb").read(), b"KORD-ORIGINAL-DLL")
        self.assertFalse(os.path.exists(os.path.join(self.game, "gamedata", "scripts", "coop_net.script")))
        self.assertFalse(os.path.exists(os.path.join(self.game, ".coop", "installed.json")))

    def test_04_unsafe_manifest(self):
        self.publish()
        src = self.serve()
        m = self.manifest(src)
        m["files"][0]["path"] = "../evil.dll"
        with self.assertRaises(core.UpdaterError):
            core.install(self.game, src, m, runner=self.runner)
        for bad in ("C:/x.dll", "/abs", "a//b", "a/../b", ""):
            with self.assertRaises(core.UpdaterError):
                core.norm_rel(bad)

    def test_05_keep_8_releases_and_prune(self):
        for i in range(10):
            make_pack(self.pack, dll=("DLL-%d" % i).encode() * 1000)
            s = self.publish("v0.%d.0-alpha" % i)
        cat = json.load(open(os.path.join(self.tree, "latest.json")))
        self.assertEqual(len(cat["releases"]), 8)
        self.assertEqual(cat["latest"], "v0.9.0-alpha")
        self.assertEqual(sorted(os.listdir(os.path.join(self.tree, "releases"))).__len__(), 8)
        self.assertFalse(os.path.exists(os.path.join(self.tree, "releases", "v0.0.0-alpha.json")))
        blobs = [n for _, _, fn in os.walk(os.path.join(self.tree, "blobs")) for n in fn]
        self.assertEqual(len(blobs), 8 + 2 + 1)  # 8 different DLLs + the 2 files and the patcher that never change
        self.assertEqual(open(os.path.join(self.tree, ".gitattributes")).read(), "* -text\n")
        with self.assertRaises(ValueError):
            self.publish("0.1")

    def test_06_self_update_swap(self):
        up = os.path.join(self.d, "CoopUpdater.exe")
        w(up, b"NEW-EXE")
        self.publish(updater={"version": "1.2.0", "exe": up})
        src = self.serve()
        cat = src.catalog()
        self.assertIsNone(core.updater_update(cat, "1.2.0"))
        u = core.updater_update(cat, "1.0.0")
        self.assertEqual(u["version"], "1.2.0")
        cur = os.path.join(self.d, "run", "CoopUpdater.exe")
        w(cur, b"OLD-EXE")
        new = core.download_updater(src, u, os.path.join(self.d, "run"))
        core.apply_self_update(cur, new)
        self.assertEqual(open(cur, "rb").read(), b"NEW-EXE")
        self.assertEqual(open(cur + ".old", "rb").read(), b"OLD-EXE")
        core.cleanup_old(cur)
        self.assertFalse(os.path.exists(cur + ".old"))
        self.assertEqual(core.parse_ver("1.10.0") > core.parse_ver("1.9.3"), True)

    def test_07_catalog_for_version_picker(self):
        self.publish("v0.10.0-alpha")
        make_pack(self.pack, dll=b"other" * 1000)
        self.publish("v0.11.0-alpha", extra_kord=["2026.12.13-dev.147"])
        src = self.serve()
        cat = src.catalog()
        self.assertEqual([e["id"] for e in cat["releases"]], ["v0.11.0-alpha", "v0.10.0-alpha"])
        self.assertEqual(cat["releases"][0]["kord_label"], "dev.148")
        self.assertIn("2026.12.13-dev.147", cat["releases"][0]["kord"])
        self.assertNotIn("2026.12.13-dev.147", cat["releases"][1]["kord"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
