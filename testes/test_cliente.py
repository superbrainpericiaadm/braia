#!/usr/bin/env python3
"""Testes de unidade do computador do cliente (modos LOCAL e VPS): sem rede, sem motor, sem SSH.

    python -m unittest discover -s testes -p "test_*.py" -v

Cobrem o que decide a seguranca e o isolamento do fluxo novo: o destino do SSH (nada que vire
opcao do ssh), a conexao gravada para o aplicativo de mesa, o atalho, a escolha de modo, a
credencial de download que nao pode chegar a outros programas e, principalmente, a garantia de
que uma instalacao em pasta propria (BRAIA_BASE) nunca toca o aplicativo, os dados do aplicativo
nem a area de trabalho de quem roda os testes (defeito visto no primeiro ensaio da 0.4.0).
"""
import json
import os
import socket
import sys
import tempfile
import unittest
from pathlib import Path, PurePosixPath
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

from braia_cli import __main__ as cli  # noqa: E402
from braia_cli import baixar, cliente, nucleo, vps  # noqa: E402
from braia_cli.nucleo import ErroBraia  # noqa: E402

LIMPAR = ("BRAIA_APP_EXE", "BRAIA_APP_DADOS", "BRAIA_APP_DADOS_NOME", "BRAIA_ATALHOS_EM", "BRAIA_NAO_INTERATIVO",
          "BRAIA_DOWNLOAD_TOKEN", "BRAIA_VPS", "BRAIA_SEM_APP")


class Isolado(unittest.TestCase):
    """Cada teste roda com BRAIA_BASE numa pasta temporaria e sem as variaveis de bancada."""

    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.pasta = Path(self._tmp.name)
        ambiente = {k: v for k, v in os.environ.items() if k not in LIMPAR}
        ambiente["BRAIA_BASE"] = str(self.pasta / "base")
        self._env = mock.patch.dict(os.environ, ambiente, clear=True)
        self._env.start()
        self.amb = nucleo.Ambiente("local")
        self.addCleanup(self._tmp.cleanup)
        self.addCleanup(self._env.stop)


