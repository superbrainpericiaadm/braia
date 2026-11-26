"""Windows Service sem dependencias: conversa com o Gerenciador de Servicos (SCM) por ctypes.

O SCM exige que o processo de um servico se apresente e responda a comandos (parar, desligar).
Um programa comum iniciado como servico e encerrado apos 30 s (erro 1053). Este modulo faz essa
conversa e entrega a quem chama um evento "parar".
"""
from __future__ import annotations

import ctypes
import threading
from ctypes import wintypes

SERVICE_WIN32_OWN_PROCESS = 0x10
SERVICE_STOPPED, SERVICE_START_PENDING, SERVICE_STOP_PENDING, SERVICE_RUNNING = 1, 2, 3, 4
SERVICE_ACCEPT_STOP, SERVICE_ACCEPT_SHUTDOWN = 0x1, 0x4
SERVICE_CONTROL_STOP, SERVICE_CONTROL_INTERROGATE, SERVICE_CONTROL_SHUTDOWN = 1, 4, 5
ERROR_FAILED_SERVICE_CONTROLLER_CONNECT = 1063
ERROR_SERVICE_SPECIFIC_ERROR = 1066
NO_ERROR = 0


class NaoIniciadoPeloSCM(Exception):
    """O processo nao foi iniciado pelo Gerenciador de Servicos (rodando num console)."""


class _Status(ctypes.Structure):
    _fields_ = [("dwServiceType", wintypes.DWORD), ("dwCurrentState", wintypes.DWORD),
                ("dwControlsAccepted", wintypes.DWORD), ("dwWin32ExitCode", wintypes.DWORD),
                ("dwServiceSpecificExitCode", wintypes.DWORD), ("dwCheckPoint", wintypes.DWORD),
                ("dwWaitHint", wintypes.DWORD)]


_PRINCIPAL = ctypes.WINFUNCTYPE(None, wintypes.DWORD, ctypes.POINTER(wintypes.LPWSTR))
_CONTROLE = ctypes.WINFUNCTYPE(wintypes.DWORD, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID, wintypes.LPVOID)


class _Entrada(ctypes.Structure):
    _fields_ = [("lpServiceName", wintypes.LPWSTR), ("lpServiceProc", _PRINCIPAL)]


def rodar_como_servico(nome: str, principal) -> None:
    """Apresenta o processo ao SCM e roda `principal(parar_evento) -> codigo` como o servico.

    Bloqueia ate o servico parar. Levanta NaoIniciadoPeloSCM se o processo nao veio do SCM.
    """
    advapi = ctypes.WinDLL("advapi32", use_last_error=True)
    advapi.RegisterServiceCtrlHandlerExW.restype = wintypes.HANDLE
    advapi.RegisterServiceCtrlHandlerExW.argtypes = [wintypes.LPCWSTR, _CONTROLE, wintypes.LPVOID]
    advapi.SetServiceStatus.argtypes = [wintypes.HANDLE, ctypes.POINTER(_Status)]
    advapi.StartServiceCtrlDispatcherW.argtypes = [ctypes.POINTER(_Entrada)]

    parar = threading.Event()
    estado = {"alca": None, "ponto": 0}

    def informar(situacao: int, codigo_win32: int = NO_ERROR, codigo_proprio: int = 0, espera_ms: int = 0) -> None:
        if not estado["alca"]:
            return
        st = _Status()
        st.dwServiceType = SERVICE_WIN32_OWN_PROCESS
        st.dwCurrentState = situacao
        st.dwControlsAccepted = (SERVICE_ACCEPT_STOP | SERVICE_ACCEPT_SHUTDOWN) if situacao == SERVICE_RUNNING else 0
        st.dwWin32ExitCode = codigo_win32
        st.dwServiceSpecificExitCode = codigo_proprio
        if situacao in (SERVICE_START_PENDING, SERVICE_STOP_PENDING):
            estado["ponto"] += 1
            st.dwCheckPoint = estado["ponto"]
        st.dwWaitHint = espera_ms
        advapi.SetServiceStatus(estado["alca"], ctypes.byref(st))

    @_CONTROLE
    def ao_controle(controle, _tipo, _dados, _contexto):
        if controle in (SERVICE_CONTROL_STOP, SERVICE_CONTROL_SHUTDOWN):
            informar(SERVICE_STOP_PENDING, espera_ms=90000)
            parar.set()
        return NO_ERROR

    @_PRINCIPAL
    def ao_iniciar(_argc, _argv):
        estado["alca"] = advapi.RegisterServiceCtrlHandlerExW(nome, ao_controle, None)
        if not estado["alca"]:
            return
        # O servico e declarado "em execucao" de imediato: a partida do servidor (e, na primeira
        # vez, a instalacao do motor) pode levar minutos, mais que o SCM espera por uma partida.
        informar(SERVICE_RUNNING)
        codigo = 1
        try:
            codigo = int(principal(parar) or 0)
        except BaseException:
            codigo = 1
        if codigo == 0:
            informar(SERVICE_STOPPED)
        else:
            # Codigo diferente de zero: o SCM aplica as acoes de falha (reiniciar o servico).
            informar(SERVICE_STOPPED, ERROR_SERVICE_SPECIFIC_ERROR, codigo)

    tabela = (_Entrada * 2)()
    tabela[0].lpServiceName = nome
    tabela[0].lpServiceProc = ao_iniciar
    tabela[1].lpServiceName = None
    tabela[1].lpServiceProc = _PRINCIPAL()
    if not advapi.StartServiceCtrlDispatcherW(tabela):
        erro = ctypes.get_last_error()
        if erro == ERROR_FAILED_SERVICE_CONTROLLER_CONNECT:
            raise NaoIniciadoPeloSCM()
        raise OSError(erro, "StartServiceCtrlDispatcherW falhou")
