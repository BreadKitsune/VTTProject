/// Disfarces, transformações, invocações e companheiros (José, 30/12).
///
/// Regras (PF2e/SF2e, simplificadas onde o app não tem os dados):
/// - Disfarce (Disfarce Ilusório, Manto do Enganador): escolhe uma
///   ancestralidade; o token mostra a imagem dela e a máscara. "Desfazer
///   disfarce" é ação livre.
/// - Transformação (forma animal, de inseto, elemental, de dragão...): a
///   forma é uma criatura do bestiário com os traços da magia e nível até o
///   da tabela de invocação para o grau. O token usa a imagem e o tamanho
///   dela; a hotbar mostra os golpes e as habilidades da forma (sem magias);
///   a CA é a da forma ou a própria, a maior; os PV continuam os seus. Volta
///   no fim da duração, ao Dispensar (1 ação) ou ao cair a 0 PV.
/// - Invocação: criatura do bestiário com os traços da magia e nível até o
///   da tabela, num espaço livre a até 30 pés de quem invocou. Age no turno
///   de quem invocou (lacaio): cada ação dela gasta uma ação de quem invocou,
///   no máximo 2 por turno. Dura 1 minuto (10 rodadas); invocar de novo pela
///   mesma magia dispensa a anterior.
/// - Familiar e companheiro: um de cada por personagem (ficam na aba de
///   classe), invocados pela ação especial própria.
library;

import 'character.dart';

/// Magias de disfarce (só aparência: ancestralidade).
const disguiseSpellIds = {'illusory_disguise', 'focus_deceiver_s_cloak', 'humanoid_form'};

/// Nível máximo da criatura invocada por grau da magia (Summon Animal etc.).
int summonMaxLevel(int rank) => switch (rank) {
      <= 1 => -1,
      2 => 1,
      3 => 2,
      4 => 3,
      _ => 2 * rank - 5,
    };

/// Traços aceitos por magia de invocação (id da magia → traços).
const summonTraits = <String, List<String>>{
  'summon_animal': ['animal'],
  'summon_construct': ['construct'],
  'summon_fey': ['fey'],
  'summon_lesser_servitor': ['celestial', 'monitor', 'fiend'],
  'summon_plant_or_fungus': ['plant', 'fungus'],
  'summon_undead': ['undead'],
  'summon_elemental': ['elemental'],
  'summon_celestial': ['celestial'],
  'summon_dragon': ['dragon'],
  'summon_entity': ['aberration'],
  'summon_fiend': ['fiend'],
  'summon_giant': ['giant'],
  'summon_monitor': ['monitor'],
  'summon_robot': ['robot', 'tech'],
};

/// Traços da forma por magia de transformação (id → traços).
const formTraits = <String, List<String>>{
  'pest_form': ['animal'],
  'animal_form': ['animal'],
  'insect_form': ['animal'],
  'aerial_form': ['animal', 'dragon'],
  'dinosaur_form': ['dinosaur', 'animal'],
  'elemental_form': ['elemental'],
  'plant_form': ['plant'],
  'dragon_form': ['dragon'],
  'monstrosity_form': ['beast', 'dragon', 'aberration'],
  'focus_untamed_form': ['animal', 'plant', 'elemental'],
  'junk_form': ['construct'],
  'cursed_metamorphosis': ['animal'],
  'nature_incarnate': ['plant', 'elemental'],
};

/// Nível máximo da forma: magias de forma pequena (praga) só até −1.
int formMaxLevel(String spellId, int rank) => spellId == 'pest_form' ? -1 : summonMaxLevel(rank) + 1;

String _plain(Object? v) => v is Map ? '${v['en'] ?? v.values.first}' : '${v ?? ''}';

bool _hasTrait(Map creature, List<String> traits) {
  final own = [for (final t in ((creature['traits'] as List?) ?? const [])) '$t'.toLowerCase()];
  return traits.any(own.contains);
}

