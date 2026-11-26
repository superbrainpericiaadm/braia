"""Supervisor: mantem o servidor da Braia (e o agendador) enquanto ESTE processo viver.

E o mesmo codigo nos dois modos. No modo local ele roda em primeiro plano no terminal; no modo
vps ele e o processo que o gerenciador de servicos do sistema inicia e reinicia. Quando este
processo termina, por qualquer motivo, o servidor e o agendador terminam junto.
"""
from __future__ import annotations

import json
import os
import signal
import subprocess
import threading
import time
from pathlib import Path

from . import motor
from .nucleo import (COMANDO, CONGELADO, SAIDA_FALHA_INICIO, SAIDA_INTERROMPIDO, SAIDA_JA_EM_EXECUCAO, SAIDA_OK, SAIDA_PORTA_OCUPADA,
                     SAIDA_SEM_RESPOSTA, SAIDA_SERVIDOR_CAIU, SISTEMA, VERSAO, Ambiente, ErroBraia, Trava, eco,
                     garantir_token, gravar_atomico, ler_execucao, ler_token, linha_de_comando, mascarar, pid_vivo,
                     porta_em_uso, sonda)

ESPERA_INICIO = int(os.environ.get("BRAIA_ESPERA_INICIO", "300"))     # segundos ate o servidor responder
INTERVALO_SONDA = 60                                                    # vigia: uma sonda por minuto
FALHAS_PARA_REINICIAR = 3


class Registro:
    """Registro em arquivo, com troca por tamanho e credenciais mascaradas."""

    LIMITE = 5 * 1024 * 1024
    GUARDAR = 3

    def __init__(self, arquivo: Path, na_tela: bool = False):
        self.arquivo = arquivo
        self.na_tela = na_tela
        self._trava = threading.Lock()
        arquivo.parent.mkdir(parents=True, exist_ok=True)

    def escrever(self, origem: str, linha: str) -> None:
        texto = mascarar(linha.rstrip())
        if not texto:
            return
        carimbo = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
        with self._trava:
            try:
                if self.arquivo.exists() and self.arquivo.stat().st_size > self.LIMITE:
                    for i in range(self.GUARDAR - 1, 0, -1):
                        antigo = self.arquivo.with_name(f"{self.arquivo.name}.{i}")
                        if antigo.exists():
                            os.replace(antigo, self.arquivo.with_name(f"{self.arquivo.name}.{i + 1}"))
                    os.replace(self.arquivo, self.arquivo.with_name(self.arquivo.name + ".1"))
                with open(self.arquivo, "a", encoding="utf-8", errors="replace") as f:
                    f.write(f"{carimbo} [{origem}] {texto}\n")
            except OSError:
                pass
            if self.na_tela:
                eco(f"  [{origem}] {texto}")

    def cauda(self, n: int = 15) -> str:
        try:
            with open(self.arquivo, encoding="utf-8", errors="replace") as f:
                return "".join("    " + linha for linha in f.readlines()[-n:]).rstrip()
        except OSError:
            return "    (sem registro)"


def _job_matar_ao_fechar():
    """Windows: poe este processo num Job que encerra TODOS os processos dele quando o ultimo
    identificador fecha. Assim, se o `braia` for encerrado de qualquer forma (Ctrl+C, janela
    fechada, Gerenciador de Tarefas), o servidor e o agendador nao ficam orfaos."""
    import ctypes
    from ctypes import wintypes

    k32 = ctypes.WinDLL("kernel32", use_last_error=True)

    class Contadores(ctypes.Structure):
        _fields_ = [(n, ctypes.c_ulonglong) for n in ("a", "b", "c", "d", "e", "f")]

    class Basico(ctypes.Structure):
        _fields_ = [("PerProcessUserTimeLimit", ctypes.c_longlong), ("PerJobUserTimeLimit", ctypes.c_longlong),
                    ("LimitFlags", wintypes.DWORD), ("MinimumWorkingSetSize", ctypes.c_size_t),
                    ("MaximumWorkingSetSize", ctypes.c_size_t), ("ActiveProcessLimit", wintypes.DWORD),
                    ("Affinity", ctypes.c_size_t), ("PriorityClass", wintypes.DWORD), ("SchedulingClass", wintypes.DWORD)]

    class Estendido(ctypes.Structure):
        _fields_ = [("BasicLimitInformation", Basico), ("IoInfo", Contadores), ("ProcessMemoryLimit", ctypes.c_size_t),
                    ("JobMemoryLimit", ctypes.c_size_t), ("PeakProcessMemoryUsed", ctypes.c_size_t),
                    ("PeakJobMemoryUsed", ctypes.c_size_t)]

    k32.CreateJobObjectW.restype = wintypes.HANDLE
    k32.CreateJobObjectW.argtypes = [wintypes.LPVOID, wintypes.LPCWSTR]
    k32.SetInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int, wintypes.LPVOID, wintypes.DWORD]
    k32.GetCurrentProcess.restype = wintypes.HANDLE
    k32.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
    job = k32.CreateJobObjectW(None, None)
    if not job:
        return None
    info = Estendido()
    info.BasicLimitInformation.LimitFlags = 0x2000          # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
    if not k32.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info)):
        return None
    if not k32.AssignProcessToJobObject(job, k32.GetCurrentProcess()):
        return None
    return job          # mantido aberto ate o processo terminar


