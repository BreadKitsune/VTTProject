"""Junta traduções validadas na memória (por hash do inglês).

Uso:
  python3 -I tools/catalog_tr/merge.py seed <segmentos.json> <glossario.json> <memory.json>
  python3 -I tools/catalog_tr/merge.py add <lote.json> <lote.pt.json> <memory.json>
"""
import json, os, sys, hashlib

def load(p):
    return json.load(open(p)) if os.path.exists(p) else {'meta': {'format': 1}, 'segments': {}}

mode = sys.argv[1]
mem_path = sys.argv[-1]
mem = load(mem_path)
segs = mem['segments']
if mode == 'seed':
    src = json.load(open(sys.argv[2]))['segments']
    g = json.load(open(sys.argv[3]))['terms']
    n = 0
    for h, e in src.items():
        t = g.get(e['en'])
        if t and h not in segs:
            segs[h] = {'en': e['en'], 'pt': t['pt'], 'origin': 'glossario', **({'review': True} if t.get('review') else {})}
            n += 1
    print('reaproveitados do glossário:', n)
else:
    src = json.load(open(sys.argv[2]))
    tr = json.load(open(sys.argv[3]))
    tr = tr.get('segments', tr)
    for h, e in src['segments'].items():
        if h in tr:
            segs[h] = {'en': e['en'], 'pt': tr[h], 'origin': src['batch']}
    print('memória:', len(segs))
json.dump(mem, open(mem_path, 'w'), ensure_ascii=False, indent=0)