/// Criaturas do bestiário que a magia pode trazer (invocação ou forma),
/// ordenadas do nível mais alto para o mais baixo e pelo nome.
List<Map<String, dynamic>> creaturesFor(List<Map<String, dynamic>> bestiary, List<String> traits, int maxLevel) {
  final out = [
    for (final c in bestiary)
      if (((c['level'] as num?) ?? 99) <= maxLevel && _hasTrait(c, traits) && c['npc'] != true) c,
  ]..sort((a, b) {
      final l = ((b['level'] as num?) ?? 0).compareTo((a['level'] as num?) ?? 0);
      return l != 0 ? l : _plain(a['name']).compareTo(_plain(b['name']));
    });
  return out;
}

/// Rodadas da duração da magia (segundos → rodadas de 6 s); sem duração
/// clara: 10 (1 minuto).
int formRounds(Object? duration) {
  if (duration is num && duration > 0) return (duration / 6).ceil();
  final t = '$duration'.toLowerCase();
  final m = RegExp(r'(\d+)\s*(round|minute|hour)').firstMatch(t);
  if (m != null) {
    final n = int.parse(m.group(1)!);
    return switch (m.group(2)) { 'round' => n, 'minute' => n * 10, _ => n * 600 };
  }
  return 10;
}

/// Passa uma rodada da forma do personagem; devolve true se ela acabou.
bool tickForm(Character c) {
  final f = c.form;
  if (f == null) return false;
  final left = ((f['rounds'] as num?) ?? 0).toInt() - 1;
  if (f['rounds'] == null) return false;
  if (left > 0) {
    f['rounds'] = left;
    return false;
  }
  endForm(c);
  return true;
}

/// Volta à forma própria (também tira a condição Disfarçado).
/// Forma do Mudar de Forma → criatura do bestiário cuja arte o token usa
/// (formas de animal); null = forma humanoide.
String? shapeAnimal(String id) => switch (id) { 'fox' => 'fox', 'raccoon-dog' => 'raccoon', 'spider' => 'spider', _ => null };

void endForm(Character c) {
  c.form = null;
  c.conditions.removeWhere((x) => x.id == 'disguised');
}

/// Tipos de companheiro pelo que a ficha tem (talentos e habilidades de
/// classe): familiar, companheiro animal (druida, patrulheiro...) e drone
/// (Mecânico). Devolve os tipos que o personagem pode ter.
Set<String> companionKinds(Iterable<String> names) {
  final out = <String>{};
  for (final raw in names) {
    final n = raw.toLowerCase();
    if (n.contains('familiar')) out.add('familiar');
    if (n.contains('animal companion') || n.contains('companheiro animal') || n.contains('animal order') || n.contains('ordem animal')) {
      out.add('companion');
    }
    if (n.contains('drone')) out.add('drone');
  }
  return out;
}

/// Traços aceitos por tipo de companheiro e o nível máximo da criatura.
List<String> companionTraits(String kind) => switch (kind) {
      'drone' => const ['robot', 'tech', 'construct'],
      _ => const ['animal'],
    };

int companionMaxLevel(String kind, int level) => kind == 'familiar' ? -1 : (level - 3).clamp(-1, 20);

/// Familiar pela regra do PF2e: Minúsculo, PV 5 por nível, CA e salvaguardas
/// do mestre, Percepção, Acrobacia e Furtividade = nível + modificador de
/// conjuração. A criatura base dá só o nome, a imagem e os deslocamentos.
Map<String, dynamic> familiarStats(Map<String, dynamic> base, {required int level, required int ac, required Map<String, int> saves, required int spellMod}) => {
      ...base,
      'level': level,
      'size': 'Tiny',
      'hp': 5 * level,
      'ac': ac,
      'saves': saves,
      'perception': level + spellMod,
      'skills': {'acrobatics': level + spellMod, 'stealth': level + spellMod},
      'strikes': const [],
      'familiar': true,
    };
