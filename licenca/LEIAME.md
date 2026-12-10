# Chaves públicas da Braia

- `publica.jwk.json`: chave pública Ed25519 do serviço de licenças (o instalador confere o token de licença sem internet). A privada fica só no secret `LICENCA_CHAVE_PRIVADA` do Worker.
- `skills-assinatura-publica.pem`: chave pública Ed25519 que confere `manifesto.sig` dos pacotes de skills. A privada fica só no secret `SKILLS_ASSINATURA_CHAVE` do repositório de skills.

Gerado em 10/12/2026. Trocar as duas juntas com as privadas, nunca só uma.
