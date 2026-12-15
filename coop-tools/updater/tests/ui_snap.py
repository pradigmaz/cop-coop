"""Draws the updater window in its states into PNG files and checks what the buttons do (no screen needed, local fake server).
Run:  python ui_snap.py OUTDIR      (needs PySide6; QT_LIB=/folder if it was installed with pip --target)
Not part of the unit tests: it needs Qt. It is the way to look at the window without a Windows machine."""
import functools
import http.server
import json
import os
import shutil
import sys
import tempfile
import threading
import time

if os.environ.get("QT_LIB"):
    sys.path.insert(0, os.environ["QT_LIB"])
os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, ".."))
sys.path.insert(0, HERE)

from PySide6.QtWidgets import QApplication  # noqa: E402

from coopupd import core, icon, publish, service, ui  # noqa: E402
from test_roundtrip import KORD, make_pack, w  # noqa: E402


class Slow(http.server.SimpleHTTPRequestHandler):
    """A slow server, so that a progress bar can be caught half way."""
    def log_message(self, *a):
        pass

    def copyfile(self, src, out):
        while True:
            b = src.read(65536)
            if not b:
                break
            out.write(b)
            out.flush()
            time.sleep(0.03)


def main(outdir):
    os.makedirs(outdir, exist_ok=True)
    d = tempfile.mkdtemp()
    pack, tree, game = (os.path.join(d, x) for x in ("pack", "tree", "game"))
    make_pack(pack, dll=os.urandom(9 * 1024 * 1024))
    w(os.path.join(game, ".launcher", "installed-state.json"), json.dumps({"version": KORD}).encode())
    w(os.path.join(game, "bin", "xrGame.dll"), b"KORD-ORIGINAL-DLL")
    publish.build_release(pack, tree, "v0.11.0-alpha", KORD, notes="Первая альфа: хост + клиенты, общие машины, инвентарь по игрокам.")
    srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Slow, directory=tree))
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    base = "http://127.0.0.1:%d/" % srv.server_address[1]

    def fake_runner(cmd):
        return 0, "Nothing to do: every edit is already applied." if "-DryRun" in cmd else "DONE: 2 file(s) patched."

    app = QApplication([])
    app.setStyleSheet(ui.QSS)
    app.setWindowIcon(icon.qicon())
    settings = service.Settings(os.path.join(d, "settings.json"))
    win = ui.MainWindow(game, core.Source([base], retries=1, timeout=3), settings, runner=fake_runner)
    if os.environ.get("SNAP_SIZE"):  # COOP: e.g. SNAP_SIZE=780x540 to look at the smallest window or 1600x900 at a big one
        w_, h_ = os.environ["SNAP_SIZE"].split("x")
        win.resize(int(w_), int(h_))
    win.show()

    def spin(cond, timeout=40):
        t0 = time.time()
        while not cond():
            app.processEvents()
            time.sleep(0.01)
            if time.time() - t0 > timeout:
                raise SystemExit("TIMEOUT waiting for the window")
        app.processEvents()

    def idle():
        spin(lambda: win.worker is None)

    def snap(name):
        app.processEvents()
        win.grab().save(os.path.join(outdir, name + ".png"))
        print("saved", name)

    def page(i):
        win.pages.setCurrentIndex(i)
        win.nav_buttons[i].setChecked(True)

    # 1. nothing installed
    win.refresh()
    idle()
    assert win.st["state"] == "not_installed", win.st["state"]
    assert win.btn_main.text() == "Установить" and win.btn_main.isEnabled()
    snap("01_not_installed")

    # 2. install: catch it half way, pause, resume
    win.btn_main.click()
    spin(lambda: win.total > 0 and win.done_bytes > win.total * 0.45)
    assert win.btn_pause.isVisible() and win.btn_cancel.isVisible() and not win.btn_main.isEnabled()
    snap("02_downloading")
    win.btn_pause.click()
    spin(lambda: win.btn_pause.text() == "Продолжить")
    frozen_at = win.done_bytes
    t0 = time.time()
    while time.time() - t0 < 1.0:
        app.processEvents()
        time.sleep(0.02)
    assert win.done_bytes - frozen_at <= 256 * 1024, "the download went on during the pause"
    snap("03_paused")
    win.btn_pause.click()
    idle()
    assert win.st["state"] == "ok", win.st["state"]
    assert core.read_installed(game)["release"] == "v0.11.0-alpha"
    snap("04_ok")

    # 3. a second release appears: update offered, nothing downloads by itself
    make_pack(pack, dll=os.urandom(9 * 1024 * 1024))
    publish.build_release(pack, tree, "v0.12.0-alpha", KORD, notes="Лифты и двери синхронизированы.")
    win.refresh()
    idle()
    assert win.st["state"] == "update", win.st["state"]
    assert core.read_installed(game)["release"] == "v0.11.0-alpha"
    snap("05_update")
    page(1)
    snap("06_versions")
    page(2)
    snap("07_settings")
    page(3)
    snap("07b_about")
    wraps = win.pages.widget(3).findChildren(ui.WrapLabel)  # COOP: the wrapped note on the About page must show all its lines (it was clipped on a laptop in 1.0.0)
    assert wraps and all(l.heightForWidth(l.width()) <= l.height() for l in wraps), "About page text is clipped"
    page(0)
    assert ("Неофициальный" in win.home_title_text) and isinstance(win.home_title, ui.Banner) and win.btn_thread.isEnabled() and ui.THREAD_URL.startswith("https://ap-pro.ru/")

    # 4. cancel in the middle of an update: the game keeps the old files
    before = {r: open(os.path.join(game, *r.split("/")), "rb").read() for r in ("bin/xrGame.dll",)}
    win.btn_main.click()
    spin(lambda: win.total > 0 and win.done_bytes > win.total * 0.3)
    win.btn_cancel.click()
    idle()
    assert "Отменено" in win.err.text(), win.err.text()
    assert core.read_installed(game)["release"] == "v0.11.0-alpha"
    assert before["bin/xrGame.dll"] == open(os.path.join(game, "bin", "xrGame.dll"), "rb").read()
    snap("08_cancelled")

    # 5. the game was updated by Kord's launcher to a version the co-op does not support
    w(os.path.join(game, ".launcher", "installed-state.json"), json.dumps({"version": "2026.12.20-dev.150"}).encode())
    win.refresh()
    idle()
    assert win.st["state"] == "mismatch" and win.st["mismatch"][0] == "newer", win.st["state"]
    assert not win.btn_main.isEnabled()
    snap("09_mismatch_newer")
    w(os.path.join(game, ".launcher", "installed-state.json"), json.dumps({"version": "2026.11.20-dev.139"}).encode())
    win.refresh()
    idle()
    assert win.st["mismatch"][0] == "older"
    snap("10_mismatch_older")
    w(os.path.join(game, ".launcher", "installed-state.json"), json.dumps({"version": KORD}).encode())

    # 6. take the update, then damaged files -> "repair" state, and repair fixes them
    win.refresh()
    idle()
    win.btn_main.click()
    idle()
    assert win.st["state"] == "ok" and core.read_installed(game)["release"] == "v0.12.0-alpha", win.st["state"]
    w(os.path.join(game, "gamedata", "scripts", "coop_net.script"), b"reverted by something")
    win.refresh()
    idle()
    assert win.st["state"] == "repair", win.st["state"]
    snap("11_repair")
    win.btn_main.click()
    idle()
    assert win.st["state"] == "ok", win.st["state"]
    assert open(os.path.join(game, "gamedata", "scripts", "coop_net.script"), "rb").read() == b"line1\r\nline2\r\n"

    # 7. no connection
    win.source = core.Source(["http://127.0.0.1:9/"], retries=1, timeout=1)
    win.refresh()
    idle()
    assert win.st["state"] == "offline"
    snap("12_offline")

    # 8. the banner of an updater update (just looks: the real swap works only in the built exe)
    win.source = core.Source([base], retries=1, timeout=3)
    win.refresh()
    idle()
    win.st["updater"] = {"version": "1.1.0", "name": "CoopUpdater.exe", "size": 40 << 20, "sha256": "0" * 64}
    win.render()
    snap("13_updater_banner")

    srv.shutdown()
    shutil.rmtree(d, ignore_errors=True)
    print("ALL UI CHECKS PASSED")


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "ui_out")
