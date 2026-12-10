"""Exporta a memória de tradução para o app.

Uso: python3 -I tools/catalog_tr/export.py <memory.json> <segments.json> <saida.json> [idioma]

Só entram os hashes que existem no inventário atual (segments.json), para o
asset não carregar traduções de textos que saíram dos catálogos. O meta
registra as contagens e a origem, para conferência.
"""
import collections, json, sys

mem = json.load(open(sys.argv[1]))['segments']
inv = json.load(open(sys.argv[2]))['segments']
lang = sys.argv[4] if len(sys.argv) > 4 else 'pt'
segs, origins = {}, collections.Counter()
for h in sorted(inv):
    e = mem.get(h)
    if e and e.get('pt') and e.get('en') == inv[h]['en']:
        segs[h] = e['pt']
        o = e.get('origin', 'agente')
        origins['glossario' if o == 'glossario' else 'nomes' if o.startswith('a') else 'piloto' if 'piloto' in o else 'lotes'] += 1
out = {'meta': {'format': 1, 'language': lang, 'hash': 'sha1[:16] da linha em inglês (sem espaços nas pontas)',
                'segments': len(segs), 'inventory': len(inv), 'origins': dict(origins)},
       'segments': segs}
json.dump(out, open(sys.argv[3], 'w'), ensure_ascii=False, separators=(',', ':'))
print(json.dumps(out['meta'], ensure_ascii=False))
