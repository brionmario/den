@echo off
rem Double-click to share a folder with Den. Asks for the folder the first time.
setlocal
cd /d "%~dp0"
set "PY=python"
python -c "import sys; sys.exit(sys.version_info < (3, 9))" >nul 2>&1 || set "PY=py -3"
%PY% -c "import sys; sys.exit(sys.version_info < (3, 9))" >nul 2>&1 || (
  echo Python 3.9 or later is needed. Get it from https://www.python.org/downloads/, then open this again.
  pause
  exit /b 1
)
%PY% den_server.py %* || pause
