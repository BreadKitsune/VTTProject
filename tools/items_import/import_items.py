"""Importa os catálogos de itens do Foundry (PF2e/SF2e) para o formato do VTT.

Uso:
  python3 -I tools/items_import/import_items.py <itens-pf2e.json> <itens-sf2e.json> \
      <caracteristicas-itens.json> <regras-itens-recompensas.json>

Saídas (por sistema, em games/<id>/):
  _items.json         índice leve (busca, listas, loja, recompensas). Cada
                      entrada mantém o ID local antigo quando havia
                      correspondência e ganha `uuid` (modelo do Foundry).
  _items_detail.json  carregado sob demanda: descrição original (HTML),
                      tradução comunitária, sistemaOriginal e efeitos.
  translations/pt.json (seção items): nomes PT que faltavam (os manuais do
                      projeto vencem; conflitos vão para o relatório).
Também:
  games/_shared/item_rules.json  traços (EN/PT), tipos, graus e regras de
                                 criação/fabricação/tesouro.
  tools/items_import/relatorio_<id>.json  mapeamento de IDs e conflitos.

Determinístico: rodar de novo com as mesmas entradas gera os mesmos arquivos.
"""
import hashlib, html, json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

# Correções de digitação dos IDs locais e renomeações do remaster (explícitas).
NAME_FIX = {
    'commericial': 'commercial',
    'commerical': 'commercial',
}
EXPLICIT = {
    'pf2e': {
        'oil': 'Oil (1 pint)',
        'chain': 'Chain (10 feet)',
        'ladder_10_ft': 'Ladder (10-foot)',
    },
    'sf2e': {},
}
SUFFIXES = [' (lesser)', ' (minor)', ' (commercial)', ' (low-grade)', ' (standard-grade)']


def norm(s):
    s = (s or '').lower().replace('’', "'").strip()
    for a, b in NAME_FIX.items():
        s = s.replace(a, b)
    return re.sub(r'\s+', ' ', s)


def slug_id(s):
    return re.sub(r'[^a-z0-9]+', '_', (s or '').lower().replace("'", '_').replace('’', '_')).strip('_')


def strip_html(h):
    if not h:
        return ''
    t = re.sub(r'<hr\s*/?>', '\n', h)
    t = re.sub(r'<br\s*/?>|</p>|</li>|</h\d>|</tr>', '\n', t)
    t = re.sub(r'<[^>]+>', '', t)
    t = re.sub(r'@UUID\[[^\]]+\]\{([^}]*)\}', r'\1', t)
    t = re.sub(r'@UUID\[([^\]]+)\]', lambda m: m.group(1).split('.')[-1], t)
    t = re.sub(r'@(Check|Damage|Template)\[((?:[^\[\]]|\[[^\]]*\])+)\](\{([^}]*)\})?', lambda m: m.group(4) or m.group(2).split('|')[0], t)
    t = re.sub(r'\[\[/\w+ ([^\]]*?)\]\](\{([^}]*)\})?', lambda m: m.group(3) or m.group(1), t)
    return html.unescape(t).strip()


def first_sentence(text, mx=200):
    line = next((l.strip() for l in text.split('\n') if l.strip()), '')
    m = re.search(r'[.!?](\s|$)', line)
    s = line if not m else line[:m.start() + 1]
    return s if len(s) <= mx else s[:mx - 1] + '…'


def price_of(system, so):
    """Preço normalizado (menor unidade do sistema) por lote e o tamanho do lote."""
    p = so.get('price') or {}
    v = p.get('value') or {}
    per = int(p.get('per') or 1)
    if not any((v.get(k) or 0) for k in ('pp', 'gp', 'sp', 'cp', 'credits', 'upb')):
        return None, per
    if system == 'pf2e':
        total = (v.get('pp') or 0) * 1000 + (v.get('gp') or 0) * 100 + (v.get('sp') or 0) * 10 + (v.get('cp') or 0)
    else:
        # SF2e: 1 sp interno = 1 crédito. PO/PC/PL não aparecem com valor nos
        # pacotes; se aparecerem, convertem pela mesma tabela (sem arredondar).
        total = (v.get('sp') or 0) + (v.get('credits') or 0) + (v.get('gp') or 0) * 10 + (v.get('pp') or 0) * 100 + (v.get('cp') or 0) / 10
    if isinstance(total, float) and total.is_integer():
        total = int(total)
    return total, per


def bulk_text(so):
    b = (so.get('bulk') or {}).get('value')
    if b is None:
        return ''
    if b == 0:
        return '0'
    if abs(b - 0.1) < 1e-9:
        return 'L'
    return str(int(b)) if float(b).is_integer() else str(b)


