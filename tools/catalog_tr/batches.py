"""Divide os segmentos em lotes para tradução (piloto primeiro).

Uso: python3 -I tools/catalog_tr/batches.py <segmentos.json> <display.json> <pasta_saida> [palavras_por_lote]
Pula segmentos que já estão na memória (<pasta_saida>/../memory.json).
"""
import json, os, sys

segs = json.load(open(sys.argv[1]))['segments']
display = json.load(open(sys.argv[2]))
out_dir = sys.argv[3]
size = int(sys.argv[4]) if len(sys.argv) > 4 else 5000
os.makedirs(out_dir, exist_ok=True)
mem_path = os.path.join(os.path.dirname(out_dir.rstrip('/')), 'memory.json')
memory = json.load(open(mem_path))['segments'] if os.path.exists(mem_path) else {}

pilot_feats = set()
for f in display['catalogFeats']:
    if set(f.get('ancestryIds') or []) & {'anao', 'animal_desperto'} or 'alchemist' in (f.get('classIds') or []):
        pilot_feats.add(f['id'])
def owner(path):
    p = path.split('/')
    return '/'.join(p[:2])
def is_pilot(o):
    return o in ('ancestries/anao', 'ancestries/animal_desperto', 'classes/alchemist', 'backgrounds/academy_dropout') or (o.startswith('catalogFeats/') and o.split('/')[1] in pilot_feats)

NAME_KEYS = ('name', 'label', 'title', 'heritageLabel', 'subclassLabel')
def is_name(e):
    return any(p.rsplit('/', 1)[-1] in NAME_KEYS for p in e['paths'])

# Fase 1: nomes e rótulos (viram glossário para a prosa das fases seguintes).
names = [h for h, e in segs.items() if h not in memory and is_name(e)]
name_set = set(names)
groups = {}
for h, e in segs.items():
    if h in memory or h in name_set:
        continue
    o = owner(e['paths'][0])
    groups.setdefault(o, []).append(h)
order = sorted(groups, key=lambda o: (not is_pilot(o), o.split('/')[0] != 'ancestries', o))
batches, cur, words, pilot = [], [], 0, []
for o in order:
    if is_pilot(o):
        pilot += groups[o]
        continue
    for h in groups[o]:
        cur.append(h)
        words += segs[h]['words']
    if words >= size:
        batches.append(cur); cur, words = [], 0
if cur:
    batches.append(cur)
def write(name, hs):
    json.dump({'batch': name, 'segments': {h: {'en': segs[h]['en'], 'context': segs[h]['paths'][:2]} for h in hs}},
              open(os.path.join(out_dir, f'{name}.json'), 'w'), ensure_ascii=False, indent=0)
for i in range(0, len(names), 2000):
    write(f'a{i // 2000 + 1:02d}_nomes', names[i:i + 2000])
for i in range(0, len(pilot), 200):
    write(f'b000_piloto_{i // 200 + 1}', pilot[i:i + 200])
for i, b in enumerate(batches, 1):
    write(f'b{i:03d}', b)
print('nomes', len(names), '; piloto', len(pilot), 'segmentos', sum(segs[h]['words'] for h in pilot), 'palavras; lotes', len(batches))
