@echo off
setlocal
cd /d "%~dp0"
rem Check the interpreter itself, not just the launcher shim.
py -3 -c "import sys; sys.exit(sys.version_info < (3, 8))" >nul 2>nul
if not errorlevel 1 goto pybuild
python -c "import sys; sys.exit(sys.version_info < (3, 8))" >nul 2>nul
if not errorlevel 1 goto pythonbuild
echo ERROR: Python 3.8 or newer not found. No build attempted.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0TOOLS\MAKEFAIL.PS1"
exit /b 1
:pybuild
py -3 -u TOOLS\MAKELOG.PY %*
exit /b %errorlevel%
:pythonbuild
python -u TOOLS\MAKELOG.PY %*
exit /b %errorlevel%
