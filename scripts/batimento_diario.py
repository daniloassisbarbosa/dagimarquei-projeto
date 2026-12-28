#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
batimento_diario.py — BACKUP do keep-alive (Capítulo 10, decisão 11/12/2026).
Chama a RPC demo_batimento_diario() no Supabase do projeto (agendamento
fictício diário na casa de teste — Navalha Nobre). O disparo PRINCIPAL é
o cron-job.org externo (guia docs/19); este script é a rede de reserva.

Lê URL e chave PUBLICÁVEL de web/config.js — nada sensível é impresso.
Seguro de rodar quantas vezes quiser: a RPC é idempotente no mesmo dia.
"""
import json, re, sys, urllib.parse, urllib.request, urllib.error

CFG = '/home/z/my-project/download/dagimarquei-mvp/web/config.js'

def main():
    s = open(CFG, encoding='utf-8').read()
    url = re.search(r'SUPABASE_URL\s*:\s*"([^"]+)"', s)
    key = re.search(r'SUPABASE_ANON_KEY\s*:\s*"([^"]+)"', s)
    if not url or not key:
        print('ERRO: config.js sem SUPABASE_URL/SUPABASE_ANON_KEY')
        return 1
    alvo = (url.group(1).rstrip('/') +
            '/rest/v1/rpc/demo_batimento_diario?apikey=' + urllib.parse.quote(key.group(1)))
    req = urllib.request.Request(alvo, data=b'{}', method='POST',
                                 headers={'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            corpo = r.read().decode('utf-8', 'replace')
            print('HTTP', r.status, '|', corpo[:300])
            try:
                j = json.loads(corpo)
                return 0 if (j.get('ok') is True) else 1
            except Exception:
                return 1
    except urllib.error.HTTPError as e:
        print('HTTP', e.code, '|', e.read().decode('utf-8', 'replace')[:300])
        return 1
    except Exception as e:
        print('ERRO:', e)
        return 1

if __name__ == '__main__':
    sys.exit(main())