_libc = None


def _morrer_com_o_pai() -> None:
    """Linux: o filho recebe SIGTERM se o supervisor morrer de repente (ate com `kill -9`)."""
    try:
        _libc.prctl(1, signal.SIGTERM, 0, 0, 0)     # PR_SET_PDEATHSIG
    except Exception:
        pass


def encerrar_sobras(amb: Ambiente, anotar=None, do_supervisor: int | None = None) -> int:
    """Encerra o servidor e o agendador que sobraram de uma sessao cujo supervisor morreu de repente.

    So os processos anotados no arquivo de estado desta instalacao E cuja linha de comando e a do
    motor desta instalacao (depois de uma queda, um PID guardado pode ja ser de outro programa).
    Com `do_supervisor`, so age se o arquivo de estado ainda for o da sessao daquele supervisor.
    Devolve quantos processos encerrou."""
    if SISTEMA == "windows":
        return 0        # no Windows o Job encerra os filhos junto com o supervisor
    dados = ler_execucao(amb)
    if do_supervisor is not None and int(dados.get("pid") or 0) != do_supervisor:
        return 0
    if not dados.get("filhos"):
        return 0        # sessao encerrada normalmente (ou nunca iniciada): nao ha o que procurar
    marcas = [str(amb.rt)]
    if motor.motor_alternativo():
        marcas.append(str(motor.motor_alternativo()))
    encerrados = 0
    for nome, pid in (dados.get("filhos") or {}).items():
        try:
            pid = int(pid)
        except (TypeError, ValueError):
            continue
        if pid_vivo(pid) and any(m in linha_de_comando(pid) for m in marcas):
            if anotar:
                anotar(f"encerrando {nome} que sobrou de uma execucao anterior (PID {pid})")
            encerrados += 1
            for sinal in (signal.SIGTERM, signal.SIGKILL):
                try:
                    os.killpg(pid, sinal)
                except OSError:
                    break
                for _ in range(20):
                    if not pid_vivo(pid):
                        break
                    time.sleep(0.25)
    return encerrados


def lancar_sentinela(amb: Ambiente):
    """macOS nao avisa um filho da morte do pai (no Linux ha PR_SET_PDEATHSIG; no Windows, o Job).
    Um processo pequeno fica lendo um canal cuja ponta de escrita so este supervisor segura: quando
    o supervisor termina de qualquer forma (ate com `kill -9`), o canal fecha e a sentinela encerra
    o servidor e o agendador que tiverem sobrado. Devolve o processo, ou None se nao deu para iniciar."""
    from .cliente import env_proprio, proprio

    try:
        return subprocess.Popen(proprio("sentinela", amb.modo, str(os.getpid())), stdin=subprocess.PIPE,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True,
                                close_fds=True, env=env_proprio())
    except OSError:
        return None


def sentinela(amb: Ambiente, supervisor: int) -> int:
    """Corpo da sentinela (ver lancar_sentinela): espera o fim do canal e encerra as sobras daquela sessao.
    Num encerramento normal o supervisor ja parou os filhos e apagou o arquivo de estado: nada a fazer."""
    try:
        while os.read(0, 4096):
            pass
    except OSError:
        pass
    time.sleep(0.5)
    encerrar_sobras(amb, do_supervisor=supervisor)
    return 0


