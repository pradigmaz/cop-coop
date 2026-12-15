"""Round trip of the updater core against local fake servers. Run: python3 -I -W ignore::ResourceWarning tests/test_roundtrip.py"""
import functools
import http.server
import json
import os
import shutil
import sys
import tempfile
import threading
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
from coopupd import core, publish  # noqa: E402

KORD = "2026.12.14-dev.148"


def w(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)


def rd(path):
    with open(path, "rb") as f:
        return f.read()


def make_pack(root, dll=b"DLL-v1" * 50000, script=b"line1\r\nline2\r\n", extra=()):
    w(os.path.join(root, "game", "bin", "xrGame.dll"), dll)
    w(os.path.join(root, "game", "gamedata", "scripts", "coop_net.script"), script)
    w(os.path.join(root, "game", "ixr_addons", "zzzz_coop", "addon.init"), b"addon\n")
    w(os.path.join(root, "apply_coop_patch.ps1"), b"# patcher\n")
    for rel, data in extra:
        w(os.path.join(root, "game", *rel.split("/")), data)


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
        self.srvs = []

    def tearDown(self):
        for s in self.srvs:
            s.shutdown()
            s.server_close()
        shutil.rmtree(self.d, ignore_errors=True)

    def publish(self, rid="v0.1.0-alpha", **kw):
        return publish.build_release(self.pack, self.tree, rid, KORD, **kw)

    def serve(self, tree=None, **kw):
        h = functools.partial(Quiet, directory=tree or self.tree)
        srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), h)
        self.srvs.append(srv)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        return "http://127.0.0.1:%d/" % srv.server_address[1]

    def source(self, *bases, **kw):
        kw.setdefault("retries", 1)
        kw.setdefault("timeout", 3)
        return core.Source(list(bases) or [self.serve()], **kw)

    def runner(self, cmd):
        self.calls.append(cmd)
        return 0, "Nothing to do: every edit is already applied." if "-DryRun" in cmd else "DONE: 2 file(s) patched."

    def manifest(self, src):
        return src.manifest(src.catalog()["releases"][0])

    def test_01_install_repeat_repair(self):
        s = self.publish()
        self.assertEqual(s["files"], 3)
        src = self.source()
        m = self.manifest(src)
        ev = []
        r = core.install(self.game, src, m, progress=ev.append, runner=self.runner)
        self.assertEqual(r["changed"], 3)
        self.assertEqual(r["patcher"], "ok")
        for rel in ("bin/xrGame.dll", "gamedata/scripts/coop_net.script", "ixr_addons/zzzz_coop/addon.init"):
            self.assertEqual(rd(os.path.join(self.pack, "game", *rel.split("/"))), rd(os.path.join(self.game, *rel.split("/"))), rel)
        self.assertEqual(rd(os.path.join(r["backup"], "bin", "xrGame.dll")), b"KORD-ORIGINAL-DLL")
        self.assertEqual(core.read_installed(self.game)["release"], "v0.1.0-alpha")
        self.assertEqual(len(os.listdir(os.path.join(self.game, ".coop", "cache"))), 3)
        self.assertTrue(any(e["type"] == "download" for e in ev))
        ev2 = []
        r2 = core.install(self.game, src, m, progress=ev2.append, runner=self.runner)
        self.assertEqual(r2["changed"], 0)
        self.assertIsNone(r2["backup"])
        self.assertFalse(any(e["type"] == "download" for e in ev2))
        p = os.path.join(self.game, "gamedata", "scripts", "coop_net.script")
        w(p, b"reverted")
        st = dict((rel, s_) for rel, s_, _ in core.scan(self.game, m))
        self.assertEqual(st["gamedata/scripts/coop_net.script"], "different")
        pl = core.plan(self.game, m)
        self.assertEqual((len(pl["todo"]), pl["bytes"]), (1, len(b"line1\r\nline2\r\n")))
        r3 = core.install(self.game, src, m, runner=self.runner)
        self.assertEqual(r3["changed"], 1)
        self.assertEqual(rd(p), b"line1\r\nline2\r\n")
        self.assertEqual(core.patcher_status(self.game, m, self.runner)[0], "ok")

    def test_02_wrong_game_version(self):
        self.publish()
        src = self.source()
        m = self.manifest(src)
        w(os.path.join(self.game, ".launcher", "installed-state.json"), json.dumps({"version": "2026.12.05-dev.138"}).encode())
        self.assertEqual(core.check_compat(m, core.read_kord_state(self.game))[0], "mismatch")
        with self.assertRaises(core.UpdaterError):
            core.install(self.game, src, m, runner=self.runner)
        self.assertEqual(rd(os.path.join(self.game, "bin", "xrGame.dll")), b"KORD-ORIGINAL-DLL")
        os.remove(os.path.join(self.game, ".launcher", "installed-state.json"))
        self.assertEqual(core.check_compat(m, core.read_kord_state(self.game))[0], "unknown")

    def test_03_corrupted_blob_changes_nothing(self):
        self.publish()
        src = self.source()
        m = self.manifest(src)
        bad = [f for f in m["files"] if f["path"].endswith(".script")][0]
        w(os.path.join(self.tree, *core.blob_rel(bad["sha256"]).split("/")), b"X" * bad["size"])
        with self.assertRaises(core.UpdaterError) as c:
            core.install(self.game, src, m, runner=self.runner)
        self.assertIn("checksum", str(c.exception))
        self.assertEqual(rd(os.path.join(self.game, "bin", "xrGame.dll")), b"KORD-ORIGINAL-DLL")
        self.assertFalse(os.path.exists(os.path.join(self.game, "gamedata", "scripts", "coop_net.script")))
        self.assertFalse(os.path.exists(os.path.join(self.game, ".coop", "installed.json")))

    def test_04_unsafe_manifest(self):
        self.publish()
        src = self.source()
        m = self.manifest(src)
        m["files"][0]["path"] = "../evil.dll"
        with self.assertRaises(core.UpdaterError):
            core.install(self.game, src, m, runner=self.runner)
        m2 = self.manifest(src)
        m2["remove"] = ["bin/../../x"]
        with self.assertRaises(core.UpdaterError):
            core.check_manifest(m2)
        for bad in ("C:/x.dll", "/abs", "a//b", "a/../b", ""):
            with self.assertRaises(core.UpdaterError):
                core.norm_rel(bad)

    def test_05_keep_8_releases_and_prune(self):
        for i in range(10):
            make_pack(self.pack, dll=("DLL-%d" % i).encode() * 1000)
            self.publish("v0.%d.0-alpha" % i)
        cat = json.loads(rd(os.path.join(self.tree, "latest.json")))
        self.assertEqual(len(cat["releases"]), 8)
        self.assertEqual(cat["latest"], "v0.9.0-alpha")
        self.assertEqual(len(os.listdir(os.path.join(self.tree, "releases"))), 8)
        blobs = [n for _, _, fn in os.walk(os.path.join(self.tree, "blobs")) for n in fn]
        self.assertEqual(len(blobs), 8 + 2 + 1)
        self.assertEqual(rd(os.path.join(self.tree, ".gitattributes")), b"* -text\n")
        with self.assertRaises(ValueError):
            self.publish("0.1")

    def test_06_self_update_swap(self):
        up = os.path.join(self.d, "CoopUpdater.exe")
        w(up, b"NEW-EXE")
        self.publish(updater={"version": "1.2.0", "exe": up})
        src = self.source()
        cat = src.catalog()
        self.assertIsNone(core.updater_update(cat, "1.2.0"))
        u = core.updater_update(cat, "1.0.0")
        self.assertEqual(u["version"], "1.2.0")
        cur = os.path.join(self.d, "run", "CoopUpdater.exe")
        w(cur, b"OLD-EXE")
        new = core.download_updater(src, u, os.path.join(self.d, "run"))
        core.apply_self_update(cur, new)
        self.assertEqual(rd(cur), b"NEW-EXE")
        self.assertEqual(rd(cur + ".old"), b"OLD-EXE")
        core.cleanup_old(cur)
        self.assertFalse(os.path.exists(cur + ".old"))
        self.assertTrue(core.parse_ver("1.10.0") > core.parse_ver("1.9.3"))

    def test_07_catalog_for_version_picker(self):
        self.publish("v0.10.0-alpha")
        make_pack(self.pack, dll=b"other" * 1000)
        self.publish("v0.11.0-alpha", extra_kord=["2026.12.13-dev.147"])
        cat = self.source().catalog()
        self.assertEqual([e["id"] for e in cat["releases"]], ["v0.11.0-alpha", "v0.10.0-alpha"])
        self.assertEqual(cat["releases"][0]["kord_label"], "dev.148")
        self.assertIn("2026.12.13-dev.147", cat["releases"][0]["kord"])
        self.assertNotIn("2026.12.13-dev.147", cat["releases"][1]["kord"])

    def test_08_mirror_failover(self):
        self.publish()
        good = self.serve()
        # first base is dead (nothing listens on port 1): everything comes from the second one
        src = self.source("http://127.0.0.1:1/", good)
        m = self.manifest(src)
        core.install(self.game, src, m, runner=self.runner)
        self.assertEqual(src.last_base, good)
        # first base serves a WRONG file, the second one the right one
        tree2 = os.path.join(self.d, "tree2")
        shutil.copytree(self.tree, tree2)
        for f in m["files"]:
            w(os.path.join(tree2, *core.blob_rel(f["sha256"]).split("/")), b"Z" * f["size"])
        shutil.rmtree(os.path.join(self.game, ".coop", "cache"))
        os.remove(os.path.join(self.game, "gamedata", "scripts", "coop_net.script"))
        src2 = self.source(self.serve(tree2), good)
        core.install(self.game, src2, self.manifest(src2), runner=self.runner)
        self.assertEqual(rd(os.path.join(self.game, "gamedata", "scripts", "coop_net.script")), b"line1\r\nline2\r\n")
        self.assertEqual(src2.last_base, good)
        # every source is dead -> a clear error
        with self.assertRaises(core.UpdaterError) as c:
            self.source("http://127.0.0.1:1/", "http://127.0.0.1:2/").catalog()
        self.assertIn("all sources failed", str(c.exception))

    def test_09_catalog_mirrors(self):
        with self.assertRaises(ValueError):
            self.publish(mirrors=["http://not-https.example/"])
        self.publish(mirrors=["https://gitlab.example/u/r/-/raw/coop-release/"])
        p = os.path.join(self.tree, "latest.json")
        cat = json.loads(rd(p))
        cat["mirrors"].append("http://evil.example/")
        w(p, json.dumps(cat).encode())
        src = self.source()
        src.catalog()
        self.assertIn("https://gitlab.example/u/r/-/raw/coop-release/", src.bases)
        self.assertNotIn("http://evil.example/", src.bases)
        self.assertEqual(core.raw_base("gitlab", "u", "r"), "https://gitlab.com/u/r/-/raw/coop-release/")
        self.assertEqual(core.raw_base("codeberg", "u", "r"), "https://codeberg.org/u/r/raw/branch/coop-release/")
        self.assertEqual(core.raw_base("gitea", "u", "r", host="gitea.com"), "https://gitea.com/u/r/raw/branch/coop-release/")
        self.assertEqual(core.DEFAULT_BASES, [core.raw_base("github", "sirhimus", "cop-coop"), core.raw_base("gitlab", "coop-group3741651", "coop-project"),
                                              core.raw_base("gitea", "sirhimus", "cop-coop", host="gitea.com")])
        self.assertTrue(all(b.startswith("https://") and b.endswith("/") for b in core.DEFAULT_BASES))
        self.publish("v0.2.0-alpha")  # the list of mirrors is kept when a later publish does not name it
        self.assertEqual(len(json.loads(rd(p))["mirrors"]), 2)

    def test_10_removed_files(self):
        make_pack(self.pack, extra=[("gamedata/scripts/old_a.script", b"A"), ("gamedata/scripts/old_b.script", b"B")])
        self.publish()
        src = self.source()
        core.install(self.game, src, self.manifest(src), runner=self.runner)
        w(os.path.join(self.game, "gamedata", "scripts", "old_b.script"), b"B-edited-by-the-player")
        w(os.path.join(self.game, "gamedata", "scripts", "coop_statdiag.script"), b"legacy")  # not installed by the updater: only the explicit list knows it
        shutil.rmtree(os.path.join(self.pack, "game", "ixr_addons"))
        os.remove(os.path.join(self.pack, "game", "gamedata", "scripts", "old_a.script"))
        os.remove(os.path.join(self.pack, "game", "gamedata", "scripts", "old_b.script"))
        self.publish("v0.2.0-alpha", remove=["gamedata/scripts/coop_statdiag.script"])
        src2 = self.source()
        m2 = self.manifest(src2)
        pl = core.plan(self.game, m2)
        self.assertEqual(sorted(pl["remove"]), ["gamedata/scripts/coop_statdiag.script", "gamedata/scripts/old_a.script", "gamedata/scripts/old_b.script", "ixr_addons/zzzz_coop/addon.init"])
        r = core.install(self.game, src2, m2, runner=self.runner)
        self.assertEqual(sorted(r["removed"]), ["gamedata/scripts/coop_statdiag.script", "gamedata/scripts/old_a.script", "ixr_addons/zzzz_coop/addon.init"])
        self.assertEqual(r["kept"], ["gamedata/scripts/old_b.script"])
        self.assertTrue(os.path.exists(os.path.join(self.game, "gamedata", "scripts", "old_b.script")))
        self.assertFalse(os.path.exists(os.path.join(self.game, "gamedata", "scripts", "old_a.script")))
        self.assertEqual(rd(os.path.join(r["backup"], "_removed", "gamedata", "scripts", "old_a.script")), b"A")
        self.assertFalse(os.path.exists(os.path.join(self.game, "ixr_addons")))  # empty folders go too
        self.assertTrue(os.path.isdir(self.game))

    def test_11_lock(self):
        self.publish()
        src = self.source()
        m = self.manifest(src)
        with core.Lock(self.game):
            with self.assertRaises(core.UpdaterError) as c:
                core.install(self.game, src, m, runner=self.runner)
            self.assertIn("another updater", str(c.exception))
        self.assertEqual(core.install(self.game, src, m, runner=self.runner)["changed"], 3)

    def test_12_pause_and_cancel(self):
        make_pack(self.pack, dll=os.urandom(3 * 1024 * 1024))
        self.publish()
        src = self.source()
        m = self.manifest(src)
        ctl = core.Control()
        state = {"done": False}

        def on(e):
            if e["type"] == "bytes" and not state["done"]:
                state["done"] = True
                ctl.pause()
                threading.Timer(0.8, ctl.resume).start()
        t0 = time.time()
        core.install(self.game, src, m, progress=on, ctl=ctl, runner=self.runner)
        self.assertGreaterEqual(time.time() - t0, 0.7)  # it really waited while paused
        self.assertEqual(rd(os.path.join(self.game, "bin", "xrGame.dll")), rd(os.path.join(self.pack, "game", "bin", "xrGame.dll")))
        # cancel: nothing changes, no half-files
        game2 = os.path.join(self.d, "game2")
        w(os.path.join(game2, ".launcher", "installed-state.json"), json.dumps({"version": KORD}).encode())
        ctl2 = core.Control()
        with self.assertRaises(core.Cancelled):
            core.install(game2, src, m, progress=lambda e: ctl2.cancel() if e["type"] == "bytes" else None, ctl=ctl2, runner=self.runner)
        left = [n for _, _, fn in os.walk(game2) for n in fn if n.endswith(".part") or n == "installed.json" or n.endswith(".coop_new")]
        self.assertEqual(left, [])
        self.assertFalse(os.path.exists(os.path.join(game2, "bin", "xrGame.dll")))
        lines = [json.loads(x) for x in rd(os.path.join(game2, ".coop", "update.log")).decode().splitlines()]
        self.assertEqual(lines[-1]["outcome"], "cancelled")

    def test_13_log(self):
        self.publish()
        src = self.source()
        m = self.manifest(src)
        core.install(self.game, src, m, runner=self.runner)
        lines = [json.loads(x) for x in rd(os.path.join(self.game, ".coop", "update.log")).decode().splitlines()]
        self.assertEqual([x["outcome"] for x in lines if x["operation"] == "install"], ["started", "completed"])
        self.assertTrue(all("timeUtc" in x and "updaterVersion" in x for x in lines))
        self.assertEqual(sum(1 for x in lines if x["operation"] == "download"), 3)
        w(os.path.join(self.game, ".launcher", "installed-state.json"), json.dumps({"version": "x-dev.1"}).encode())
        with self.assertRaises(core.UpdaterError):
            core.install(self.game, src, m, runner=self.runner)
        last = json.loads(rd(os.path.join(self.game, ".coop", "update.log")).decode().splitlines()[-1])
        self.assertEqual(last["outcome"], "failed")
        self.assertIn("release built for", last["reason"])

    def test_14_restart_environment(self):  # COOP: the restarted exe must not share the unpacked folder of the exe that exits (1.0.1)
        env = core.fresh_process_env({"Path": "x", "TEMP": "t", "_PYI_APPLICATION_HOME_DIR": "a", "_PYI_ARCHIVE_FILE": "b", "_MEIPASS2": "c"})
        self.assertEqual((env.get("Path"), env.get("TEMP")), ("x", "t"))
        self.assertEqual([k for k in env if k.upper().startswith("_PYI_") or k.upper() == "_MEIPASS2"], [])
        self.assertEqual(env["PYINSTALLER_RESET_ENVIRONMENT"], "1")


if __name__ == "__main__":
    unittest.main(verbosity=2)
