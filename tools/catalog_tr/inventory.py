"""Inventário dos textos exibidos dos catálogos (já adaptados pelo app).

Uso: python3 -I tools/catalog_tr/inventory.py <display.json> <saida_segmentos.json>

Cada texto exibido (nome, resumo, descrição, rótulo, célula de tabela,
efeito manual) é dividido em linhas; cada linha é um segmento, identificado
pelo hash SHA-1 do texto em inglês. Identificadores técnicos não entram.
Mesmo campo/regras usados em lib/games/catalog_translation.dart.
"""
import hashlib, json, re, sys

DISPLAY_KEYS = {'name', 'summary', 'text', 'description', 'label', 'prompt', 'title', 'heritageLabel', 'subclassLabel', 'progression', 'note', 'trigger', 'requirements', 'frequency'}
SKIP_KEYS = {'grants', 'prereqs', 'traits', 'key', 'id', 'source', 'aliases', 'creatureTraits', 'languages', 'additionalLanguages', 'boostSlots', 'flawSlots',
             'boosts', 'flaws', 'featIds', 'classFeatIds', 'ancestryIds', 'classIds', 'heritageIds', 'when', 'condition', 'values', 'slug', 'groups', 'rarity',
             'category', 'kind', 'actions', 'vision', 'size', 'fields', 'keyAttributes', 'keyAttribute', 'saveRanks', 'otherRanks', 'proficiencyRanks',
             'defenseRanks', 'inputDefaults', 'skillChoices', 'trainedSkills', 'featLevels', 'grantedActions', 'situational', 'abilities', 'naturalAttacks',
             'traitsGranted', 'armorProficiencies', 'weaponProficiencies', 'prereq', 'key', 'autoManifestations', 'legacySubclasses', 'features', 'spellcasting',
             'startingSpells', 'focus'}

def eligible(s):
    s = s.strip()
    if not s or not re.search(r'[A-Za-z]{2,}', s):
        return False
    if re.fullmatch(r'[a-z0-9_\-.:]+', s):  # identificador
        return False
    return True

def hkey(s):
    return hashlib.sha1(s.encode('utf-8')).hexdigest()[:16]

def walk(node, path, out, display=False):
    if isinstance(node, dict):
        for k, v in node.items():
            if k in SKIP_KEYS:
                continue
            walk(v, path + [k], out, display or k in DISPLAY_KEYS or k == 'rows' or k == 'manual')
    elif isinstance(node, list):
        for i, v in enumerate(node):
            seg = v.get('id', i) if isinstance(v, dict) else i
            walk(v, path + [str(seg)], out, display)
    elif isinstance(node, str) and display:
        for line in node.split('\n'):
            line = line.strip()
            if eligible(line):
                out.append((line, '/'.join(path)))

def main():
    data = json.load(open(sys.argv[1]))
    occ = []
    per_cat = {}
    for sec in ['ancestries', 'backgrounds', 'classes', 'catalogFeats', 'deities']:
        o = []
        walk(data.get(sec) or [], [sec], o)
        per_cat[sec] = o
        occ += o
    segs = {}
    for text, path in occ:
        h = hkey(text)
        e = segs.setdefault(h, {'en': text, 'paths': [], 'words': len(text.split())})
        if len(e['paths']) < 5:
            e['paths'].append(path)
    stats = {sec: {'occurrences': len(o), 'unique': len({t for t, _ in o}), 'words': sum(len(t.split()) for t in {t for t, _ in o})} for sec, o in per_cat.items()}
    json.dump({'segments': segs, 'stats': stats}, open(sys.argv[2], 'w'), ensure_ascii=False)
    print(json.dumps(stats, indent=1), 'unique total', len(segs), 'words', sum(e['words'] for e in segs.values()))

main()
