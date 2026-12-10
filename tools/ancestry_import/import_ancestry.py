#!/usr/bin/env python3
"""Importa uma planilha de ancestralidade (modelo VTT) para o formato do app.

Uso (na pasta Projeto):
    python tools/ancestry_import/import_ancestry.py planilha.xlsx [--overlay overlays/<id>.json]

Entrada:
  * a planilha (abas Ancestralidade, Herancas, Atributos, Proficiencias,
    Habilidades, Talentos e, opcionais, Tamanhos, Deslocamentos,
    Ataques_Naturais), em português;
  * a camada (overlay) com os nomes e textos originais em inglês e a mecânica
    estruturada de cada registro, pelo ID da planilha.

Saída:
  * games/<sistema>/ancestries/<id>.json  (original em inglês + mecânica);
  * as traduções PT da planilha em games/<sistema>/translations/pt.json
    (seção "system", chaves ancestries/<id>/...);
  * um relatório de inconsistências no terminal.

Requer openpyxl (pip install openpyxl). Linhas vazias são ignoradas, mesmo
entre registros. Os IDs da planilha são os identificadores internos.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
import unicodedata
from pathlib import Path

try:
    import openpyxl
except ImportError:  # pragma: no cover
    sys.exit('Instale o openpyxl: pip install openpyxl')

ROOT = Path(__file__).resolve().parents[2]
FT_TO_M = 1.5 / 5  # 5 pés = 1,5 m (equivalência de jogo)

# ---------------------------------------------------------------- normalização


def clean(v) -> str:
    """Texto sem tabulações/espaços sobrando (preserva quebras de parágrafo)."""
    if v is None:
        return ''
    s = str(v).replace('\t', ' ').replace('\r', '')
    lines = [re.sub(r'[  ]+', ' ', l).strip() for l in s.split('\n')]
    out = '\n'.join(lines)
    return re.sub(r'\n{3,}', '\n\n', out).strip()


def fold(s: str) -> str:
    """Sem acentos e minúsculo (para comparar e buscar)."""
    s = unicodedata.normalize('NFKD', clean(s)).encode('ascii', 'ignore').decode()
    return re.sub(r'\s+', ' ', s.lower()).strip()


def slug(s: str) -> str:
    return re.sub(r'[^a-z0-9]+', '_', fold(s)).strip('_')


def num(v):
    """Número guardado como texto ("6", "6,5", "20 ft") ou None."""
    if v is None or v == '':
        return None
    if isinstance(v, (int, float)):
        return v
    m = re.search(r'-?\d+(?:[.,]\d+)?', str(v))
    if not m:
        return None
    x = float(m.group().replace(',', '.'))
    return int(x) if x.is_integer() else x


def to_m(value, unit: str | None):
    if value is None:
        return None
    u = fold(unit or 'm')
    if u in ('ft', 'pes', 'pe', 'feet', 'foot', "'"):
        value = value * FT_TO_M
    value = round(value, 2)
    return int(value) if float(value).is_integer() else value


def split_list(v) -> list[str]:
    return [clean(x) for x in re.split(r'[;,]', clean(v)) if clean(x)]


TRAITS = {
    'anao': 'Dwarf', 'humanoide': 'Humanoid', 'incomum': 'Uncommon', 'raro': 'Rare', 'unico': 'Unique',
    'comum': 'Common', 'fogo': 'Fire', 'manipulacao': 'Manipulate', 'concentracao': 'Concentrate',
    'fortuna': 'Fortune', 'divino': 'Divine', 'terra': 'Earth', 'polimorfia': 'Polymorph',
    'animal desperto': 'Awakened Animal', 'auditivo': 'Auditory', 'bestial': 'Beast', 'besta': 'Beast',
    'aquatico': 'Aquatic', 'visual': 'Visual', 'mental': 'Mental', 'emocao': 'Emotion',
}
RARITIES = {'Uncommon': 'uncommon', 'Rare': 'rare', 'Unique': 'unique'}
WEAPON_TRAITS = {
    'acuidade': 'finesse', 'agil': 'agile', 'desarmado': 'unarmed', 'nao letal': 'nonlethal',
    'derrubar': 'trip', 'empurrar': 'shove', 'agarrar': 'grapple', 'alcance': 'reach',
}
DAMAGE = {'perfurante': 'piercing', 'cortante': 'slashing', 'contundente': 'bludgeoning', 'fogo': 'fire'}
GROUPS = {'briga': 'brawling'}
SIZES = {'minusculo': 'tiny', 'pequeno': 'small', 'medio': 'medium', 'grande': 'large', 'enorme': 'huge',
         'imenso': 'gargantuan', 'variavel': None}
MODES = {'terrestre': 'land', 'escalada': 'climb', 'natacao': 'swim', 'voo': 'fly', 'escavacao': 'burrow'}
ATTRS = {'forca': 'str', 'destreza': 'dex', 'constituicao': 'con', 'inteligencia': 'int', 'sabedoria': 'wis',
         'carisma': 'cha', 'livre': 'free'}
COSTS = {
    'nenhum': ('', None), '': ('', None), '1 acao': ('Single Action', 1), '2 acoes': ('Two Actions', 2),
    '3 acoes': ('Three Actions', 3), 'reacao': ('Reaction', 'reaction'), 'acao livre': ('Free Action', 'free'),
    'atividade prolongada': ('Activity', 'activity'),
}
SENSES = {'visao no escuro': 'darkvision', 'visao na penumbra': 'low_light_vision'}
SENSE_TEXT = {
    'darkvision': ('You can see in darkness and dim light just as well as you can see in bright light, though your vision in darkness is in black and white.',
                   'Você enxerga no escuro e na penumbra tão bem quanto na luz plena, mas no escuro a visão é em preto e branco.'),
    'low_light_vision': ('You can see in dim light as though it were bright light, so you ignore the concealed condition due to dim light.',
                         'Você enxerga na penumbra como se fosse luz plena, então ignora a condição ocultado causada por penumbra.'),
}
PROGRESSION = ('You gain an ancestry feat at 1st level and another at 5th, 9th, 13th and 17th level.',
               'Você ganha um talento de ancestralidade no 1º nível e outro nos níveis 5, 9, 13 e 17.')
PER = {'rodada': 'round', 'turno': 'turn', 'minuto': 'minute', 'hora': 'hour', 'dia': 'day'}

issues: list[str] = []


def trait_list(v) -> list[str]:
    out = []
    for t in split_list(v):
        key = fold(t)
        if key not in TRAITS:
            issues.append(f'traço desconhecido "{t}" (mantido como está)')
        out.append(TRAITS.get(key, t))
    return out


def cost_of(v, where: str):
    key = fold(v)
    if key not in COSTS:
        issues.append(f'{where}: custo de ação "{v}" não reconhecido')
        return ('', None)
    return COSTS[key]


def frequency_of(v, where: str):
    t = fold(v)
    if not t or t == 'sem limite':
        return None
    m = re.match(r'(\d+) vez(?:es)? por (\w+)', t)
    if not m or m.group(2) not in PER:
        issues.append(f'{where}: frequência "{v}" não reconhecida')
        return None
    return {'times': int(m.group(1)), 'per': PER[m.group(2)]}


# ---------------------------------------------------------------- leitura


def sheet_rows(wb, name: str) -> list[dict]:
    """Linhas não vazias da aba como dicionários (cabeçalho na 1ª linha)."""
    if name not in wb.sheetnames:
        return []
    rows = list(wb[name].iter_rows(values_only=True))
    if not rows:
        return []
    head = [clean(h) for h in rows[0]]
    out = []
    for r in rows[1:]:
        if all(c is None or clean(c) == '' for c in r):
            continue
        out.append({h: r[i] if i < len(r) else None for i, h in enumerate(head) if h})
    return out


def tr(table: dict, key: str, pt: str):
    if pt:
        table[key] = pt


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument('xlsx')
    ap.add_argument('--overlay')
    ap.add_argument('--system')
    ap.add_argument('--dry', action='store_true', help='só valida e mostra o relatório')
    args = ap.parse_args()

    wb = openpyxl.load_workbook(args.xlsx, data_only=True)
    anc_rows = sheet_rows(wb, 'Ancestralidade')
    if len(anc_rows) != 1:
        sys.exit('A aba Ancestralidade deve ter exatamente uma linha preenchida.')
    a = anc_rows[0]
    aid = slug(a.get('id_ancestralidade'))
    overlay_path = Path(args.overlay) if args.overlay else Path(__file__).parent / 'overlays' / f'{aid}.json'
    ov = json.loads(overlay_path.read_text(encoding='utf-8')) if overlay_path.exists() else {}
    if not ov:
        issues.append(f'sem camada {overlay_path.name}: nomes ficam em PT e sem mecânica')
    system = args.system or ov.get('system', 'pf2e')
    oa = ov.get('ancestry', {})
    pt: dict[str, str] = {}
    base = f'ancestries/{aid}'

    # ---- Ancestralidade
    traits_pt = trait_list(a.get('tracos'))
    rarity = next((RARITIES[t] for t in traits_pt if t in RARITIES), 'common')
    creature_traits = [t for t in traits_pt if t not in RARITIES and t != 'Common']
    size_key = fold(a.get('tamanho'))
    hp = num(a.get('pv_iniciais'))
    speed = to_m(num(a.get('deslocamento')), a.get('unidade'))
    anc = {
        'id': aid,
        'aliases': oa.get('aliases', []),
        'name': oa.get('name') or clean(a.get('nome')),
        'rarity': rarity,
        'source': clean(a.get('fonte')),
        'fields': {k: v for k, v in (('hp', hp), ('speed', speed)) if v is not None},
        'size': oa.get('size') or SIZES.get(size_key),
        'creatureTraits': creature_traits,
        'languages': oa.get('languages') or split_list(a.get('idiomas')),
        'description': oa.get('description') or clean(a.get('descricao')),
        'imported': True,
        **({'physical': oa['physical']} if oa.get('physical') else {}),
    }
    if oa.get('speedFromHeritage'):
        anc['speedFromHeritage'] = True
    if hp is None and 'Tamanhos' not in wb.sheetnames:
        issues.append('PV iniciais vazios e sem aba Tamanhos')
    name_pt = oa.get('namePt') or clean(a.get('nome'))
    tr(pt, f'{base}/name', name_pt)
    if clean(a.get('nome')) != name_pt:
        issues.append(f'Ancestralidade: nome "{a.get("nome")}" na planilha; exibido como "{name_pt}" (camada)')
    if clean(a.get('idiomas')) and fold(a.get('idiomas')) == clean(a.get('idiomas')):
        issues.append(f'Ancestralidade: idiomas "{a.get("idiomas")}" sem acento/maiúscula (ex.: "comun")')
    if clean(a.get('tracos')) and fold(a.get('tracos')) == clean(a.get('tracos')):
        issues.append(f'Ancestralidade: traços "{a.get("tracos")}" sem acento/maiúscula')
    tr(pt, f'{base}/description', clean(a.get('descricao')))

    # Atributos: aumentos e falhas automáticos + livres.
    boosts, flaws = [], []
    for r in sheet_rows(wb, 'Atributos'):
        attr = ATTRS.get(fold(r.get('atributo')))
        if attr is None:
            issues.append(f'Atributos: "{r.get("atributo")}" desconhecido')
            continue
        kind = fold(r.get('tipo'))
        n = int(num(r.get('quantidade_escolher')) or 1) if fold(r.get('modo')) == 'escolha' else 1
        (boosts if kind == 'aumento' else flaws).extend([attr] * n)
    anc['boosts'], anc['flaws'] = boosts, flaws

    # Sentidos da ancestralidade (coluna visao_sentidos) viram habilidades com concessão.
    traits_out: list[dict] = []
    for sname in split_list(a.get('visao_sentidos')):
        sid = SENSES.get(fold(sname))
        if not sid:
            issues.append(f'sentido "{sname}" não reconhecido')
            continue
        names = oa.get('senseNames', {}).get(sid, {})
        en_text, pt_text = SENSE_TEXT.get(sid, ('', ''))
        traits_out.append({'id': sid, 'name': names.get('en', sid), 'kind': 'passive',
                           'text': en_text, 'grants': [{'type': 'sense', 'sense': sid, 'precision': 'precise'}]})
        tr(pt, f'{base}/traits/{sid}/name', names.get('pt') or clean(sname))
        tr(pt, f'{base}/traits/{sid}/text', pt_text)
        if fold(sname) in SENSES and clean(sname) == fold(sname):
            issues.append(f'Ancestralidade: visao_sentidos "{sname}" sem acentos')
    anc['progression'] = PROGRESSION[0]
    tr(pt, f'{base}/progression', PROGRESSION[1])

    # ---- Heranças
    oh = ov.get('heritages', {})
    heritages = []
    for r in sheet_rows(wb, 'Herancas'):
        hid = slug(r.get('id_heranca'))
        o = oh.get(hid, {})
        if not o:
            issues.append(f'herança {hid} sem camada (inglês/mecânica)')
        h = {'id': hid, 'name': o.get('name') or clean(r.get('nome')), 'summary': o.get('summary') or clean(r.get('descricao')),
             'source': clean(r.get('fonte'))}
        if o.get('aliases'):
            h['aliases'] = o['aliases']
        req = clean(r.get('requisitos'))
        if r.get('requisitos') and req != str(r.get('requisitos')):
            issues.append(f'herança {hid}: requisitos com tabulação/espaço extra ({r.get("requisitos")!r})')
        if req and slug(req) != aid:
            issues.append(f'herança {hid}: requisitos "{req}" diferente do ID da ancestralidade')
        elif req and req != aid:
            issues.append(f'herança {hid}: requisitos usa o nome "{req}" em vez do ID "{aid}"')
        if r.get('fonte') and str(r.get('fonte')) != clean(r.get('fonte')):
            issues.append(f'herança {hid}: fonte com espaço extra')
        tr(pt, f'{base}/heritages/{hid}/name', clean(r.get('nome')))
        tr(pt, f'{base}/heritages/{hid}/summary', clean(r.get('descricao')))
        heritages.append(h)
    anc['heritages'] = heritages
    known_h = {h['id'] for h in heritages}

    # ---- Deslocamentos (por herança/variante)
    variants: dict[str, dict[str, dict]] = {}
    for r in sheet_rows(wb, 'Deslocamentos'):
        oid = slug(r.get('origem_id'))
        mode = MODES.get(fold(r.get('tipo_deslocamento')))
        val = to_m(num(r.get('valor')), r.get('unidade'))
        if mode is None or val is None:
            issues.append(f'Deslocamentos: linha inválida {r}')
            continue
        grant = {'type': 'speed', 'mode': mode, 'value': val}
        cond = clean(r.get('condicoes'))
        var = clean(r.get('variante'))
        if cond and not fold(cond).startswith('escolher entre'):
            grant['confirm'] = {'en': 'Only if your animal can move on land.' if 'terra' in fold(cond) else cond, 'pt': cond}
        target = next((h for h in heritages if h['id'] == oid), None)
        if target is None:
            issues.append(f'Deslocamentos: origem {oid} não é herança conhecida')
            continue
        if var:
            vid = slug(var)
            variants.setdefault(oid, {}).setdefault(vid, {'label_pt': var, 'grants': []})['grants'].append(grant)
        else:
            target.setdefault('grants', []).append(grant)
    for hid, vs in variants.items():
        h = next(x for x in heritages if x['id'] == hid)
        ovh = oh.get(hid, {})
        ovv = ovh.get('variants', {})
        options = []
        for vid, v in vs.items():
            o = ovv.get(vid, {})
            options.append({'id': vid, 'label': o.get('name', v['label_pt']), 'grants': v['grants'] + o.get('grants', [])})
            tr(pt, f'{base}/heritages/{hid}/choices/variant/options/{vid}/label', v['label_pt'])
        h['choices'] = [{'id': 'variant', 'group': 'variant', 'count': 1, 'label': ovh.get('variantLabel', {'en': 'Variant', 'pt': 'Variante'}),
                         'required': True, 'options': options}]

    # ---- Tamanhos e ataques naturais (escolhas da ancestralidade)
    anc_choices = []
    size_rows = sheet_rows(wb, 'Tamanhos')
    if size_rows:
        opts = []
        for r in size_rows:
            sz = SIZES.get(fold(r.get('tamanho')))
            hpv = num(r.get('pv_iniciais'))
            opts.append({'id': sz, 'label': {'en': sz.title(), 'pt': clean(r.get('tamanho'))},
                         'grants': [{'type': 'ancestryHp', 'value': hpv}, {'type': 'size', 'size': sz}]})
        counts = {num(r.get('quantidade_escolher')) for r in size_rows}
        if len(counts) != 1:
            issues.append('Tamanhos: quantidade_escolher diferente entre linhas')
        anc_choices.append({'id': 'size', 'group': 'size', 'count': int(counts.pop() or 1), 'required': True,
                            'label': oa.get('sizeLabel', {'en': 'Size', 'pt': 'Tamanho'}), 'options': opts})
        anc['size'] = None
    natural = []
    ona = ov.get('naturalAttacks', {})
    nat_rows = sheet_rows(wb, 'Ataques_Naturais')
    for r in nat_rows:
        nid = slug(r.get('id_ataque'))
        traits = []
        for t in split_list(r.get('tracos')):
            k = WEAPON_TRAITS.get(fold(t))
            if k is None:
                issues.append(f'ataque {nid}: traço "{t}" sem equivalente')
            else:
                traits.append(k)
        dmg_type = DAMAGE.get(fold(r.get('tipo_dano')))
        if dmg_type is None:
            issues.append(f'ataque {nid}: tipo de dano "{r.get("tipo_dano")}"')
        natural.append({'id': nid, 'name': ona.get(nid, {}).get('name') or clean(r.get('nome')), 'category': 'unarmed',
                        'group': GROUPS.get(fold(r.get('grupo_arma')), slug(r.get('grupo_arma'))), 'ranged': False,
                        'damage': clean(r.get('dano')), 'damageType': dmg_type, 'traits': traits, 'natural': True,
                        'source': clean(r.get('fonte'))})
        tr(pt, f'{base}/naturalAttacks/{nid}/name', clean(r.get('nome')))
    if natural:
        anc['naturalAttacks'] = natural
        groups = {slug(r.get('grupo_escolha')) for r in nat_rows}
        count = int(num(nat_rows[0].get('quantidade_escolher')) or 1)
        anc_choices.append({'id': 'natural_attack', 'group': groups.pop() if len(groups) == 1 else 'natural_attack',
                            'count': count, 'required': True, 'from': 'naturalAttacks',
                            'label': oa.get('naturalAttackLabel', {'en': 'Animal attack', 'pt': 'Ataque animal'}),
                            'note': oa.get('naturalAttackNote'),
                            'grants': [{'type': 'unarmed', 'attack': '@option', 'replacesFist': True}]})
    if anc_choices:
        anc['choices'] = anc_choices

    # ---- Habilidades
    oab = ov.get('abilities', {})
    abilities = []
    for r in sheet_rows(wb, 'Habilidades'):
        bid = slug(r.get('id_habilidade'))
        o = oab.get(bid, {})
        if not o:
            issues.append(f'habilidade {bid} sem camada')
        label, cost = cost_of(r.get('custo_acao'), f'habilidade {bid}')
        otype = fold(r.get('origem_tipo'))
        oid = slug(r.get('origem_id'))
        rec = {'id': bid, 'name': o.get('name') or clean(r.get('nome')), 'level': int(num(r.get('nivel_aquisicao')) or 1),
               'kind': 'active' if fold(r.get('tipo')) == 'ativa' else 'passive', 'actions': label,
               'text': o.get('text') or clean(r.get('descricao')), 'source': clean(r.get('fonte'))}
        freq = frequency_of(r.get('frequencia'), f'habilidade {bid}')
        if freq:
            rec['frequency'] = freq
        if fold(r.get('frequencia')) == 'sem limite':
            issues.append(f'habilidade {bid}: frequência "Sem limite" (tratada como sem frequência)')
        req = clean(r.get('requisitos_gatilho'))
        m = re.match(r'ter escolhido a variante (.+?)\.?$', fold(req))
        if m:
            rec['variant'] = slug(m.group(1))
        elif req:
            key = 'trigger' if cost == 'reaction' or fold(req).startswith('gatilho') else 'requirements'
            rec[key] = o.get(key) or req
            tr(pt, f'{base}/{{coll}}/{bid}/{key}', re.sub(r'^(Gatilho|Requisito):\s*', '', req))
        for k in ('grants', 'grantedActions', 'situational', 'choices', 'trigger', 'requirements'):
            if k in o:
                rec[k] = o[k]
        if r.get('descricao') and str(r.get('descricao')).startswith(('\t', ' ')):
            issues.append(f'habilidade {bid}: descrição começa com tabulação/espaço')
        if r.get('fonte') and str(r.get('fonte')) != clean(r.get('fonte')):
            issues.append(f'habilidade {bid}: fonte com tabulação/espaço')
        if otype in ('ancestralidade',):
            if oid != aid:
                issues.append(f'habilidade {bid}: origem {oid} ≠ {aid}')
            coll = 'traits'
            traits_out.append(rec)
        else:
            rec['origin'] = {'type': {'heranca': 'heritage', 'talento': 'feat', 'habilidade': 'ability'}.get(otype, otype), 'id': oid}
            if rec['origin']['type'] == 'heritage' and oid not in known_h:
                issues.append(f'habilidade {bid}: herança {oid} não existe')
            coll = 'abilities'
            abilities.append(rec)
        for k in list(pt):
            if '{coll}' in k:
                pt[k.replace('{coll}', coll)] = pt.pop(k)
        tr(pt, f'{base}/{coll}/{bid}/name', clean(r.get('nome')))
        tr(pt, f'{base}/{coll}/{bid}/text', clean(r.get('descricao')))
    anc['traits'] = traits_out
    if abilities:
        anc['abilities'] = abilities

    # ---- Talentos
    of = ov.get('feats', {})
    feats = []
    ids_seen = set()
    for r in sheet_rows(wb, 'Talentos'):
        fid = slug(r.get('id_talento'))
        if fid in ids_seen:
            issues.append(f'talento {fid} repetido')
        ids_seen.add(fid)
        o = of.get(fid, {})
        if not o:
            issues.append(f'talento {fid} sem camada')
        label, cost = cost_of(r.get('custo_acao'), f'talento {fid}')
        tpt = trait_list(r.get('tracos'))
        f = {'id': fid, 'name': o.get('name') or clean(r.get('nome')), 'level': int(num(r.get('nivel_minimo')) or 1),
             'traits': tpt, 'groups': ['Ancestry'], 'rarity': next((RARITIES[t] for t in tpt if t in RARITIES), 'common'),
             'actions': label, 'kind': 'active' if fold(r.get('tipo')) == 'ativa' else 'passive',
             'text': o.get('text') or clean(r.get('descricao')), 'source': clean(r.get('fonte'))}
        f['summary'] = re.split(r'(?<=[.!?])\s', f['text'], maxsplit=1)[0]
        hid = slug(r.get('heranca_id'))
        if hid:
            f['heritage'] = hid
        freq = frequency_of(r.get('frequencia'), f'talento {fid}')
        if freq:
            f['frequency'] = freq
        if clean(r.get('custo_recurso')):
            f['resourceCost'] = clean(r.get('custo_recurso'))
        prereq_pt = clean(r.get('pre_requisitos'))
        trig_pt = clean(r.get('gatilho'))
        # A planilha guarda requisitos de uso na coluna gatilho (ou pré-requisitos)
        # por limitação de colunas: a camada diz o que é cada coisa.
        for k in ('prereq', 'prereqs', 'trigger', 'requirements', 'access', 'grants', 'grantedActions', 'situational',
                  'choices', 'repeatable', 'outOfScope', 'aliases'):
            if k in o:
                f[k] = o[k]
        if prereq_pt:
            if 'prereq' in f:
                tr(pt, f'{base}/feats/{fid}/prereq', prereq_pt)
            elif 'requirements' in f:
                tr(pt, f'{base}/feats/{fid}/requirements', prereq_pt)
                issues.append(f'talento {fid}: "{prereq_pt}" está em pre_requisitos, mas é requisito de uso')
            else:
                issues.append(f'talento {fid}: pré-requisito "{prereq_pt}" sem estrutura na camada')
        if trig_pt:
            body = re.sub(r'^(Gatilho|Requisito):\s*', '', trig_pt)
            if 'trigger' in f:
                tr(pt, f'{base}/feats/{fid}/trigger', body)
            elif 'requirements' in f:
                tr(pt, f'{base}/feats/{fid}/requirements', body)
                issues.append(f'talento {fid}: "{body}" está na coluna gatilho, mas é requisito de uso')
            else:
                issues.append(f'talento {fid}: gatilho "{trig_pt}" sem estrutura na camada')
        if cost not in (None, 'reaction') and o and 'grantedActions' not in o and cost != 'activity':
            issues.append(f'talento {fid}: ativo ({label}) sem grantedActions na camada')
        if cost == 'reaction' and o and 'grantedActions' not in o:
            issues.append(f'talento {fid}: reação sem grantedActions')
        # Acesso regional fica no texto: separado do texto PT para a ficha.
        text_pt = clean(r.get('descricao'))
        acc = re.search(r'\s*Acesso:\s*(.+?)$', text_pt)
        if acc:
            tr(pt, f'{base}/feats/{fid}/access', acc.group(1).strip())
            text_pt = text_pt[:acc.start()].strip()
            if 'access' not in f:
                issues.append(f'talento {fid}: acesso regional sem "access" na camada')
        tr(pt, f'{base}/feats/{fid}/name', clean(r.get('nome')))
        tr(pt, f'{base}/feats/{fid}/text', text_pt)
        tr(pt, f'{base}/feats/{fid}/summary', re.split(r'(?<=[.!?])\s', text_pt, maxsplit=1)[0])
        feats.append(f)
    anc['feats'] = feats

    # Traduções dos rótulos de escolha que vêm da camada ({en, pt} embutido).
    # (ficam no próprio JSON; o app mostra conforme o idioma.)

    # ---- Proficiências (aba): concessões fixas por origem.
    for r in sheet_rows(wb, 'Proficiencias'):
        issues.append(f'Proficiencias: linha {r} ainda não mapeada automaticamente (verificar)')

    # ---- Checagens cruzadas
    all_ids = {x['id'] for x in feats} | {x['id'] for x in abilities} | {x['id'] for x in traits_out} | known_h

    def walk(p):
        if isinstance(p, dict):
            for k, v in p.items():
                if k in ('feat', 'ability', 'heritage') and isinstance(v, str) and v not in all_ids:
                    issues.append(f'pré-requisito aponta para ID inexistente: {k}={v}')
                walk(v)
        elif isinstance(p, list):
            for x in p:
                walk(x)

    for f in feats:
        walk(f.get('prereqs'))
        if f.get('heritage') and f['heritage'] not in known_h:
            issues.append(f'talento {f["id"]}: herança {f["heritage"]} não existe')
    for k in list(of):
        if k not in ids_seen:
            issues.append(f'camada: talento {k} não está na planilha')

    print(f'{aid}: {len(heritages)} heranças, {len(traits_out) + len(abilities)} habilidades '
          f'({len(traits_out)} da ancestralidade), {len(feats)} talentos, {len(size_rows)} tamanhos, '
          f'{len(natural)} ataques naturais, {sum(len(v) for v in variants.values())} variantes')
    if issues:
        print('\nInconsistências / avisos:')
        for i in issues:
            print(' -', i)
    if args.dry:
        return

    out_dir = ROOT / 'games' / system / 'ancestries'
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / f'{aid}.json').write_text(json.dumps(anc, ensure_ascii=False, indent=1) + '\n', encoding='utf-8')
    tpath = ROOT / 'games' / system / 'translations' / 'pt.json'
    if tpath.exists():
        t = json.loads(tpath.read_text(encoding='utf-8'))
        sec = t.setdefault('system', {})
        keep = ('physical', 'heritageLabel', 'heritages/versatile_')
        for k in [k for k in sec if k.startswith(base + '/') and not k[len(base) + 1:].startswith(keep)]:
            del sec[k]
        # Chaves da ancestralidade antiga (alias) que ainda valem: descrição física etc.
        for alias in anc['aliases']:
            for k in [k for k in sec if k.startswith(f'ancestries/{alias}/')]:
                rest = k[len(f'ancestries/{alias}/'):]
                if rest.startswith(('physical', 'progression', 'heritageLabel', 'heritages/versatile_')):
                    sec[f'{base}/{rest}'] = sec[k]
                del sec[k]
        # Heranças versáteis (iguais em todas as ancestralidades; o app as junta).
        for k in [k for k in list(sec) if '/heritages/versatile_' in k and not k.startswith(base + '/')]:
            sec.setdefault(f'{base}/' + k.split('/', 2)[2], sec[k])
        sec.update(pt)
        tpath.write_text(json.dumps(t, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
    print(f'\nGravado: {out_dir / (aid + ".json")} e {len(pt)} traduções PT.')


if __name__ == '__main__':
    main()