def kind_of(tipo, traits):
    if tipo in ('weapon', 'armor', 'shield'):
        return tipo
    if tipo in ('consumable', 'ammo'):
        return 'consumable'
    return 'gear'


def category_of(system, tipo, traits, so):
    t = set(traits)
    usage = ((so.get('usage') or {}).get('value') or '')
    if tipo == 'weapon':
        return 'Grenades' if system == 'sf2e' and 'grenade' in t else 'Weapons'
    if tipo == 'armor':
        return 'Armor'
    if tipo == 'shield':
        return 'Shields'
    if tipo == 'ammo':
        return 'Ammunition'
    if tipo == 'treasure':
        return 'Treasure'
    if system == 'pf2e':
        if 'alchemical' in t:
            return 'Alchemical Items'
        if tipo == 'consumable':
            return 'Wands' if 'wand' in t else 'Consumables'
        if 'staff' in t:
            return 'Staves'
        if 'wand' in t:
            return 'Wands'
        if 'rune' in t:
            return 'Runes'
        if 'cursed' in t:
            return 'Cursed Items'
        if 'intelligent' in t:
            return 'Intelligent Items'
        if 'artifact' in t:
            return 'Artifacts'
        if usage.startswith('worn') or 'invested' in t:
            return 'Worn Items'
        if 'magical' in t and usage.startswith('held'):
            return 'Held Items'
        return 'Adventuring Gear'
    if 'augmentation' in t or 'cybernetic' in t:
        return 'Augmentations'
    if 'upgrade' in t:
        return 'Upgrades'
    if 'solarian' in t:
        return 'Solarian Crystals'
    if 'healing' in t or 'medical' in t or 'medicine' in t:
        return 'Medical Items'
    if 'magical' in t and 'tech' not in t:
        return 'Magic Items'
    return 'Adventuring Gear'


# Categorias fora do compêndio (pedido do José, 14/12): só o que pesa no
# combate fica (armas, armaduras, consumíveis, melhorias...). Equipamento de
# aventura, serviços e afins saem; no SF2e também segurança, itens virtuais e
# peças de nave (as naves terão um sistema próprio no futuro).
DROPPED_CATEGORIES = {
    'pf2e': {'Adventuring Gear', 'Services', 'Structures', 'Materials', 'Assistive Items'},
    'sf2e': {'Adventuring Gear', 'Services', 'Security Systems', 'Virtual Items', 'Precious Materials', 'Starship Upgrades',
             'Battle Stations', 'Expansion Bays', 'Starship Drones', 'Starship Frames', 'Starship Weapons'},
}

NEW_CATEGORIES = {
    'Ammunition': ('Ammunition', 'Munição', 'Ammunition sold in lots; the price covers the whole lot.', 'Munição vendida em lotes; o preço vale para o lote inteiro.'),
    'Treasure': ('Treasure', 'Tesouros', 'Gems, art objects and coins; count as currency in rewards.', 'Gemas, obras de arte e moedas; contam como moeda nas recompensas.'),
}


def damage_text(so):
    d = so.get('damage') or {}
    if not d.get('die'):
        return ''
    t = (d.get('damageType') or '')[:1].upper()
    return f"{d.get('dice') or 1}{d.get('die')}{(' ' + t) if t else ''}"