class Supervisor:
    def __init__(self, amb: Ambiente, porta: int, agendador: bool = True, enxuto: bool = False, detalhado: bool = False,
                 parar_evento: threading.Event | None = None, ao_pronto=None, ao_iniciar_espera=None):
        self.amb = amb
        self.porta = porta
        self.agendador = agendador
        self.enxuto = enxuto
        self.ao_pronto = ao_pronto
        self.ao_iniciar_espera = ao_iniciar_espera
        self._parar = parar_evento or threading.Event()
        self._motivo = "pedido"
        self.filhos: dict[str, subprocess.Popen] = {}
        self.registro = Registro(amb.registros / "servidor.log", na_tela=detalhado)
        self.inicio = ""
        self._job = None
        self._sentinela = None
        self._pai = os.getppid()

    # ------------------------------------------------------------------ ciclo de vida
    def executar(self) -> int:
        amb = self.amb
        for pasta in (amb.base, amb.conf, amb.registros, amb.estado, amb.travas):
            pasta.mkdir(parents=True, exist_ok=True)
        if amb.modo == "local" and os.name != "nt":
            for pasta in (amb.base, amb.conf):
                try:
                    os.chmod(pasta, 0o700)
                except OSError:
                    pass
        guarda = None
        trava = Trava(amb.trava_arq)
        if not trava.adquirir():
            pid = ler_execucao(amb).get("pid", "?")
            raise ErroBraia(f"a Braia ja esta em execucao neste modo (PID {pid}); para encerrar: {COMANDO} parar",
                            SAIDA_JA_EM_EXECUCAO)
        try:
            self._sinais()
            if SISTEMA == "windows":
                self._job = _job_matar_ao_fechar()
            elif SISTEMA == "macos":
                self._sentinela = lancar_sentinela(amb)
            # Pedido de parada que sobrou de uma sessao anterior: sai antes de qualquer espera, para que um
            # `braia parar` dado durante esta partida nao seja apagado por engano (ele tambem refaz o pedido).
            try:
                amb.parar_arq.unlink()
            except OSError:
                pass
            self._limpar_orfaos()
            self._anotar_queda_anterior()
            # O estado de uma sessao que caiu ja foi usado acima; daqui em diante o arquivo so existe
            # quando esta sessao o gravou, e o PID que ele guarda e sempre o de uma Braia viva.
            try:
                amb.exec_arq.unlink()
            except OSError:
                pass
            if not motor.instalado(amb):
                motor.requisitos(amb)
                motor.instalar(amb, self.enxuto, cancelado=lambda: self._parar.is_set() or self._pai_sumiu()
                               or amb.parar_arq.exists())
            if garantir_token(amb):
                eco("  credencial de acesso gerada nesta maquina (arquivo so do dono; nao exibida)")
            # Daqui ate o fim da sessao o motor esta em uso; no Windows ele registra a propria pasta no
            # PATH do usuario na partida. A guarda a retira (motor.GuardaDoPath).
            guarda = motor.GuardaDoPath(amb, ao_retirar=lambda: self.registro.escrever(
                "braia", "o motor registrou a propria pasta no PATH do usuario; a entrada foi retirada"))
            guarda.__enter__()
            motor.provisionar_padrao(amb)
            if self._parar.is_set():
                return self._codigo_de_parada()
            if porta_em_uso(self.porta):
                raise ErroBraia(f"a porta {self.porta} ja esta em uso por outro programa; escolha outra com --porta N",
                                SAIDA_PORTA_OCUPADA)
            self.inicio = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())
            self.registro.escrever("braia", f"iniciando (versao {VERSAO}, modo {amb.modo}, porta {self.porta})")
            self._lancar("servidor", ["serve", "--host", "127.0.0.1", "--port", str(self.porta)], com_token=True)
            self._gravar_estado()
            if self.ao_iniciar_espera:
                self.ao_iniciar_espera(self)
            pronto = self._esperar_resposta()
            if pronto is None:
                return self._codigo_de_parada()
            if not pronto:
                servidor = self.filhos["servidor"]
                causa = (f"o servidor encerrou durante a partida (codigo {servidor.returncode})" if servidor.poll() is not None
                         else f"o servidor nao respondeu em {ESPERA_INICIO} s")
                raise ErroBraia(f"{causa}; ultimas linhas de {self.registro.arquivo}:\n{self.registro.cauda(8)}",
                                SAIDA_FALHA_INICIO)
            if self.agendador:
                self._lancar_agendador()
            self._gravar_estado()
            self.registro.escrever("braia", "servidor respondendo")
            try:        # marca duravel da ultima partida bem-sucedida (o instalador a consulta)
                gravar_atomico(amb.estado / "ultima-partida.json",
                               json.dumps({"versao": VERSAO, "modo": amb.modo, "porta": self.porta, "quando": self.inicio}) + "\n")
            except OSError:
                pass
            if self.ao_pronto:
                self.ao_pronto(self)
            return self._vigiar()
        finally:
            self._parar_tudo()
            if guarda is not None:
                guarda.__exit__(None, None, None)
            for arquivo in (amb.exec_arq, amb.parar_arq):
                try:
                    arquivo.unlink()
                except OSError:
                    pass
            if self._sentinela is not None:         # canal fechado com o estado ja apagado: a sentinela so sai
                try:
                    self._sentinela.stdin.close()
                except OSError:
                    pass
            trava.soltar()

    def _anotar_queda_anterior(self) -> None:
        """Uma sessao que encerra normalmente apaga o proprio arquivo de estado. Se ele sobrou, a sessao
        anterior foi interrompida (queda, encerramento forcado, falta de energia ou desligamento com a
        Braia aberta). Fica anotado para `braia estado` e `braia recuperacao`; quando a anterior
        encerrou normalmente, a anotacao antiga sai."""
        marca = self.amb.estado / "ultima-queda.json"
        anterior = ler_execucao(self.amb)
        try:
            if anterior.get("pid"):
                dados = {"detectadaEm": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
                         "sessaoIniciadaEm": anterior.get("inicio", ""), "versao": anterior.get("versao", ""),
                         "porta": anterior.get("porta"), "modo": anterior.get("modo", self.amb.modo)}
                gravar_atomico(marca, json.dumps(dados) + "\n")
                self.registro.escrever("braia", "a sessao anterior (iniciada em " + (dados["sessaoIniciadaEm"] or "?")
                                       + ") nao encerrou normalmente; o que estava em andamento segue a politica do motor")
            else:
                marca.unlink()
        except OSError:
            pass

    def _pai_sumiu(self) -> bool:
        """O executavel de arquivo unico roda em dois processos: o de fora (que a pessoa ve) e este.
        Se o de fora for encerrado a forca, este ficaria orfao e a sessao continuaria. Encerra junto."""
        if not CONGELADO:
            return False
        if SISTEMA == "windows":
            return not pid_vivo(self._pai)
        return os.getppid() != self._pai

    def _codigo_de_parada(self) -> int:
        return SAIDA_INTERROMPIDO if self._motivo == "interrompido" else SAIDA_OK

    def _sinais(self) -> None:
        def tratar(numero, _quadro):
            self._motivo = "interrompido" if numero == signal.SIGINT else "pedido"
            self._parar.set()

        for nome in ("SIGINT", "SIGTERM", "SIGHUP", "SIGBREAK"):
            numero = getattr(signal, nome, None)
            if numero is None:
                continue
            try:
                signal.signal(numero, tratar)
            except (ValueError, OSError):
                pass        # fora da thread principal (servico do Windows): a parada chega por parar_evento

    # ------------------------------------------------------------------ processos filhos
    def _lancar(self, nome: str, args: list[str], com_token: bool) -> None:
        global _libc
        cmd = motor.comando(self.amb, *args)
        opcoes: dict = dict(stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            env=motor.env_motor(self.amb, com_token=com_token), cwd=str(self.amb.base))
        if SISTEMA == "windows":
            opcoes["creationflags"] = subprocess.CREATE_NEW_PROCESS_GROUP
        else:
            opcoes["start_new_session"] = True          # grupo proprio: o Ctrl+C do terminal chega so ao supervisor
            if SISTEMA == "linux":
                if _libc is None:
                    import ctypes

                    _libc = ctypes.CDLL(None, use_errno=True)
                opcoes["preexec_fn"] = _morrer_com_o_pai
        try:
            proc = subprocess.Popen(cmd, **opcoes)
        except OSError as e:
            raise ErroBraia(f"nao foi possivel iniciar o {nome}: {e}", SAIDA_FALHA_INICIO)
        self.filhos[nome] = proc
        threading.Thread(target=self._bombear, args=(nome, proc), daemon=True).start()

    def _bombear(self, nome: str, proc: subprocess.Popen) -> None:
        assert proc.stdout is not None
        for bruto in iter(proc.stdout.readline, b""):
            self.registro.escrever(nome, bruto.decode("utf-8", "replace"))

    def _lancar_agendador(self) -> None:
        # "--external-supervisor": o motor sabe que quem o reinicia somos nos (nao tenta se reinstalar).
        try:
            self._lancar("agendador", ["gateway", "run", "--external-supervisor"], com_token=False)
        except ErroBraia as e:
            self.registro.escrever("braia", f"agendador nao iniciado: {e}")

    def _esperar_resposta(self) -> bool | None:
        """True: respondeu. False: nao respondeu no prazo ou caiu. None: pediram para parar."""
        fim = time.monotonic() + ESPERA_INICIO
        servidor = self.filhos["servidor"]
        while time.monotonic() < fim:
            if self._parar.is_set() or self.amb.parar_arq.exists() or self._pai_sumiu():
                return None
            if servidor.poll() is not None:
                self.registro.escrever("braia", f"o servidor encerrou durante a partida (codigo {servidor.returncode})")
                return False
            if sonda(self.porta, ler_token(self.amb), limite=4)[0] == 200:
                return True
            self._parar.wait(1.5)
        return False

    def _vigiar(self) -> int:
        falhas = 0
        proxima_sonda = time.monotonic() + INTERVALO_SONDA
        volta_agendador = 0.0
        espera_agendador = 5.0
        while True:
            if self._parar.wait(1.0):
                break
            if self.amb.parar_arq.exists():
                self._motivo = "pedido"
                break
            if self._pai_sumiu():
                self._motivo = "pedido"
                self.registro.escrever("braia", "o processo que iniciou a Braia foi encerrado; encerrando junto")
                break
            servidor = self.filhos["servidor"]
            if servidor.poll() is not None:
                self.registro.escrever("braia", f"o servidor encerrou sozinho (codigo {servidor.returncode})")
                eco(f"  o servidor encerrou sozinho (codigo {servidor.returncode}); veja {self.registro.arquivo}")
                return SAIDA_SERVIDOR_CAIU
            agendador = self.filhos.get("agendador")
            agora = time.monotonic()
            if agendador is not None and agendador.poll() is not None:
                codigo = agendador.returncode
                self.filhos.pop("agendador", None)
                if codigo == 78:        # o proprio motor diz: nao adianta reiniciar (configuracao)
                    self.registro.escrever("braia", "agendador encerrou com codigo 78 (configuracao); nao sera reiniciado")
                else:
                    self.registro.escrever("braia", f"agendador encerrou (codigo {codigo}); nova partida em {int(espera_agendador)} s")
                    volta_agendador = agora + espera_agendador
                    espera_agendador = min(espera_agendador * 2, 120.0)
                self._gravar_estado()
            elif agendador is None and volta_agendador and agora >= volta_agendador:
                volta_agendador = 0.0
                self._lancar_agendador()
                self._gravar_estado()
            if agora >= proxima_sonda:
                proxima_sonda = agora + INTERVALO_SONDA
                if sonda(self.porta, ler_token(self.amb))[0] == 200:
                    falhas = 0
                    espera_agendador = 5.0
                else:
                    falhas += 1
                    self.registro.escrever("braia", f"servidor sem resposta ({falhas} de {FALHAS_PARA_REINICIAR})")
                    if falhas >= FALHAS_PARA_REINICIAR:
                        eco(f"  o servidor parou de responder; veja {self.registro.arquivo}")
                        return SAIDA_SEM_RESPOSTA
        return self._codigo_de_parada()

    def _parar_filho(self, nome: str, espera: float) -> None:
        proc = self.filhos.get(nome)
        if proc is None:
            return
        if proc.poll() is None:
            try:
                if SISTEMA == "windows":
                    proc.send_signal(signal.CTRL_BREAK_EVENT)
                else:
                    os.killpg(proc.pid, signal.SIGTERM)
            except (OSError, ValueError):
                pass
            try:
                proc.wait(espera)
            except subprocess.TimeoutExpired:
                self.registro.escrever("braia", f"{nome} nao encerrou em {int(espera)} s; encerrando a forca")
        if SISTEMA == "windows":
            if proc.poll() is None:
                subprocess.run(["taskkill.exe", "/PID", str(proc.pid), "/T", "/F"], stdout=subprocess.DEVNULL,
                               stderr=subprocess.DEVNULL, check=False)
        else:
            try:                        # o que tiver sobrado do grupo de processos do filho
                os.killpg(proc.pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError, OSError):
                pass
        try:
            proc.wait(10)
        except subprocess.TimeoutExpired:
            pass

    def _parar_tudo(self) -> None:
        if not self.filhos:
            return
        self.registro.escrever("braia", "encerrando")
        self._parar_filho("agendador", 30)
        self._parar_filho("servidor", 20)
        self.filhos.clear()

    def _limpar_orfaos(self) -> None:
        """Sobras de uma execucao que morreu de repente (a trava estava livre, entao nao ha outra viva)."""
        encerrar_sobras(self.amb, anotar=lambda texto: self.registro.escrever("braia", texto))

    def _gravar_estado(self) -> None:
        dados = {"pid": os.getpid(), "modo": self.amb.modo, "porta": self.porta, "versao": VERSAO, "inicio": self.inicio,
                 "filhos": {nome: p.pid for nome, p in self.filhos.items() if p.poll() is None}}
        try:
            gravar_atomico(self.amb.exec_arq, json.dumps(dados) + "\n")
        except OSError:
            pass
