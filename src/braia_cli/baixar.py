"""Download de arquivos das releases do repositorio da Braia, so por HTTPS.

Ordem (a mesma dos instaladores):
  1. BRAIA_URL_BASE: espelho HTTPS com a estrutura <base>/<tag>/<arquivo>;
  2. credencial de download recebida do instalador (release em rascunho ou repositorio privado),
     pela API do GitHub; a credencial vai so no cabecalho do pedido a API e nunca segue um
     redirecionamento para outro servidor;
  3. endereco publico da release;
  4. GitHub CLI (`gh`) ja autenticado nesta maquina, quando o endereco publico nao abre.

Quem chama confere o SHA-256 do que foi baixado.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import urllib.error
import urllib.request
from pathlib import Path

from .nucleo import DADOS, ErroBraia, limpar_env_filho, mascarar

REPOSITORIO: str = DADOS.get("repositorio", "")
_TOKEN = ""


def tomar_credencial() -> None:
    """Tira do ambiente a credencial de download que o instalador passou so a este processo: ela
    fica na memoria e nenhum programa iniciado daqui (motor, aplicativo, ssh) a herda."""
    global _TOKEN
    valor = os.environ.pop("BRAIA_DOWNLOAD_TOKEN", "")
    if valor:
        _TOKEN = valor.strip()


class _SemRedirecionar(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_a, **_k):       # devolve o 302 para quem chamou decidir
        return None


def _abrir(url: str, cabecalhos: dict | None = None, seguir: bool = True, limite: int = 120):
    if not url.lower().startswith("https://"):
        raise ErroBraia(f"recusei baixar de um endereco que nao e HTTPS: {url}")
    pedido = urllib.request.Request(url, headers={"User-Agent": "braia-instalador", **(cabecalhos or {})})
    abridor = urllib.request.build_opener() if seguir else urllib.request.build_opener(_SemRedirecionar)
    return abridor.open(pedido, timeout=limite)


def _gravar(resposta, destino: Path) -> None:
    if not resposta.geturl().lower().startswith("https://"):
        raise ErroBraia("o download foi redirecionado para fora do HTTPS e foi descartado")
    parcial = destino.with_name(destino.name + ".parcial")
    try:
        with open(parcial, "wb") as f:
            shutil.copyfileobj(resposta, f, 1 << 20)
        os.replace(parcial, destino)
    finally:
        try:
            parcial.unlink()
        except OSError:
            pass


def _pela_api(tag: str, nome: str, destino: Path) -> None:
    api = (os.environ.get("BRAIA_API_BASE") or "https://api.github.com").rstrip("/")
    cab = {"Authorization": f"Bearer {_TOKEN}", "X-GitHub-Api-Version": "2022-11-28"}
    release = None
    try:
        with _abrir(f"{api}/repos/{REPOSITORIO}/releases/tags/{tag}", {**cab, "Accept": "application/vnd.github+json"}) as r:
            release = json.load(r)
    except urllib.error.HTTPError:      # rascunho nao aparece pela tag: procura na lista
        with _abrir(f"{api}/repos/{REPOSITORIO}/releases?per_page=100", {**cab, "Accept": "application/vnd.github+json"}) as r:
            release = next((x for x in json.load(r) if x.get("tag_name") == tag), None)
    ativo = next((a for a in (release or {}).get("assets", []) if a.get("name") == nome), None)
    if not ativo:
        raise ErroBraia(f"a release {tag} nao tem o arquivo {nome} (ou a credencial nao enxerga essa release)")
    try:
        with _abrir(ativo["url"], {**cab, "Accept": "application/octet-stream"}, seguir=False, limite=1800) as r:
            _gravar(r, destino)
    except urllib.error.HTTPError as e:
        if e.code not in (301, 302, 303, 307, 308) or not e.headers.get("Location"):
            raise
        with _abrir(e.headers["Location"], limite=1800) as r:       # sem a credencial: outro servidor
            _gravar(r, destino)


def da_release(tag: str, nome: str, destino: Path) -> str:
    """Baixa <nome> da release <tag>. Devolve a origem usada; erro -> ErroBraia(30)."""
    destino.parent.mkdir(parents=True, exist_ok=True)
    base = (os.environ.get("BRAIA_URL_BASE") or "").rstrip("/")
    tentativas: list[tuple[str, object]] = []
    if base:
        tentativas.append((f"{base}/{tag}/{nome}", lambda: _gravar(_abrir(f"{base}/{tag}/{nome}", limite=1800), destino)))
    else:
        if _TOKEN:
            tentativas.append((f"API do GitHub ({REPOSITORIO}, {tag}, {nome}; credencial do instalador)",
                               lambda: _pela_api(tag, nome, destino)))
        publico = f"https://github.com/{REPOSITORIO}/releases/download/{tag}/{nome}"
        tentativas.append((publico, lambda: _gravar(_abrir(publico, limite=1800), destino)))
        gh = shutil.which("gh")
        if gh:
            def pelo_gh() -> None:
                r = subprocess.run([gh, "release", "download", tag, "--repo", REPOSITORIO, "--pattern", nome, "--dir",
                                    str(destino.parent), "--clobber"], stdin=subprocess.DEVNULL, capture_output=True,
                                   text=True, timeout=1800, env=limpar_env_filho(dict(os.environ)))
                if r.returncode != 0:
                    raise ErroBraia((r.stderr or r.stdout or "").strip()[-300:] or f"gh terminou com codigo {r.returncode}")
                baixado = destino.parent / nome
                if baixado != destino:
                    os.replace(baixado, destino)

            tentativas.append((f"gh release download {tag} --repo {REPOSITORIO} ({nome})", pelo_gh))
    erros = []
    for origem, tentar in tentativas:
        try:
            tentar()        # type: ignore[operator]
            return origem
        except Exception as e:
            erros.append(f"{origem}: {mascarar(str(e))[:200]}")
    raise ErroBraia(f"nao foi possivel baixar {nome} da release {tag}.\n  " + "\n  ".join(erros) +
                    "\n  Confira: a release existe e esta publicada (rascunho so abre para quem tem acesso); ha internet e HTTPS liberado.", 30)
