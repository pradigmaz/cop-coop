"""Entry point of the updater window.
From source:  py -3.13 coop_updater.py [--game <game folder>]      (PySide6 needed)
Exe for players: build_updater.bat (the exe finds the game folder it lies in)."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from coopupd.ui import run  # noqa: E402

if __name__ == "__main__":
    sys.exit(run())
