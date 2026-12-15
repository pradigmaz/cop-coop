@echo off
rem COOP: builds CoopUpdater.exe on the developer PC (Python 3.13 + PySide6 + PyInstaller in a private .venv). Players never need Python.
setlocal
cd /d "%~dp0"
py -3.13 --version >nul 2>&1
if errorlevel 1 (
  echo Python 3.13 not found. Install it with:  py install 3.13
  exit /b 1
)
if not exist .venv\Scripts\python.exe (
  py -3.13 -m venv .venv
  if errorlevel 1 exit /b 1
)
.venv\Scripts\python.exe -m pip install --upgrade pip
if errorlevel 1 exit /b 1
.venv\Scripts\python.exe -m pip install PySide6-Essentials pyinstaller
if errorlevel 1 exit /b 1
.venv\Scripts\python.exe -m PyInstaller --noconfirm --clean --onefile --windowed --icon coop_updater.ico --add-data "coopupd\assets;coopupd\assets" --name CoopUpdater coop_updater.py
if errorlevel 1 exit /b 1
echo.
echo DONE: %~dp0dist\CoopUpdater.exe
for %%F in (dist\CoopUpdater.exe) do echo size: %%~zF bytes
endlocal
