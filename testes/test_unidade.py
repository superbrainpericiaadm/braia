#!/usr/bin/env python3
"""Testes de unidade do `braia` (sem rede, sem motor, sem elevacao).

    python -m unittest discover -s testes -p "test_*.py" -v

Cobrem o que a bancada do instalador nao enxerga de fora: a leitura da linha de comando (o
defeito de 26/11/2026, em que `servico instalar --porta N` ignorava a porta), a mascara de
credenciais, a mescla de configuracao em reinstalacoes e a prova de que quem responde na
porta e o nosso servidor.
"""
import json
import os
import socket
import stat
import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from braia_cli import __main__ as cli  # noqa: E402
from braia_cli import nucleo, servico  # noqa: E402


class LinhaDeComando(unittest.TestCase):
    def analisar(self, *args):
        return cli._analisador().parse_args(list(args))

    def test_servico_instalar_le_todas_as_opcoes(self):
        a = self.analisar("servico", "instalar", "--porta", "59262", "--enxuto", "--sem-agendador",
                          "--permitir-usuario", "ana", "--permitir-usuario", "bia", "--usuario", "caio")
        self.assertEqual(a.acao, "instalar")
        self.assertEqual(a.porta, 59262)
        self.assertTrue(a.enxuto)
        self.assertTrue(a.sem_agendador)
        self.assertEqual(a.permitir_usuario, ["ana", "bia"])
        self.assertEqual(a.usuario, "caio")
        self.assertEqual(a.resto, [])

    def test_servico_opcoes_antes_da_acao(self):
        a = self.analisar("servico", "--porta", "59262", "instalar")
        self.assertEqual((a.acao, a.porta), ("instalar", 59262))

    def test_servico_desinstalar(self):
        a = self.analisar("servico", "desinstalar", "--apagar-dados", "--confirmo")
        self.assertTrue(a.apagar_dados and a.confirmo)

    def test_servico_estado_json_e_registros(self):
        self.assertTrue(self.analisar("servico", "estado", "--json").json)
        self.assertEqual(self.analisar("servico", "registros", "200").resto, ["200"])

    def test_servico_configurar_repassa_argumentos(self):
        self.assertEqual(self.analisar("servico", "configurar", "auth", "list").resto, ["auth", "list"])

    def test_iniciar(self):
        a = self.analisar("iniciar", "--porta", "59241", "--enxuto", "--sem-agendador", "--detalhado")
        self.assertEqual(a.porta, 59241)
        self.assertTrue(a.enxuto and a.sem_agendador and a.detalhado)

    def test_motor_repassa_tudo(self):
        self.assertEqual(self.analisar("motor", "--", "auth", "list").resto, ["--", "auth", "list"])

    def test_acao_desconhecida_e_recusada(self):
        with self.assertRaises(SystemExit):
            self.analisar("servico", "explodir")


class Mascara(unittest.TestCase):
    def test_credenciais_somem(self):
        # Valores de mentira, montados aqui para que nenhum texto com cara de credencial fique no repositorio.
        corpo = "abcdefghijklmnop"
        casos = [f"authorization: Bearer {corpo}1234", "token=abcdefgh12345678", f'X-Api-Key: "sk-{corpo}"',
                 "ghp_" + corpo + "qrstuvwxyz0123456789", "HERMES_DASHBOARD_SESSION_TOKEN=abcDEF123456789_-xyz",
                 "senha: minhasenhasecreta1", "github_pat_" + "11ABCDEFG0" + corpo[:14] + "_opqrstuv"]
        for texto in casos:
            limpo = nucleo.mascarar(texto)
            self.assertIn("<oculto>", limpo, texto)
            for pedaco in ("abcdefghijklmnop", "abcdefgh12345678", "abcDEF123456789", "minhasenhasecreta1"):
                self.assertNotIn(pedaco, limpo, texto)

    def test_texto_comum_fica(self):
        texto = "servidor respondendo em 127.0.0.1:59240 (versao 0.3.0)"
        self.assertEqual(nucleo.mascarar(texto), texto)


class Portas(unittest.TestCase):
    def test_validar(self):
        self.assertEqual(nucleo.validar_porta("59240"), 59240)
        for ruim in (80, 0, 70000, "abc"):
            with self.assertRaises(nucleo.ErroBraia):
                nucleo.validar_porta(ruim)

    def test_porta_em_uso(self):
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            s.listen(1)
            self.assertTrue(nucleo.porta_em_uso(s.getsockname()[1]))
            porta = s.getsockname()[1]
        self.assertFalse(nucleo.porta_em_uso(porta))