def main():
    pf, sf, chars_f, rules_f = sys.argv[1:5]
    chars = json.load(open(chars_f, encoding='utf-8'))
    rules = json.load(open(rules_f, encoding='utf-8'))

    shared = {
        'tipos': chars['tipos'], 'raridades': chars['raridades'], 'grausSF2e': chars['grausSF2e'],
        'campos': chars['campos'], 'fontes': chars['fontes'],
        'traits': {s: {k: {kk: v[kk] for kk in ('nomeEn', 'nomePtBr', 'descricaoEn', 'descricaoPtBr') if v.get(kk)} for k, v in t.items()}
                   for s, t in chars['tracosPorSistema'].items()},
        'rules': rules,
        'licencaTraducao': chars['licencaTraducao'],
    }
    os.makedirs(os.path.join(ROOT, 'games', '_shared'), exist_ok=True)
    json.dump(shared, open(os.path.join(ROOT, 'games', '_shared', 'item_rules.json'), 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))

    for system, path in (('pf2e', pf), ('sf2e', sf)):
        src = json.load(open(path, encoding='utf-8'))
        foundry = src['itens']
        local_path = os.path.join(ROOT, 'games', system, '_items.json')
        local = json.load(open(local_path, encoding='utf-8'))
        # Rodar de novo: parte do índice local anterior à importação.
        items_in = [i for i in local['items'] if i.get('src') != 'foundry']
        tr_path = os.path.join(ROOT, 'games', system, 'translations', 'pt.json')
        tr = json.load(open(tr_path, encoding='utf-8'))
        tr_items = tr.setdefault('items', {})

        by_name = {}
        by_slug = {}
        for uuid in sorted(foundry):
            v = foundry[uuid]
            by_name.setdefault(norm(v['nomeEn']), []).append(uuid)
            by_slug.setdefault(slug_id(v['sistemaOriginal'].get('slug') or v['nomeEn']), []).append(uuid)

        used = {}
        report = {'sistema': system, 'fonte': src['fonte'], 'correspondencias': {}, 'semCorrespondencia': [], 'conflitosId': [],
                  'conflitosPreco': [], 'conflitosNome': [], 'efeitosPendentes': [], 'precoAusente': []}

        def find(item, loose=False):
            exp = EXPLICIT[system].get(item['id'])
            cands = []
            if exp:
                cands = by_name.get(norm(exp), [])
            if not cands:
                cands = by_name.get(norm(item['name']), [])
            if not cands:
                cands = by_slug.get(item['id'], []) or by_slug.get(slug_id(norm(item['name'])), [])
            if not cands and loose:
                for suf in SUFFIXES:
                    cands = by_name.get(norm(item['name']) + suf, [])
                    if cands:
                        break
            return cands

        # 1ª passada: nome exato, explícito ou slug. 2ª: sufixos do remaster
        # (Lesser/Minor/Commercial) só para quem ficou sem par.
        pre = {}
        for item in items_in:
            c = [x for x in find(item) if x not in pre.values()]
            if c:
                pre[item['id']] = c[0]
        for item in items_in:
            if item['id'] not in pre:
                c = [x for x in find(item, loose=True) if x not in pre.values()]
                if c:
                    pre[item['id']] = c[0]

        out = []
        for item in items_in:
            item = {k: v for k, v in item.items() if k not in ('uuid', 'traitIds', 'per', 'grade', 'priceUnknown', 'effectsPending', 'tipo', 'src', 'vttOwn', 'consumable', 'treasure')}
            cands = [pre[item['id']]] if item['id'] in pre else []
            if not cands:
                taken = [c for c in find(item, loose=True) if c in pre.values()]
                if taken:
                    report['conflitosId'].append({'idLocal': item['id'], 'uuid': taken[0], 'jaUsadoPor': next(k for k, v in pre.items() if v == taken[0])})
                item['src'] = 'vtt'
                item['vttOwn'] = True
                report['semCorrespondencia'].append({'id': item['id'], 'nome': item['name'], 'nave': bool(item.get('starship'))})
                out.append(item)
                continue
            uuid = cands[0]
            many = find(item)
            if len(many) > 1:
                report['conflitosId'].append({'idLocal': item['id'], 'candidatos': many, 'escolhido': uuid})
            used[uuid] = item['id']
            report['correspondencias'][item['id']] = uuid
            out.append(enrich(system, item, uuid, foundry[uuid], report, tr_items))

        ids = {i['id'] for i in out}
        for uuid in sorted(foundry):
            if uuid in used:
                continue
            v = foundry[uuid]
            base = slug_id(v['sistemaOriginal'].get('slug') or v['nomeEn']) or slug_id(uuid)
            nid = base if base not in ids else f"{base}_{uuid.split('.')[-1][:6].lower()}"
            ids.add(nid)
            item = {'id': nid, 'name': v['nomeEn']}
            used[uuid] = nid
            out.append(enrich(system, item, uuid, v, report, tr_items, new=True))

        out = [i for i in out if i.get('category') not in DROPPED_CATEGORIES[system]]
        kept = {i.get('uuid') for i in out}
        cats = [c for c in local['categories'] if c['id'] not in DROPPED_CATEGORIES[system]]
        local['categories'] = cats
        have = {c['id'] for c in cats}
        for i in out:
            c = i.get('category')
            if c and c not in have and c in NEW_CATEGORIES:
                en, pt, den, dpt = NEW_CATEGORIES[c]
                cats.append({'id': c, 'name': en, 'description': den})
                tr_items[f'categories/{c}/name'] = pt
                tr_items[f'categories/{c}/description'] = dpt
                have.add(c)
        local['items'] = out
        local['meta'] = {'release': src['fonte']['release'], 'sha256': src['fonte']['sha256'], 'formato': src['versaoFormato'],
                         'atribuicao': src['atribuicao'], 'revisaoTraducao': src['revisaoTraducaoComunitaria']}
        json.dump(local, open(local_path, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))

        detail = {}
        for uuid in sorted(foundry):
            if uuid not in kept:
                continue
            v = foundry[uuid]
            so = dict(v['sistemaOriginal'])
            desc = (so.pop('description', None) or {}).get('value')
            pt = v.get('ptBR') or {}
            detail[uuid] = {
                'descEn': desc,
                'descPt': pt.get('descricaoHtml'),
                'estadoPt': pt.get('estadoDescricao'),
                'resumoPt': pt.get('resumoFicha'),
                'origemNomePt': pt.get('origemNome'),
                'precoNormalizado': v.get('precoNormalizado'),
                'efeitos': v.get('efeitosOriginais') or [],
                'sistemaOriginal': so,
            }
        json.dump({'meta': local['meta'], 'items': detail}, open(os.path.join(ROOT, 'games', system, '_items_detail.json'), 'w', encoding='utf-8'),
                  ensure_ascii=False, separators=(',', ':'))
        json.dump(tr, open(tr_path, 'w', encoding='utf-8'), ensure_ascii=False, separators=(',', ':'))

        report['totais'] = {'foundry': len(foundry), 'locaisAntes': len(items_in), 'correspondidos': len(report['correspondencias']),
                            'locaisProprios': len(report['semCorrespondencia']), 'novos': len(out) - len(items_in), 'final': len(out)}
        json.dump(report, open(os.path.join(ROOT, 'tools', 'items_import', f'relatorio_{system}.json'), 'w', encoding='utf-8'), ensure_ascii=False, indent=1)
        print(system, json.dumps(report['totais']), 'conflitosPreco', len(report['conflitosPreco']), 'conflitosNome', len(report['conflitosNome']),
              'conflitosId', len(report['conflitosId']), 'efeitosPendentes', len(report['efeitosPendentes']))