class Destino(unittest.TestCase):
    def test_formas_aceitas(self):
        self.assertEqual(vps.analisar_destino("root@203.0.113.10"), {"destino": "root@203.0.113.10"})
        self.assertEqual(vps.analisar_destino(" ana@vps.exemplo.com.br:2222 "), {"destino": "ana@vps.exemplo.com.br", "porta_ssh": 2222})
        self.assertEqual(vps.analisar_destino("minha-vps"), {"destino": "minha-vps"})          # apelido do ~/.ssh/config
        self.assertEqual(vps.analisar_destino("ana@host:22"), {"destino": "ana@host", "porta_ssh": 22})

    def test_nada_que_vire_opcao_ou_comando_do_ssh(self):
        for ruim in ("", "-oProxyCommand=calc", "ana@-oProxyCommand=x", "-l root host", "ana@host;rm -rf /", "ana@host host2",
                     "ana@host:porta", "ana@host:999999", "ana@host:0", "ana@@host", "ana@host/../x", "`id`@host", "$(id)@host",
                     "ana@host\nroot@outro", "ana@[::1]"):
            with self.subTest(destino=ruim):
                with self.assertRaises(ErroBraia) as erro:
                    vps.analisar_destino(ruim)
                self.assertEqual(erro.exception.codigo, nucleo.SAIDA_USO)

    def test_comando_remoto_recusa_argumento_com_espaco_ou_aspas(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.dict(os.environ, {"BRAIA_BASE": tmp}):
            amb = nucleo.Ambiente("local")
            cliente.gravar_cliente(amb, {"modo": "vps", "vps": {"destino": "ana@host", "porta_remota": 59230}})
            with mock.patch.object(vps, "sondar", side_effect=AssertionError("nao pode chegar ao SSH")):
                for ruim in ("a b", "x;y", "$(id)", "a'b", 'a"b', "a|b", "a&b", "a>b"):
                    with self.subTest(argumento=ruim):
                        with self.assertRaises(ErroBraia):
                            vps.comando_remoto(amb, ["configurar", ruim])


class Modo(Isolado):
    def test_padrao_e_local_e_o_gravado_vale(self):
        self.assertEqual(cliente.modo_atual(self.amb), "local")
        self.assertEqual(cliente.ler_cliente(self.amb), {})
        cliente.gravar_cliente(self.amb, {"modo": "vps", "vps": {"destino": "ana@host"}})
        self.assertEqual(cliente.modo_atual(self.amb), "vps")
        self.assertEqual(vps.config(self.amb)["destino"], "ana@host")

    def test_arquivo_estragado_nao_derruba(self):
        self.amb.conf.mkdir(parents=True)
        cliente.arquivo_cliente(self.amb).write_text("{nao e json", encoding="utf-8")
        self.assertEqual(cliente.modo_atual(self.amb), "local")

    def test_modo_vps_sem_destino_e_erro_de_uso(self):
        with self.assertRaises(ErroBraia) as erro:
            vps.config(self.amb)
        self.assertEqual(erro.exception.codigo, nucleo.SAIDA_USO)

    def test_iniciar_o_motor_local_e_recusado_no_modo_vps(self):
        cliente.gravar_cliente(self.amb, {"modo": "vps", "vps": {"destino": "ana@host"}})
        a = cli._analisador().parse_args(["iniciar"])
        with self.assertRaises(ErroBraia) as erro:
            cli.cmd_iniciar(a)
        self.assertEqual(erro.exception.codigo, nucleo.SAIDA_USO)
        self.assertIn("ana@host", str(erro.exception))

    def test_comando_sozinho_abre_quando_ha_modo_gravado_e_inicia_quando_nao_ha(self):
        chamados = []
        with mock.patch.object(cli, "cmd_abrir", lambda a: chamados.append("abrir") or 0), \
                mock.patch.object(cli, "cmd_iniciar", lambda a: chamados.append("iniciar") or 0):
            self.assertEqual(cli.main([]), 0)
            cliente.gravar_cliente(self.amb, {"modo": "local"})
            self.assertEqual(cli.main([]), 0)
        self.assertEqual(chamados, ["iniciar", "abrir"])

    def test_concluir_recusa_modo_desconhecido_e_vps_sem_destino_sem_terminal(self):
        with mock.patch.dict(os.environ, {"BRAIA_NAO_INTERATIVO": "1"}), mock.patch.object(cli, "eco", lambda *_a: None):
            for args in (["concluir", "--modo", "servidor"], ["concluir", "--modo", "vps"]):
                with self.subTest(args=args):
                    with self.assertRaises(ErroBraia) as erro:
                        cli.cmd_concluir(cli._analisador().parse_args(args))
                    self.assertEqual(erro.exception.codigo, nucleo.SAIDA_USO)
        self.assertEqual(cliente.ler_cliente(self.amb), {})         # nada gravado por um pedido recusado


class LinhaDeComando(unittest.TestCase):
    def analisar(self, *args):
        return cli._analisador().parse_args(list(args))

    def test_concluir(self):
        a = self.analisar("concluir", "--modo", "vps", "--vps", "ana@host:2222", "--porta-remota", "59262", "--sim", "--sem-app",
                          "--sem-atalho", "--nao-iniciar", "--enxuto")
        self.assertEqual((a.modo, a.vps, a.porta_remota), ("vps", "ana@host:2222", 59262))
        self.assertTrue(a.sim and a.sem_app and a.sem_atalho and a.nao_iniciar and a.enxuto)

    def test_vps(self):
        a = self.analisar("vps", "conectar", "--destino", "ana@host", "--porta-remota", "59262", "--so-conectar")
        self.assertEqual((a.acao, a.destino, a.porta_remota, a.so_conectar), ("conectar", "ana@host", 59262, True))
        self.assertEqual(self.analisar("vps", "registros", "200").resto, ["200"])
        self.assertTrue(self.analisar("vps", "remover-servidor", "--confirmo", "--apagar-dados").apagar_dados)

    def test_dia_a_dia(self):
        self.assertTrue(self.analisar("abrir", "--aviso").aviso)
        self.assertTrue(self.analisar("iniciar", "--segundo-plano").segundo_plano)
        self.assertTrue(self.analisar("parar", "--pausar").pausar)
        self.assertEqual(self.analisar("atalho", "criar").acao, "criar")
        self.assertEqual(self.analisar("app", "estado").acao, "estado")
        self.assertTrue(self.analisar("modo", "--json").json)

    def test_opcoes_do_motor_passam_pelo_servico_depois_de_dois_tracos(self):
        a = self.analisar("servico", "configurar", "--", "cron", "runs", "--limit", "15")
        self.assertEqual((a.acao, a.resto), ("configurar", ["cron", "runs", "--limit", "15"]))


class Portatil(Isolado):
    """Instalacao em pasta propria: nada fora dela e tocado sem indicacao explicita."""

    def test_nao_enxerga_o_aplicativo_da_pessoa(self):
        self.assertTrue(cliente.portatil())
        self.assertIsNone(cliente.app_executavel(self.amb))
        self.assertEqual(cliente.pasta_de_dados_do_app(), self.pasta / "base" / "app-dados")

    def test_aplicativo_e_dados_indicados_valem(self):
        falso = self.pasta / "app-falso"
        falso.write_text("x", encoding="utf-8")
        with mock.patch.dict(os.environ, {"BRAIA_APP_EXE": str(falso), "BRAIA_APP_DADOS": str(self.pasta / "dados")}):
            self.assertEqual(cliente.app_executavel(self.amb), falso)
            self.assertEqual(cliente.pasta_de_dados_do_app(), self.pasta / "dados")
        with mock.patch.dict(os.environ, {"BRAIA_APP_EXE": str(self.pasta / "nao-existe")}):
            self.assertIsNone(cliente.app_executavel(self.amb))

    def test_nao_cria_atalho_na_area_de_trabalho_da_pessoa(self):
        with mock.patch.object(cliente, "_powershell", side_effect=AssertionError("nao pode criar atalho de verdade")), \
                mock.patch.object(cliente.subprocess, "run", side_effect=AssertionError("nao pode chamar programas")):
            self.assertEqual(cliente.atalho_criar(self.amb), [])

    def test_remover_o_aplicativo_nao_chama_o_desinstalador_da_pessoa(self):
        with mock.patch.object(cliente.subprocess, "run", side_effect=AssertionError("nao pode desinstalar o aplicativo de verdade")):
            cliente.app_remover(self.amb)

    def test_abrir_sem_aplicativo_nao_grava_conexao_nem_abre_nada(self):
        with mock.patch.object(cliente, "iniciar_em_segundo_plano", return_value=59271), mock.patch.object(cliente, "eco", lambda *_a: None), \
                mock.patch.object(cliente, "gravar_conexao_do_app", side_effect=AssertionError("nao pode gravar conexao")), \
                mock.patch.object(cliente, "app_abrir", side_effect=AssertionError("nao pode abrir aplicativo")):
            self.assertEqual(cliente.abrir(self.amb, mostrar=False), nucleo.SAIDA_REQUISITO)


class Conexao(Isolado):
    def setUp(self):
        super().setUp()
        self.dados = self.pasta / "dados-app"
        self._app = mock.patch.dict(os.environ, {"BRAIA_APP_DADOS": str(self.dados)})
        self._app.start()
        self.addCleanup(self._app.stop)

    def ler(self):
        return json.loads((self.dados / "connection.json").read_text(encoding="utf-8"))

    def test_grava_no_formato_do_aplicativo_e_nao_regrava_o_que_ja_esta_igual(self):
        self.assertTrue(cliente.gravar_conexao_do_app("http://127.0.0.1:59240", "segredo-de-teste", cliente.ROTULO_LOCAL))
        dados = self.ler()
        self.assertEqual(dados["mode"], "remote")
        self.assertEqual(dados["remote"], {"url": "http://127.0.0.1:59240", "label": cliente.ROTULO_LOCAL, "authMode": "token",
                                           "token": {"encoding": "plain", "value": "segredo-de-teste"}})
        self.assertFalse(cliente.gravar_conexao_do_app("http://127.0.0.1:59240", "segredo-de-teste", cliente.ROTULO_LOCAL))
        if os.name != "nt":
            self.assertEqual((self.dados / "connection.json").stat().st_mode & 0o777, 0o600)

    def test_conexao_criada_pela_pessoa_e_guardada_ao_lado(self):
        self.dados.mkdir(parents=True)
        (self.dados / "connection.json").write_text('{"mode": "remote", "remote": {"url": "https://empresa.exemplo", "label": "Empresa"}}', encoding="utf-8")
        (self.dados / "connections.json").write_text('{"version": 2, "connections": [{"id": "empresa", "url": "https://empresa.exemplo"}]}', encoding="utf-8")
        self.assertTrue(cliente.gravar_conexao_do_app("http://127.0.0.1:59250", "s", cliente.rotulo_vps({"usuario": "ana", "host": "vps"})))
        guardados = sorted(p.name.split(".antes-da-braia-")[0] for p in self.dados.glob("*.antes-da-braia-*"))
        self.assertEqual(guardados, ["connection.json", "connections.json"])
        self.assertIn("empresa.exemplo", next(self.dados.glob("connection.json.antes-da-braia-*")).read_text(encoding="utf-8"))
        self.assertFalse((self.dados / "connections.json").exists())       # o aplicativo refaz o registro a partir da conexao nova
        self.assertEqual(self.ler()["remote"]["label"], "Braia VPS (ana@vps)")

    def test_conexao_antiga_da_propria_braia_nao_vira_copia(self):
        cliente.gravar_conexao_do_app("http://127.0.0.1:59240", "a", cliente.ROTULO_LOCAL)
        cliente.gravar_conexao_do_app("http://127.0.0.1:59241", "b", cliente.ROTULO_LOCAL)
        self.assertEqual(list(self.dados.glob("*.antes-da-braia-*")), [])
        self.assertEqual(self.ler()["remote"]["url"], "http://127.0.0.1:59241")

    def test_so_conta_como_carregada_quando_o_aplicativo_adotou_como_principal(self):
        url = "http://127.0.0.1:59240"
        self.assertFalse(cliente.app_adotou_conexao(url))
        self.dados.mkdir(parents=True)
        registro = {"version": 2, "primary": "local", "connections": [{"id": "local", "kind": "local"}, {"id": "braia", "url": url}]}
        (self.dados / "connections.json").write_text(json.dumps(registro), encoding="utf-8")
        self.assertFalse(cliente.app_adotou_conexao(url))           # esta no registro, mas nao e a principal
        registro["primary"] = "braia"
        (self.dados / "connections.json").write_text(json.dumps(registro), encoding="utf-8")
        self.assertTrue(cliente.app_adotou_conexao(url))
        self.assertFalse(cliente.app_adotou_conexao("http://127.0.0.1:1"))


class Atalho(unittest.TestCase):
    def test_desktop_do_linux(self):
        texto = cliente.texto_desktop(PurePosixPath("/home/ana maria/.local/share/braia/bin/braia"), PurePosixPath("/x/braia.png"))
        self.assertIn('Exec="/home/ana maria/.local/share/braia/bin/braia" abrir --aviso\n', texto)
        self.assertIn("Icon=/x/braia.png\n", texto)
        self.assertIn("Name=Braia\n", texto)
        self.assertIn("Terminal=false\n", texto)
        self.assertIn("Actions=parar;estado;\n", texto)
        self.assertIn("[Desktop Action parar]", texto)
        self.assertIn('" parar --aviso\n', texto)
        self.assertTrue(texto.startswith("[Desktop Entry]\nType=Application\n"))

    def test_icones_da_marca_acompanham_o_codigo(self):
        for nome in ("braia.png", "braia.icns", "braia.ico"):
            with self.subTest(icone=nome):
                self.assertGreater(nucleo.recurso(nome).stat().st_size, 10_000)


@unittest.skipIf(os.name == "nt", "no Windows o Job encerra os filhos junto com o supervisor")
class Sobras(Isolado):
    """Depois de uma queda do supervisor, so o que e do motor DESTA instalacao e encerrado."""

    def _filho(self, marca: str):
        import subprocess

        p = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(120)", marca], start_new_session=True)
        self.addCleanup(lambda: (p.poll() is None and p.kill(), p.wait()))
        return p

    def _estado(self, supervisor_pid: int, filhos: dict):
        self.amb.estado.mkdir(parents=True, exist_ok=True)
        self.amb.exec_arq.write_text(json.dumps({"pid": supervisor_pid, "modo": "local", "porta": 1, "filhos": filhos}), encoding="utf-8")

    def test_encerra_o_filho_do_motor_e_poupa_o_que_nao_e_dele(self):
        from braia_cli import supervisor

        nosso, alheio = self._filho(str(self.amb.rt)), self._filho("/outro/programa")
        self._estado(4242, {"servidor": nosso.pid, "agendador": alheio.pid})
        self.assertEqual(supervisor.encerrar_sobras(self.amb), 1)
        nosso.wait(15)
        self.assertIsNone(alheio.poll())

    def test_sentinela_so_age_na_sessao_do_proprio_supervisor(self):
        from braia_cli import supervisor

        nosso = self._filho(str(self.amb.rt))
        self._estado(4242, {"servidor": nosso.pid})
        self.assertEqual(supervisor.encerrar_sobras(self.amb, do_supervisor=777), 0)     # o estado ja e de outra sessao
        self.assertIsNone(nosso.poll())
        self.assertEqual(supervisor.encerrar_sobras(self.amb, do_supervisor=4242), 1)
        nosso.wait(15)


    def test_comando_sentinela_encerra_as_sobras_quando_o_canal_fecha(self):
        import subprocess

        nosso = self._filho(str(self.amb.rt))
        self._estado(4242, {"servidor": nosso.pid})
        fonte = str(Path(cli.__file__).resolve().parents[1])
        env = {**os.environ, "PYTHONPATH": fonte}
        s = subprocess.Popen([sys.executable, "-m", "braia_cli", "sentinela", "local", "4242"], stdin=subprocess.PIPE,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, env=env)
        self.addCleanup(lambda: (s.poll() is None and s.kill(), s.wait()))
        import time as _t
        _t.sleep(1.5)
        self.assertIsNone(s.poll(), "a sentinela espera enquanto o canal estiver aberto")
        self.assertIsNone(nosso.poll(), "nada e encerrado enquanto o supervisor vive")
        s.stdin.close()                 # o supervisor morreu
        self.assertEqual(s.wait(30), 0)
        nosso.wait(15)


class CausaConhecida(Isolado):
    def test_dependencia_que_precisa_ser_compilada(self):
        from braia_cli import motor

        registro = self.pasta / "instalacao-motor.log"
        registro.write_text("  x Failed to build `cryptography==50.0.1`\n  Running `maturin pep517 build-wheel`\n"
                            "  error: rustup could not choose a version of cargo to run\n", encoding="utf-8")
        self.assertIn("nao tem suporte ao modo LOCAL neste sistema", motor.causa_conhecida(registro))

    def test_outra_falha_nao_recebe_explicacao_inventada(self):
        from braia_cli import motor

        registro = self.pasta / "instalacao-motor.log"
        registro.write_text("fatal: unable to access 'https://github.com/': Could not resolve host\n", encoding="utf-8")
        self.assertEqual(motor.causa_conhecida(registro), "")
        self.assertEqual(motor.causa_conhecida(self.pasta / "nao-existe.log"), "")


class EstadoDoServico(unittest.TestCase):
    def test_estado_completo_quando_a_sonda_leu(self):
        s = {"ESTADO": {"servico": "active", "porta": 59262, "pid": 10, "inicioAutomatico": True}, "ATIVO": "active"}
        self.assertEqual(vps.estado_do_servico(s)["porta"], 59262)

    def test_sem_elevacao_vale_o_que_o_systemctl_informa(self):
        # usuario que nao e root e sem sudo sem senha: o estado completo nao abre, mas o servico esta no ar
        e = vps.estado_do_servico({"ESTADO": None, "ATIVO": "active", "HABILITADO": "enabled"})
        self.assertEqual((e["servico"], e["inicioAutomatico"]), ("active", True))
        self.assertEqual(vps.estado_do_servico({"ESTADO": None, "ATIVO": "inactive", "HABILITADO": "disabled"})["servico"], "inactive")

    def test_servidor_sem_a_braia(self):
        self.assertEqual(vps.estado_do_servico({}), {})

    def test_a_sonda_usa_a_elevacao_disponivel(self):
        self.assertIn("sudo -n " + vps.EXE_REMOTO + " servico estado --json", vps._SONDA)
        self.assertIn("systemctl is-active", vps._SONDA)


class NomeDoComando(unittest.TestCase):
    def test_o_nome_informado_vale_se_for_um_dos_publicados(self):
        with mock.patch.dict(os.environ, {"BRAIA_NOME_DO_COMANDO": nucleo.MARCA}):
            self.assertEqual(nucleo._comando_chamado(), nucleo.MARCA)

    def test_nome_estranho_e_ignorado(self):
        with mock.patch.dict(os.environ, {"BRAIA_NOME_DO_COMANDO": "rm -rf"}), mock.patch.object(sys, "argv", ["/tmp/x/braia"]):
            self.assertEqual(nucleo._comando_chamado(), nucleo.DADOS["comando"])

    def test_a_instalacao_pelo_ssh_mostra_o_nome_que_ela_publica(self):
        # o roteiro so publica o nome da marca no PATH do servidor: as dicas de operacao tem de usar esse nome
        self.assertIn("BRAIA_NOME_DO_COMANDO=" + nucleo.MARCA + ' "$ORIGEM"', vps._ROTEIRO_SERVIDOR)
        if nucleo.DADOS["comando"] != nucleo.MARCA:      # com marca e comando iguais ("braia") nao ha nome curto separado
            self.assertNotIn('"$d/' + nucleo.DADOS["comando"] + '"', vps._ROTEIRO_SERVIDOR)


@unittest.skipUnless(os.name == "nt", "console sem janela e coisa do Windows")
class ConsoleOculto(unittest.TestCase):
    def test_console_sem_janela_nao_e_terminal_interativo(self):
        # Processo criado oculto (CREATE_NO_WINDOW), como numa automacao: a entrada e um console, mas ninguem responde.
        import subprocess

        fonte = str(Path(cli.__file__).resolve().parents[1])
        env = {k: v for k, v in os.environ.items() if k != "BRAIA_NAO_INTERATIVO"}
        env["PYTHONPATH"] = fonte
        codigo = "import sys; from braia_cli import cliente; sys.exit(7 if cliente.interativo() else 0)"
        r = subprocess.run([sys.executable, "-c", codigo], env=env, creationflags=0x08000000, timeout=120)
        self.assertEqual(r.returncode, 0, "num console sem janela as perguntas tem de ser dispensadas, nao esperar para sempre")


class ExecutavelInstalado(Isolado):
    def test_o_arquivo_instalado_nao_muda_com_o_nome_chamado_ou_mostrado(self):
        esperado = nucleo.DADOS["comando"] + (".exe" if os.name == "nt" else "")
        self.assertEqual(self.amb.executavel.name, esperado)
        with mock.patch.object(nucleo, "COMANDO", nucleo.MARCA):       # chamado ou mostrado como braia
            self.assertEqual(self.amb.executavel.name, esperado)
            self.assertEqual(nucleo.Ambiente("vps").executavel.name, esperado)

    def test_o_modo_vps_procura_o_executavel_onde_o_servico_instala(self):
        self.assertEqual(PurePosixPath(vps.EXE_REMOTO).name, nucleo.DADOS["comando"])


class BibliotecaDoNode(unittest.TestCase):
    def _ldconfig(self, saida: str):
        from braia_cli import motor

        return mock.patch.object(motor.subprocess, "run", return_value=mock.Mock(returncode=0, stdout=saida))

    def test_so_acusa_quando_o_sistema_informa_que_falta(self):
        from braia_cli import motor

        with self._ldconfig("\tlibc.so.6 (libc6,x86-64) => /lib/x86_64-linux-gnu/libc.so.6\n"):
            self.assertTrue(motor.falta_biblioteca("libatomic.so.1"))
        with self._ldconfig("\tlibatomic.so.1 (libc6,x86-64) => /lib/x86_64-linux-gnu/libatomic.so.1\n"):
            self.assertFalse(motor.falta_biblioteca("libatomic.so.1"))

    def test_sem_como_perguntar_nao_acusa(self):
        from braia_cli import motor

        with mock.patch.object(motor.subprocess, "run", side_effect=OSError("sem ldconfig")):
            self.assertFalse(motor.falta_biblioteca("libatomic.so.1"))
        with self._ldconfig(""):
            self.assertFalse(motor.falta_biblioteca("libatomic.so.1"))

    def test_a_instalacao_pelo_ssh_instala_a_biblioteca_que_falta(self):
        self.assertIn("grep -q 'libatomic[.]so[.]1' || faltam=", vps._ROTEIRO_SERVIDOR)
        self.assertIn("atomic=libatomic1", vps._ROTEIRO_SERVIDOR)


@unittest.skipIf(os.name == "nt", "pseudoterminal e coisa do Linux e do macOS (Windows: testes/provar-pergunta-windows.py)")
class PerguntaNoTerminal(unittest.TestCase):
    """As perguntas do `braia` sao lidas do terminal de controle, nao da entrada padrao (que, no comando
    de uma linha, e o proprio roteiro). O terminal nao e um arquivo com posicao: abri-lo em modo de
    texto para ler e escrever falha, e a pergunta derrubava o programa."""

    def _num_terminal(self, funcao, respostas: list) -> tuple:
        """Roda `funcao` num processo que tem um pseudoterminal como terminal de controle; devolve
        (resultado, o que apareceu no terminal)."""
        import pty
        import select

        leitura, escrita = os.pipe()
        pid, mestre = pty.fork()
        if pid == 0:
            try:
                os.close(leitura)
                nulo = os.open(os.devnull, os.O_RDONLY)
                os.dup2(nulo, 0)                     # a entrada padrao NAO e o terminal
                os.environ.pop("BRAIA_NAO_INTERATIVO", None)
                os.write(escrita, json.dumps(funcao()).encode())
            finally:
                os._exit(0)
        os.close(escrita)
        visto, resultado, pendentes = b"", b"", list(respostas)
        fim = False
        while not fim:
            prontos, _, _ = select.select([mestre, leitura], [], [], 20)
            if not prontos:
                break
            if mestre in prontos:
                try:
                    visto += os.read(mestre, 1024)
                except OSError:
                    pass
                if pendentes and pendentes[0][0].encode() in visto:
                    os.write(mestre, pendentes.pop(0)[1].encode() + b"\n")
            if leitura in prontos:
                pedaco = os.read(leitura, 65536)
                resultado += pedaco
                fim = not pedaco
        os.close(leitura)
        os.close(mestre)
        os.waitpid(pid, 0)
        return (json.loads(resultado) if resultado else None), visto.decode("utf-8", "replace")

    def test_pergunta_e_lida_do_terminal(self):
        resultado, tela = self._num_terminal(
            lambda: [cliente.interativo(), cliente.perguntar("  Endereco SSH da sua VPS: "), cliente.perguntar("  outra: ")],
            [("Endereco SSH", "root@203.0.113.10"), ("outra", "segunda resposta")])
        self.assertIn("Endereco SSH da sua VPS", tela)
        self.assertEqual(resultado, [True, "root@203.0.113.10", "segunda resposta"])

    def test_confirmacao_no_terminal(self):
        resultado, _ = self._num_terminal(
            lambda: [cliente.confirmar("  Instalar?", padrao=False), cliente.confirmar("  Conectar agora?", padrao=True),
                     cliente.confirmar("  Padrao?", padrao=True)],
            [("Instalar?", "s"), ("Conectar agora?", "n"), ("Padrao?", "")])
        self.assertEqual(resultado, [True, False, True])


class FecharApp(Isolado):
    def test_instalacao_portatil_nunca_fecha_aplicativo(self):
        # Em pasta propria (bancada ou uso portatil) nao ha aplicativo de mesa desta instalacao: nada e encerrado.
        self.assertFalse(cliente.app_fechar(self.amb))

    def test_aplicativo_indicado_pela_bancada_nao_e_encerrado(self):
        falso = self.pasta / "app-simulado"
        falso.write_text("x", encoding="utf-8")
        with mock.patch.dict(os.environ, {"BRAIA_APP_EXE": str(falso)}):
            self.assertFalse(cliente.app_fechar(self.amb))


class Versao(unittest.TestCase):
    """Defeito pego pelo CI da 0.4.0: os instaladores do Linux e do macOS leem `versao --json` com sed
    (ultima ocorrencia de cada nome); um segundo campo "versao" dentro do JSON trocava o numero lido."""

    def test_cada_nome_aparece_uma_vez_e_o_sed_dos_instaladores_le_o_numero_certo(self):
        import re

        texto = json.dumps(nucleo.informacoes_de_versao())
        for nome in ("versao", "sistema", "arquitetura", "motorVersao"):
            with self.subTest(campo=nome):
                self.assertEqual(texto.count(f'"{nome}":'), 1)
        self.assertEqual(re.sub(r'.*"versao": "([^"]*)".*', r"\1", texto), nucleo.VERSAO)
        self.assertEqual(len(texto.splitlines()), 1)


class Download(unittest.TestCase):
    def test_credencial_sai_do_ambiente(self):
        with mock.patch.dict(os.environ, {"BRAIA_DOWNLOAD_TOKEN": "credencial-de-teste"}), mock.patch.object(baixar, "_TOKEN", ""):
            baixar.tomar_credencial()
            self.assertNotIn("BRAIA_DOWNLOAD_TOKEN", os.environ)
            self.assertEqual(baixar._TOKEN, "credencial-de-teste")

    def test_so_https(self):
        with self.assertRaises(ErroBraia):
            baixar._abrir("http://exemplo.invalid/arquivo")

    def test_falha_de_download_tem_codigo_proprio_e_nao_mostra_credencial(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(baixar, "_TOKEN", "credencial-de-teste-123456789012345678901234567890"), \
                mock.patch.dict(os.environ, {"BRAIA_URL_BASE": "https://127.0.0.1:9/releases/download"}):
            with self.assertRaises(ErroBraia) as erro:
                baixar.da_release("v0.0.0", "nada.bin", Path(tmp) / "nada.bin")
            self.assertEqual(erro.exception.codigo, 30)
            self.assertNotIn("credencial-de-teste", str(erro.exception))
            self.assertFalse((Path(tmp) / "nada.bin").exists())


class Tunel(Isolado):
    def test_porta_ocupada_por_outro_programa_e_trocada_e_fica_gravada(self):
        cliente.gravar_cliente(self.amb, {"modo": "vps", "vps": {"destino": "ana@host", "porta_remota": 59230}})
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as ocupada:
            ocupada.bind(("127.0.0.1", 0))
            ocupada.listen(1)
            porta = ocupada.getsockname()[1]
            v = dict(vps.config(self.amb), porta_tunel=porta)
            escolhida = vps._porta_do_tunel(self.amb, v)
        self.assertNotEqual(escolhida, porta)
        self.assertEqual(vps.config(self.amb)["porta_tunel"], escolhida)

    def test_sem_tunel_nada_a_fechar(self):
        self.assertFalse(vps.tunel_vivo(self.amb))
        self.assertFalse(vps.parar_tunel(self.amb))
        self.assertEqual(vps.ler_tunel(self.amb), {})

    def test_credencial_do_servidor_fica_em_arquivo_proprio(self):
        self.assertEqual(vps.ler_token_vps(self.amb), "")
        vps.gravar_token_vps(self.amb, "credencial-do-servidor-de-teste")
        self.assertEqual(vps.ler_token_vps(self.amb), "credencial-do-servidor-de-teste")
        if os.name != "nt":
            self.assertEqual(vps.arquivo_token(self.amb).stat().st_mode & 0o777, 0o600)

    def test_abrir_o_tunel_sem_credencial_e_erro_claro(self):
        cliente.gravar_cliente(self.amb, {"modo": "vps", "vps": {"destino": "ana@host", "porta_remota": 59230}})
        with mock.patch.object(cliente, "lancar_solto", side_effect=AssertionError("nao pode abrir tunel sem credencial")):
            with self.assertRaises(ErroBraia) as erro:
                vps.garantir_tunel(self.amb, limite=1)
        self.assertIn("vps conectar", str(erro.exception))


class Queda(Isolado):
    def supervisor(self):
        from braia_cli.supervisor import Supervisor

        for pasta in (self.amb.estado, self.amb.registros):
            pasta.mkdir(parents=True, exist_ok=True)
        return Supervisor(self.amb, 59271)

    def test_estado_que_sobrou_vira_anotacao_de_queda(self):
        sup = self.supervisor()
        self.amb.exec_arq.write_text(json.dumps({"pid": 4242, "inicio": "2026-11-26T10:00:00Z", "versao": "0.4.0", "porta": 59271}), encoding="utf-8")
        sup._anotar_queda_anterior()
        queda = json.loads((self.amb.estado / "ultima-queda.json").read_text(encoding="utf-8"))
        self.assertEqual(queda["sessaoIniciadaEm"], "2026-11-26T10:00:00Z")
        self.assertEqual(queda["versao"], "0.4.0")
        self.assertTrue(queda["detectadaEm"])
        self.assertEqual(cli._ultima_queda(self.amb)["sessaoIniciadaEm"], "2026-11-26T10:00:00Z")

    def test_parada_normal_tira_a_anotacao_antiga(self):
        sup = self.supervisor()
        (self.amb.estado / "ultima-queda.json").write_text("{}", encoding="utf-8")
        sup._anotar_queda_anterior()            # sem execucao.json: a sessao anterior encerrou normalmente
        self.assertFalse((self.amb.estado / "ultima-queda.json").exists())
        self.assertEqual(cli._ultima_queda(self.amb), {})


if __name__ == "__main__":
    unittest.main()
