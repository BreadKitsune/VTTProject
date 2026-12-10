"""Glossário e memória-semente a partir da terminologia já adotada no projeto.

Uso: python3 -I tools/catalog_tr/glossary.py games/pf2e <saida_glossario.json>
"""
import json, sys, re

d = sys.argv[1]
t = json.load(open(f'{d}/translations/pt.json'))
system = json.load(open(f'{d}/system.json'))
actions = json.load(open(f'{d}/_actions.json'))
sysT, actT = t.get('system', {}), t.get('actions', {})
# Ancestralidades das planilhas (games/<id>/ancestries/*.json) entram como no app.
import glob
for f in sorted(glob.glob(f'{d}/ancestries/*.json')):
    a = json.load(open(f))
    lst = system.setdefault('ancestries', [])
    lst[:] = [x for x in lst if x.get('id') not in {a['id'], *a.get('aliases', [])}] + [a]

def name_of(node, path):
    cur = node
    for p in path.split('/'):
        if isinstance(cur, list):
            cur = next((x for x in cur if isinstance(x, dict) and str(x.get('id')) == p), cur[int(p)] if p.isdigit() and int(p) < len(cur) else None)
        elif isinstance(cur, dict):
            cur = cur.get(p)
        if cur is None:
            return None
    return cur if isinstance(cur, str) else None

terms = {}
def add(en, pt, ctx, review=False):
    if not en or not pt or en == pt and not review:
        return
    terms.setdefault(en, {'pt': pt, 'context': ctx, 'edition': 'terminologia do projeto (translations/pt.json)', **({'review': True} if review else {})})

for k, v in sysT.items():
    if k.endswith('/name'):
        en = name_of(system, k)
        ctx = k.split('/')[0]
        add(en, v, ctx)
for k, v in actT.items():
    if k.endswith('/name'):
        en = name_of(actions, k)
        add(en, v, k.split('/')[0])
# Ancestralidades estruturadas (planilhas) já traduzidas pelo importador.

core = [
    ('ancestry', 'ancestralidade', 'termo de regra'), ('heritage', 'herança', 'termo de regra'), ('background', 'antecedente', 'termo de regra'),
    ('class', 'classe', 'termo de regra'), ('feat', 'talento', 'termo de regra'), ('class feature', 'característica de classe', 'termo de regra'),
    ('skill feat', 'talento de perícia', 'termo de regra'), ('general feat', 'talento geral', 'termo de regra'), ('ancestry feat', 'talento de ancestralidade', 'termo de regra'),
    ('class feat', 'talento de classe', 'termo de regra'), ('versatile heritage', 'herança versátil', 'termo de regra'),
    ('trained', 'treinado', 'grau de proficiência'), ('untrained', 'destreinado', 'grau de proficiência'), ('expert', 'especialista', 'grau de proficiência'),
    ('master', 'mestre', 'grau de proficiência'), ('legendary', 'lendário', 'grau de proficiência'),
    ('Lore', 'Saber', 'perícia de especialidade (ex.: Saber Anão); a perícia genérica aparece como Conhecimento no projeto', True),
    ('Trigger', 'Gatilho', 'campo de ação'), ('Requirements', 'Requisitos', 'campo de ação'), ('Frequency', 'Frequência', 'campo de ação'),
    ('Effect', 'Efeito', 'campo de ação'), ('Prerequisites', 'Pré-requisitos', 'campo de talento'), ('Access', 'Acesso', 'campo de talento'),
    ('Special', 'Especial', 'campo de talento'), ('Cost', 'Custo', 'campo de ação'),
    ('Critical Success', 'Sucesso Crítico', 'grau de sucesso'), ('Success', 'Sucesso', 'grau de sucesso'), ('Failure', 'Falha', 'grau de sucesso'),
    ('Critical Failure', 'Falha Crítica', 'grau de sucesso'),
    ('Strike', 'Golpe', 'nome da ação (verbo em prosa: "atacar/golpear" conforme o sentido)'), ('Reaction', 'Reação', 'custo de ação'),
    ('free action', 'ação livre', 'custo de ação'), ('saving throw', 'teste de resistência', 'termo de regra'), ('Fortitude', 'Fortitude', 'salvamento'),
    ('Reflex', 'Reflexos', 'salvamento'), ('Will', 'Vontade', 'salvamento'), ('Perception', 'Percepção', 'atributo derivado'),
    ('Armor Class', 'Classe de Armadura', 'defesa'), ('AC', 'CA', 'defesa'), ('DC', 'CD', 'dificuldade'), ('Hit Points', 'Pontos de Vida', 'termo de regra'),
    ('HP', 'PV', 'termo de regra'), ('Speed', 'Deslocamento', 'termo de regra'), ('darkvision', 'visão no escuro', 'sentido'),
    ('low-light vision', 'visão na penumbra', 'sentido'), ('scent', 'faro', 'sentido'), ('circumstance bonus', 'bônus de circunstância', 'tipo de bônus'),
    ('status bonus', 'bônus de status', 'tipo de bônus'), ('item bonus', 'bônus de item', 'tipo de bônus'), ('focus point', 'ponto de foco', 'magia'),
    ('spell slot', 'espaço de magia', 'magia'), ('cantrip', 'truque', 'magia'), ('focus spell', 'magia de foco', 'magia'), ('rank', 'nível', 'nível de magia (remaster)', True),
    ('attribute modifier', 'modificador de atributo', 'termo de regra'), ('attribute boost', 'aumento de atributo', 'termo de regra'), ('attribute flaw', 'falha de atributo', 'termo de regra'),
    ('Awakened Animal', 'Animal Desperto', 'ancestralidade (nome aprovado no projeto)'), ('Dwarf', 'Anão', 'ancestralidade'), ('Alchemist', 'Alquimista', 'classe'),
]
for row in core:
    terms.pop(row[0], None) if len(row) > 3 else None
    add(row[0], row[1], row[2], len(row) > 3 and row[3])
json.dump({'meta': {'source': 'games/pf2e/translations/pt.json + termos de regra', 'count': len(terms)}, 'terms': terms}, open(sys.argv[2], 'w'), ensure_ascii=False, indent=1)
print(len(terms))
