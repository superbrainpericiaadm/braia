@echo off
rem Motor simulado no Windows: BRAIA_MOTOR_BIN aponta para este arquivo (ver motor-simulado.py).
rem PYTHON_DO_TESTE permite escolher o interpretador; sem ela, usa o "python" do PATH.
if "%PYTHON_DO_TESTE%"=="" (python "%~dp0motor-simulado.py" %*) else ("%PYTHON_DO_TESTE%" "%~dp0motor-simulado.py" %*)
