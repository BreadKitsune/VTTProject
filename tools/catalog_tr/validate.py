"""Confere uma tradução de lote: todos os segmentos, tokens protegidos iguais.

Uso: python3 -I tools/catalog_tr/validate.py <lote.json> <lote.pt.json>
Protegidos: números, dados (1d6), sinais (+2), sintaxe do Foundry
(@Check[...], @UUID[...], [[...]], {actor|...}), marcadores ⟦n⟧.
Sai com código 1 e lista os problemas se algo falhar.
"""
import json, re, sys
from collections import Counter

TECH = re.compile(r'@\w+\[[^\]]*\](?:\{[^}]*\})?|\[\[[^\]]*\]\]|\{(?:actor|item)\|[^}]*\}|⟦\d+⟧')
NUM = re.compile(r'(?<![\w])[+\-−]?\d+(?:[.,]\d+)?(?:d\d+)?')

def tokens(s):
    tech = Counter(TECH.findall(s))
    rest = TECH.sub(' ', s)
    nums = Counter(n.replace('−', '-').replace(',', '.') for n in NUM.findall(rest))
    return tech, nums

def check(en, pt):
    probs = []
    if not isinstance(pt, str) or not pt.strip():
        return ['vazio']
    te, ne = tokens(en)
    tp, np_ = tokens(pt)
    if te != tp:
        probs.append(f'sintaxe técnica difere: {dict(te - tp)} / {dict(tp - te)}')
    if ne != np_:
        probs.append(f'números diferem: faltam {dict(ne - np_)}, sobram {dict(np_ - ne)}')
    return probs

def main():
    src = json.load(open(sys.argv[1]))['segments']
    tr = json.load(open(sys.argv[2]))
    tr = tr.get('segments', tr)
    bad = 0
    for h, e in src.items():
        p = check(e['en'], tr.get(h))
        if p:
            bad += 1
            print(h, '|', e['en'][:90], '|', '; '.join(p))
    extra = set(tr) - set(src)
    if extra:
        print('hashes que não são do lote:', len(extra))
    print(f'{len(src) - bad}/{len(src)} ok')
    sys.exit(1 if bad or extra else 0)

main()
