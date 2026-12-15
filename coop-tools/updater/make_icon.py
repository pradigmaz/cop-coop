"""Writes coop_updater.ico (the file build_updater.bat gives to PyInstaller). Needs PySide6; run only when the drawing in coopupd/icon.py changes.
  py -3.13 make_icon.py [A|B]     (the look is chosen in coopupd/icon.py: LOOK)"""
import os
import sys

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from coopupd import icon  # noqa: E402

out = os.path.join(os.path.dirname(os.path.abspath(__file__)), "coop_updater.ico")
icon.write_ico(out, sys.argv[1] if len(sys.argv) > 1 else None)
print("written:", out, os.path.getsize(out), "bytes")