def enrich(system, item, uuid, v, report, tr_items, new=False):
    so = v['sistemaOriginal']
    traits = [str(t) for t in ((so.get('traits') or {}).get('value') or [])]
    rarity = (so.get('traits') or {}).get('rarity') or 'common'
    tipo = v['tipo']
    price, per = price_of(system, so)
    item['uuid'] = uuid
    item['src'] = 'foundry' if new else 'local'
    item['tipo'] = tipo
    item['traitIds'] = traits
    item['rarity'] = rarity
    lvl = int(((so.get('level') or {}).get('value')) or 0)
    if new:
        item['category'] = category_of(system, tipo, traits, so)
        item['subcategory'] = ''
        item['kind'] = kind_of(tipo, traits)
        item['level'] = lvl
        item['bulk'] = bulk_text(so)
        item['traits'] = [t.replace('-', ' ').title() for t in traits]
        item['usage'] = ((so.get('usage') or {}).get('value') or '')
        item['damage'] = damage_text(so)
        ac = so.get('acBonus')
        item['ac'] = ac if isinstance(ac, int) and tipo == 'armor' else None
        base = so.get('baseItem')
        item['baseId'] = base.replace('-', '_') if isinstance(base, str) and base else None
        item['summary'] = first_sentence(strip_html((so.get('description') or {}).get('value')))
    elif item.get('level') in (None, 0) and lvl:
        item['level'] = lvl
    old = item.get('price')
    if price is None:
        item['priceUnknown'] = True
        report['precoAusente'].append(item['id'])
        if new:
            item['price'] = None
            item['priceText'] = ''
    else:
        # Conflito: o preço local (que bate com o priceText) vence; o do
        # Foundry fica guardado para avaliação, sem troca silenciosa.
        if not new and old is not None and old != price:
            report['conflitosPreco'].append({'id': item['id'], 'local': old, 'foundry': price, 'por': per})
            item['priceFoundry'] = price
        else:
            item['price'] = price
        item.setdefault('priceText', '')
    if per > 1:
        item['per'] = per
    if so.get('grade'):
        item['grade'] = so['grade']
    if tipo in ('consumable', 'ammo') or 'consumable' in traits:
        item['consumable'] = True
    if tipo == 'treasure':
        item['treasure'] = True
    if so.get('rules'):
        item['effectsPending'] = True
        report['efeitosPendentes'].append({'id': item['id'], 'uuid': uuid, 'regras': [r.get('key') for r in so['rules'] if isinstance(r, dict)]})
    if new and isinstance(so.get('capacity'), (int, float)) or tipo == 'backpack':
        cap = (so.get('bulk') or {}).get('capacity')
        if cap:
            item['capacity'] = cap
    pt = (v.get('ptBR') or {}).get('nome')
    key = f"items/{item['id']}/name"
    if pt:
        cur = tr_items.get(key)
        if cur is None:
            tr_items[key] = pt
        elif cur != pt:
            report['conflitosNome'].append({'id': item['id'], 'projeto': cur, 'pacote': pt, 'origem': (v.get('ptBR') or {}).get('origemNome')})
    return item


main()
