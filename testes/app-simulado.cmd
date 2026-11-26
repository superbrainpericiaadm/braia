@echo off
rem Aplicativo de mesa simulado no Windows: BRAIA_APP_EXE aponta para este arquivo (ver app-simulado.py).
if "%PYTHON_DO_TESTE%"=="" (python "%~dp0app-simulado.py" %*) else ("%PYTHON_DO_TESTE%" "%~dp0app-simulado.py" %*)
