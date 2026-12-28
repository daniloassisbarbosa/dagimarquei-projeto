#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Sonda ao vivo pós-publicação das rodadas docs/34 + docs/35 (24/12/2026).

Verifica, contra https://dagimarquei.vercel.app e o Supabase do projeto:
1. MD5 de painel.html / barbearia.html / sw.js ao vivo == árvore local (v14)
2. sw.js ao vivo com CACHE = dagi-v14
3. RPCs novas dos SQLs 31/32/33 existem e estão revogadas do anon (401 42501)
4. Marcas das duas rodadas presentes nos HTMLs ao vivo
5. Batimento diário vivo (ja_existia/criado = idempotência)
"""
import hashlib
import io
import json
import re
import urllib.request

BASE = "https://dagimarquei.vercel.app/"
LOCAL = "/home/z/my-project/download/dagimarquei-mvp/web/"
CFG = "/home/z/my-project/download/dagimarquei-mvp/web/config.js"

PAINEL_MARCAS = [
    "Par antes/depois", "Programa de pontos", "Aniversariantes", "Inativos",
    "Sinal via Pix", "QR do agendamento", "Exportar CSV", "Sinal Pix recebido",
]
SITE_MARCAS = [
    "Trabalhos da casa", "antes e depois de verdade", "Garanta a vaga",
    "Fidelidade",
]
RPCS = [
    ("painel_ad_listar", "31"),
    ("painel_fidelidade_config_obter", "32"),
    ("painel_aniversariantes", "32"),
    ("painel_sinal_pix_config_obter", "33"),
    ("painel_clientes_inativos", "33"),
]

verdes, vermelhos = [], []


def check(ok, rotulo):
    (verdes if ok else vermelhos).append(rotulo)


def baixar(url):
    req = urllib.request.Request(url, headers={"User-Agent": "dagi-sonda/1"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return r.read()


def main():
    # 1. MD5 das telas
    for nome in ("painel.html", "barbearia.html", "sw.js"):
        vivo = baixar(BASE + nome)
        with io.open(LOCAL + nome, "rb") as f:
            local = f.read()
        md5v = hashlib.md5(vivo).hexdigest()
        md5l = hashlib.md5(local).hexdigest()
        check(md5v == md5l, "%s MD5 vivo=%s… local=%s… %s"
              % (nome, md5v[:8], md5l[:8], "IGUAL" if md5v == md5l else "DIFERENTE"))

    # 2. versão do sw
    sw = baixar(BASE + "sw.js").decode("utf-8", "replace")
    m = re.search(r"var CACHE = '([^']+)'", sw)
    ver = m.group(1) if m else "?"
    check(ver == "dagi-v14", "sw.js CACHE=%s (esperado dagi-v14)" % ver)

    # 3. RPCs anon -> 42501 régua (SQL rodado); PGRST202 = não rodou
    with io.open(CFG, "r", encoding="utf-8") as f:
        cfg = f.read()
    url_supa = re.search(r'SUPABASE_URL: *"([^"]+)"', cfg).group(1)
    key = re.search(r'SUPABASE_ANON_KEY: *"([^"]+)"', cfg).group(1)
    for fn, sql in RPCS:
        req = urllib.request.Request(
            url_supa + "/rest/v1/rpc/" + fn,
            data=b"{}",
            headers={
                "apikey": key, "Authorization": "Bearer " + key,
                "Content-Type": "application/json",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                corpo, code = r.read().decode("utf-8", "replace"), r.status
        except urllib.error.HTTPError as e:
            corpo, code = e.read().decode("utf-8", "replace"), e.code
        recusado = code in (401, 403) and "42501" in corpo
        check(recusado, "RPC %s (SQL %s) anon -> HTTP %s %s"
              % (fn, sql, code, "42501 régua OK" if recusado else corpo[:90]))

    # 4. marcas nas telas ao vivo
    painel_vivo = baixar(BASE + "painel.html").decode("utf-8", "replace")
    site_vivo = baixar(BASE + "barbearia.html").decode("utf-8", "replace")
    for mtxt in PAINEL_MARCAS:
        check(mtxt in painel_vivo, "painel ao vivo: «%s»" % mtxt)
    for mtxt in SITE_MARCAS:
        check(mtxt in site_vivo, "site ao vivo: «%s»" % mtxt)

    # 5. batimento diário
    req = urllib.request.Request(
        url_supa + "/rest/v1/rpc/demo_batimento_diario", data=b"{}",
        headers={
            "apikey": key, "Authorization": "Bearer " + key,
            "Content-Type": "application/json",
        }, method="POST",
    )
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            bat = json.loads(r.read().decode("utf-8", "replace"))
        acao = bat.get("acao", "?")
        check(acao in ("ja_existia", "criado"), "batimento diário -> %s" % acao)
    except Exception as ex:  # noqa: BLE001
        check(False, "batimento diário -> ERRO %s" % ex)

    print("=== SONDA RODADAS docs/34 + docs/35 — %d/%d VERDES ==="
          % (len(verdes), len(verdes) + len(vermelhos)))
    for v in verdes:
        print("  OK  " + v)
    for r in vermelhos:
        print("  AUSENTE  " + r)
    return 0 if not vermelhos else 1


if __name__ == "__main__":
    raise SystemExit(main())