class AmbienteFalso:
    """So o que as funcoes de servico usam do Ambiente, numa pasta temporaria."""

    def __init__(self, pasta: Path):
        self.base = pasta
        self.conf = pasta / "config"
        self.estado = pasta / "estado"
        self.conf_arq = self.conf / "braia.json"
        self.env_arq = self.conf / "servidor.env"
        self.exec_arq = self.estado / "execucao.json"
        self.porta_padrao = 59230
        self.conf.mkdir(parents=True)
        self.estado.mkdir(parents=True)

    def ler_config(self):
        try:
            return json.loads(self.conf_arq.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}


class Servico(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.amb = AmbienteFalso(Path(self.tmp.name))
        os.environ.pop("BRAIA_MOTOR_BIN", None)

    def tearDown(self):
        self.tmp.cleanup()

    def test_configuracao_padrao(self):
        conf = servico._config_mesclada(self.amb, {})
        self.assertEqual(conf, {"porta": 59230, "enxuto": False, "agendador": True, "permitidos": []})

    def test_reinstalar_preserva_o_que_ja_estava(self):
        self.amb.conf_arq.write_text(json.dumps({"porta": 59262, "enxuto": True, "permitidos": ["ana"]}), encoding="utf-8")
        conf = servico._config_mesclada(self.amb, {"porta": None, "enxuto": False, "permitidos": ["bia"]})
        self.assertEqual(conf["porta"], 59262)
        self.assertTrue(conf["enxuto"])
        self.assertEqual(conf["permitidos"], ["ana", "bia"])

    def test_porta_pedida_vale(self):
        self.assertEqual(servico._config_mesclada(self.amb, {"porta": 59262})["porta"], 59262)

    def test_porta_de_outro_programa_e_recusada(self):
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            s.listen(1)
            porta = s.getsockname()[1]
            with self.assertRaises(nucleo.ErroBraia) as erro:
                servico._porta_disponivel(self.amb, porta, servico_ativo=False)
            self.assertEqual(erro.exception.codigo, nucleo.SAIDA_PORTA_OCUPADA)
            # mesmo com um servico nosso "ativo", a porta so e aceita se for a dele
            self.amb.exec_arq.write_text(json.dumps({"pid": os.getpid(), "porta": porta + 1}), encoding="utf-8")
            with self.assertRaises(nucleo.ErroBraia):
                servico._porta_disponivel(self.amb, porta, servico_ativo=True)
            self.amb.exec_arq.write_text(json.dumps({"pid": os.getpid(), "porta": porta}), encoding="utf-8")
            servico._porta_disponivel(self.amb, porta, servico_ativo=True)      # reinstalacao: aceita

    def test_resposta_de_outro_programa_nao_conta(self):
        import http.server
        import threading

        class Ok(http.server.BaseHTTPRequestHandler):
            def do_GET(self):  # noqa: N802
                self.send_response(200)
                self.send_header("Content-Length", "2")
                self.end_headers()
                self.wfile.write(b"{}")

            def log_message(self, *_):
                pass

        srv = http.server.HTTPServer(("127.0.0.1", 0), Ok)
        threading.Thread(target=srv.serve_forever, daemon=True).start()
        try:
            porta = srv.server_address[1]
            agora = time.time()
            # ha um programa respondendo 200 na porta, mas nenhuma marca de partida do nosso supervisor
            self.assertFalse(servico._nosso_servidor_responde(self.amb, porta, agora))
            marca = self.amb.estado / "ultima-partida.json"
            marca.write_text(json.dumps({"porta": porta + 1}), encoding="utf-8")
            self.assertFalse(servico._nosso_servidor_responde(self.amb, porta, agora))       # marca de outra porta
            marca.write_text(json.dumps({"porta": porta}), encoding="utf-8")
            os.utime(marca, (agora - 600, agora - 600))
            self.assertFalse(servico._nosso_servidor_responde(self.amb, porta, agora))       # marca de partida antiga
            os.utime(marca, (agora, agora))
            self.assertTrue(servico._nosso_servidor_responde(self.amb, porta, agora))
        finally:
            srv.shutdown()
            srv.server_close()


class Apagar(unittest.TestCase):
    """Defeito de 26/11/2026: desinstalar apagando os dados deixava os pacotes do Git do motor
    (somente leitura) no disco e dizia "dados removidos"."""

    def test_arquivo_somente_leitura_tambem_sai(self):
        with tempfile.TemporaryDirectory() as tmp:
            pasta = Path(tmp) / "braia-testes"
            pacote = pasta / "hermes" / "hermes-agent" / ".git" / "objects" / "pack" / "pack-1.pack"
            pacote.parent.mkdir(parents=True)
            pacote.write_bytes(b"x" * 10)
            os.chmod(pacote, stat.S_IREAD)
            self.assertTrue(nucleo.apagar_arvore(pasta))
            self.assertFalse(pasta.exists())

    def test_o_que_nao_existe_conta_como_apagado(self):
        with tempfile.TemporaryDirectory() as tmp:
            self.assertTrue(nucleo.apagar_arvore(Path(tmp) / "nao-existe"))

    def test_avisa_quando_sobra(self):
        with tempfile.TemporaryDirectory() as tmp:
            pasta = Path(tmp) / "braia-testes"
            pasta.mkdir()
            with mock.patch.object(nucleo.shutil, "rmtree", lambda *_a, **_k: None):
                self.assertFalse(nucleo.apagar_arvore(pasta))


class Parar(unittest.TestCase):
    """Defeito de 26/11/2026 (macOS): `braia parar` dado enquanto a Braia ainda iniciava esperava
    90 s e falhava, porque a partida apaga o pedido de parada que encontra."""

    def test_pedido_apagado_pela_partida_e_refeito(self):
        with tempfile.TemporaryDirectory() as tmp:
            amb = AmbienteFalso(Path(tmp))
            amb.trava_arq = amb.estado / "execucao.trava"
            amb.parar_arq = amb.estado / "parar.pedido"
            trava = nucleo.Trava(amb.trava_arq)
            self.assertTrue(trava.adquirir())
            obedeceu = threading.Event()

            def partida():
                fim = time.monotonic() + 20
                while time.monotonic() < fim and not amb.parar_arq.exists():
                    time.sleep(0.05)
                amb.parar_arq.unlink()              # a partida apaga o pedido que achar...
                while time.monotonic() < fim and not amb.parar_arq.exists():
                    time.sleep(0.05)                # ...e so obedece ao que chegar depois
                obedeceu.set()
                trava.soltar()

            t = threading.Thread(target=partida, daemon=True)
            t.start()
            t0 = time.monotonic()
            with mock.patch.object(cli, "Ambiente", lambda _modo: amb), mock.patch.object(cli, "eco", lambda *_a: None):
                self.assertEqual(cli.cmd_parar(None), 0)
            t.join(5)
            self.assertTrue(obedeceu.is_set())
            self.assertLess(time.monotonic() - t0, 15)
            self.assertFalse(amb.parar_arq.exists())

    def test_sem_braia_em_execucao(self):
        with tempfile.TemporaryDirectory() as tmp:
            amb = AmbienteFalso(Path(tmp))
            amb.trava_arq = amb.estado / "execucao.trava"
            amb.parar_arq = amb.estado / "parar.pedido"
            with mock.patch.object(cli, "Ambiente", lambda _modo: amb), mock.patch.object(cli, "eco", lambda *_a: None):
                self.assertEqual(cli.cmd_parar(None), 0)
            self.assertFalse(amb.parar_arq.exists())


@unittest.skipUnless(os.name == "nt", "a pasta de descarte so existe no Windows")
class Descarte(unittest.TestCase):
    """Defeito de 26/11/2026: com o motor real a desinstalacao demora mais do que a unica tentativa
    de apagar a pasta de descarte, e ela (com o executavel, 9 MB) ficava no disco para sempre."""

    def test_pasta_de_descarte_some_mesmo_com_o_executavel_ainda_em_uso(self):
        import shutil
        import subprocess

        with tempfile.TemporaryDirectory() as tmp:
            pasta = Path(tmp) / "bin"
            pasta.mkdir()
            em_uso = pasta / "em-uso.exe"
            shutil.copy2(Path(os.environ["SystemRoot"]) / "System32" / "ping.exe", em_uso)
            # um programa da pasta continua rodando por uns 9 s, como o executavel que esta desinstalando
            proc = subprocess.Popen([str(em_uso), "-n", "10", "127.0.0.1"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            try:
                time.sleep(0.5)
                servico.remover_pasta_em_uso(pasta, Path(tmp))
                descartes = list(Path(tmp).glob(f"{nucleo.MARCA}.removendo-*"))
                self.assertEqual(len(descartes), 1)
                self.assertFalse(pasta.exists())
                time.sleep(6)       # a primeira tentativa ja passou e o programa ainda roda
                self.assertTrue(descartes[0].exists(), "o ensaio precisa do executavel ainda em uso na primeira tentativa")
                fim = time.monotonic() + 45
                while time.monotonic() < fim and descartes[0].exists():
                    time.sleep(0.5)
                self.assertFalse(descartes[0].exists(), "a pasta de descarte ficou no disco")
            finally:
                proc.kill()
                proc.wait()
                time.sleep(4.5)     # deixa a limpeza atrasada terminar antes de a pasta temporaria sair


if __name__ == "__main__":
    unittest.main()
