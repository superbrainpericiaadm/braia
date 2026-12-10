#!/bin/sh
python3 /encaminhador.py 0.0.0.0 "${BRAIA_ENCAMINHAR_PORTA:-9119}" "${HERMES_DASHBOARD_PORT:-9120}" &
exec python3 /servidor.py
