#!/usr/bin/env python3
"""Roda um comando com um pseudoterminal como terminal de controle e responde, pelo terminal, as
perguntas que aparecem nele. Serve para provar que o instalador pergunta e le do TERMINAL quando o
roteiro chega pela entrada padrao (`curl ... | bash`).

Uso:
  com_terminal.py <arquivo da tela> <limite em segundos> [--resposta "texto esperado=resposta"]... -- comando...
  com_terminal.py <arquivo da tela> <limite em segundos> --sem-terminal -- comando...

Cada --resposta e usada uma vez, na ordem em que o texto esperado aparece. O codigo de saida e o do
comando (124 se o limite de tempo estourar). So Linux e macOS.
"""
import os
import pty
import select
import sys
import time


def _codigo(status: int) -> int:
    if os.WIFEXITED(status):
        return os.WEXITSTATUS(status)
    return 128 + os.WTERMSIG(status) if os.WIFSIGNALED(status) else 1


def sem_terminal(tela: str, limite: float, comando: list) -> int:
    """Sessao nova, sem terminal de controle: e a situacao de uma automacao."""
    pid = os.fork()
    if pid == 0:
        os.setsid()
        nulo = os.open(os.devnull, os.O_RDONLY)
        saida = os.open(tela, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        os.dup2(nulo, 0)
        os.dup2(saida, 1)
        os.dup2(saida, 2)
        os.execvp(comando[0], comando)
    inicio = time.time()
    while True:
        fim, status = os.waitpid(pid, os.WNOHANG)
        if fim:
            return _codigo(status)
        if time.time() - inicio > limite:
            os.kill(pid, 9)
            os.waitpid(pid, 0)
            return 124
        time.sleep(0.2)


def com_terminal(tela: str, limite: float, respostas: list, comando: list) -> int:
    pid, mestre = pty.fork()
    if pid == 0:
        os.execvp(comando[0], comando)
    pendentes = [[esperado.encode(), resposta.encode(), False] for esperado, resposta in respostas]
    visto = b""
    inicio = time.time()
    with open(tela, "wb") as arq:
        while True:
            if time.time() - inicio > limite:
                os.kill(pid, 9)
                os.waitpid(pid, 0)
                arq.write(b"\n[com_terminal: limite de tempo; o comando ficou esperando]\n")
                return 124
            prontos, _, _ = select.select([mestre], [], [], 0.5)
            if mestre not in prontos:
                fim, status = os.waitpid(pid, os.WNOHANG)
                if fim:
                    return _codigo(status)
                continue
            try:
                dados = os.read(mestre, 4096)
            except OSError:          # Linux: EIO quando o outro lado do terminal fecha
                dados = b""
            if not dados:
                break
            arq.write(dados)
            arq.flush()
            visto += dados
            for item in pendentes:
                if not item[2] and item[0] in visto:
                    item[2] = True
                    visto = b""
                    time.sleep(0.3)  # a pergunta acabou de ser escrita; a leitura vem logo depois
                    os.write(mestre, item[1] + b"\n")
                    break
        sobra = [i[0].decode() for i in pendentes if not i[2]]
        if sobra:
            arq.write(("\n[com_terminal: pergunta que NAO apareceu: " + " | ".join(sobra) + "]\n").encode())
    _, status = os.waitpid(pid, 0)
    return _codigo(status)


def main() -> int:
    args = sys.argv[1:]
    if len(args) < 4 or "--" not in args:
        sys.stderr.write(__doc__)
        return 2
    tela, limite = args[0], float(args[1])
    meio, comando = args[2:args.index("--")], args[args.index("--") + 1:]
    if meio == ["--sem-terminal"]:
        return sem_terminal(tela, limite, comando)
    respostas = []
    while meio:
        if meio[0] != "--resposta" or len(meio) < 2:
            sys.stderr.write(__doc__)
            return 2
        esperado, _, resposta = meio[1].partition("=")
        respostas.append((esperado, resposta))
        meio = meio[2:]
    return com_terminal(tela, limite, respostas, comando)


if __name__ == "__main__":
    sys.exit(main())
