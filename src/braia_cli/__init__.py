"""Braia de testes (Super Brain) - executavel `braia`.

Um unico executavel, dois modos:
  local  roda em primeiro plano no terminal de quem o iniciou; encerra junto com o processo;
  vps    roda como servico do sistema (systemd, Windows Service ou LaunchDaemon).

So usa a biblioteca padrao do Python. O motor (Hermes Agent, versao fixada) nao e congelado
aqui: ele e instalado na primeira execucao pelo instalador oficial, numa pasta propria da Braia.
"""
