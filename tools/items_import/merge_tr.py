"""Junta as saídas validadas de /mnt/project-files/itens_tr/out/ no projeto.

- Lotes nNN (nomes): translations/pt.json, seção items, chave items/<id>/name
  (nome manual já existente vence).
- Lotes pNNN/sNNN (descrições): translations/items/pt.json, segments[hash].
Idempotente. Uso: python3 -I tools/items_import/merge_tr.py <pasta itens_tr> <raiz do projeto>
"""
import json, os, subprocess, sys

tr, root = sys.argv[1], sys.argv[2]
names = {'pf2e': {}, 'sf2e': {}}
segs = {'pf2e': {}, 'sf2e': {}}
skipped = []
for f in sorted(os.listdir(os.path.join(tr, 'batches'))):
    b = f[:-5]
    out = os.path.join(tr, 'out', b + '.pt.json')
    if not os.path.exists(out):
        continue
    if subprocess.run([sys.executable, '-I', os.path.join(tr, 'validate.py'), os.path.join(tr, 'batches', f), out],
                      capture_output=True).returncode != 0:
        skipped.append(b)
        continue
    batch = json.load(open(os.path.join(tr, 'batches', f)))['segments']
    done = json.load(open(out))
    for h, v in batch.items():
        pt = done.get(h)
        if not isinstance(pt, str) or not pt.strip():
            continue
        if b.startswith('n'):
            for ctx in v.get('context', []):
                sysid, _, path = ctx.partition(':')
                if sysid in names:
                    names[sysid][path] = pt
        else:
            segs['pf2e' if b.startswith('p') else 'sf2e'][h] = pt

for s in ('pf2e', 'sf2e'):
    p = os.path.join(root, 'games', s, 'translations', 'pt.json')
    t = json.load(open(p))
    items = t.setdefault('items', {})
    added = 0
    for k, v in names[s].items():
        if k not in items:
            items[k] = v
            added += 1
    json.dump(t, open(p, 'w'), ensure_ascii=False, separators=(',', ':'))
    q = os.path.join(root, 'games', s, 'translations', 'items', 'pt.json')
    m = json.load(open(q))
    m['segments'].update(segs[s])
    m['segments'] = dict(sorted(m['segments'].items()))
    json.dump(m, open(q, 'w'), ensure_ascii=False, separators=(',', ':'))
    print(f'{s}: nomes +{added}, descrições {len(m["segments"])} segmentos')
if skipped:
    print('lotes reprovados no validador (fora):', ' '.join(skipped))
