/// Habilidades (o que a ficha registra) e ações (o que a hotbar mostra).
///
/// Toda habilidade aprendida ou concedida fica na ficha para consulta. Uma
/// habilidade concede zero, uma ou várias ações em `grantedActions`; só
/// essas ações viram botões na hotbar (estilo Baldur's Gate 3). A
/// classificação vem dos dados, nunca de palavras do texto:
///
///   {
///     "id": "fire_breath", "name": "Fire Breath", "text": "...",
///     "grantedActions": [{
///       "id": "fire_breath", "cost": "action",
///       "shape": "cone", "size": 3, "check": "save", "saveAttribute": "dex",
///       "dc": 13, "damage": [{"dice": "7d6", "type": "fire"}], "recharge": [5, 6]
///     }],
///     "situational": [{
///       "id": "x_1", "mode": "advantage", "to": ["saves"],
///       "condition": {"en": "Against poison", "pt": "Contra veneno"}
///     }]
///   }
///
/// - Ação de área/alvo (`check`: save ou attack): abre a mira na mesa.
/// - Ação de efeito (`effects`, `until`): registra o benefício na ficha
///   (até o próximo teste válido, até o próximo turno ou até encerrar).
/// - `situational`: benefício que vale só numa situação; a ficha pergunta
///   na hora da rolagem se a condição se aplica.
///
/// Os IDs ligam habilidade e ação: traduzir ou renomear não quebra a ligação
/// nem os atalhos salvos (chave `act:<habilidade>/<ação>`). Habilidades sem
/// ID (fichas antigas, dados do usuário) ganham um ID pelo nome original.
library;

import '../games/translations.dart';
import 'ability_logic.dart';
import 'action_template.dart';
import 'combat.dart' show Degree;

/// ID estável de uma habilidade: o `id` do dado ou o nome original (inglês)
/// em minúsculas com "_".
String abilityId(Map f) {
  final id = f['id'];
  if (id is String && id.isNotEmpty) return id;
  return slugId(originalText(f['name'], 'ability'));
}

String slugId(String s) {
  const accents = {'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'é': 'e', 'ê': 'e', 'í': 'i', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ú': 'u', 'ç': 'c'};
  final low = s.toLowerCase().split('').map((ch) => accents[ch] ?? ch).join();
  return low.replaceAll(RegExp(r'[^a-z0-9]+'), '_').replaceAll(RegExp(r'^_+|_+$'), '');
}

/// Custo de ação no texto do PF2e/SF2e ("Single Action", "Two Actions"...).
/// Null = não é uma atividade (ou é uma reação, que só sai por gatilho).
Object? paizoCostField(Object? v) {
  final t = originalText(v).toLowerCase();
  if (t.isEmpty || t.startsWith('reaction')) return null;
  if (t.startsWith('free')) return 'free';
  if (t.startsWith('three')) return 3;
  if (t.startsWith('two')) return 2;
  if (t.startsWith('single') || t.startsWith('one')) return 1;
  // Catálogo do Foundry: o custo vem como número ("2").
  if (const {'1', '2', '3'}.contains(t)) return int.parse(t);
  return null;
}

/// Ações que a habilidade concede (vazio = só consulta na ficha).
/// Talentos do PF2e/SF2e trazem o custo no campo `actions` ("Two Actions"):
/// uma atividade com custo (sem ser reação) vira uma ação com o ID do talento.
List<Map<String, dynamic>> grantedActionsOf(Map f) {
  final list = f['grantedActions'];
  if (list is List) {
    return [for (final a in list.whereType<Map>()) Map<String, dynamic>.from(a)];
  }
  // Habilidade com lógica (criada pelo mestre ou conhecida do compêndio).
  final logic = f['logic'];
  if (logic is Map && isUsableLogic(logic)) return [logicAction({...f, 'id': abilityId(f)}, logic)];
  final cost = paizoCostField(f['actions']);
  if (cost != null) return [{'id': abilityId(f), 'cost': cost}];
  return const [];
}

/// Benefícios situacionais da habilidade (confirmados na rolagem).
List<Map<String, dynamic>> situationalOf(Map f) => [
      for (final x in ((f['situational'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(x),
    ];

/// Uma ação concedida por uma habilidade, pronta para a hotbar.
class GrantedAction {
  GrantedAction(this.ability, this.action, {this.source = ''});

  final Map<String, dynamic> ability;
  final Map<String, dynamic> action;

  /// De onde vem: 'class', 'feat', 'ancestry', 'creature'.
  final String source;

  String get abilityKey => abilityId(ability);
  String get actionId => '${action['id'] ?? abilityKey}';

  /// Chave do atalho salvo (aba Custom): não depende do nome.
  String get key => 'act:$abilityKey/$actionId';

  /// Nome mostrado: o da ação, se tiver; senão, o da habilidade.
  Object? get name => action['name'] ?? ability['name'];

  Object? get cost => action['cost'];

  /// Pede mira na mesa (área ou alvo, com resistência ou ataque).
  bool get targeted => action['check'] == 'save' || action['check'] == 'attack';

  /// Modelo da ação (forma, tamanho, resistência, dano) para a mira.
  ActionTemplate get template => ActionTemplate.fromJson({
        ...action,
        'id': actionId,
        'name': originalText(name),
        // Sem forma: alvo único (ataque) ou área em volta (resistência).
        'shape': action['shape'] ?? 'single',
      });

  /// Recarga: o d6 precisa cair num destes valores para voltar.
  List<int> get recharge => [for (final v in ((action['recharge'] as List?) ?? const [])) (v as num).toInt()];
}

/// Dano de área depois da resistência: rolado uma vez para a área e ajustado
/// pelo resultado de cada alvo: sucesso crítico 0, sucesso metade (0 sem
/// [halfOnSave]), falha inteiro, falha crítica dobro.
int saveDamage(int base, Degree degree, {bool halfOnSave = true}) => switch (degree) {
      Degree.criticalSuccess => 0,
      Degree.success => halfOnSave ? base ~/ 2 : 0,
      Degree.failure => base,
      Degree.criticalFailure => base * 2,
    };

/// Marca a ação de recarga como gasta (a criatura rola o d6 no começo de
/// cada turno para recuperá-la).
void markSpent(Map<String, dynamic> creature, GrantedAction ga) {
  if (ga.recharge.isEmpty) return;
  final spent = Map<String, dynamic>.from((creature['spent'] as Map?) ?? const {});
  spent[ga.key] = ga.recharge;
  creature['spent'] = spent;
}

/// Começo do turno da criatura: 1d6 para cada ação gasta com recarga; ela
/// volta quando o dado cai num dos valores. O último dado fica guardado
/// para a dica da hotbar.
void rollRecharges(Map<String, dynamic> creature, int Function() d6) {
  final spent = creature['spent'];
  if (spent is! Map || spent.isEmpty) return;
  final left = Map<String, dynamic>.from(spent);
  final rolls = <String, dynamic>{};
  for (final k in spent.keys) {
    final r = d6();
    rolls['$k'] = r;
    final values = spent[k];
    if (values is List && values.any((v) => v is num && v.toInt() == r)) left.remove(k);
  }
  creature['spent'] = left;
  creature['rechargeRolls'] = rolls;
}

/// Remove as ações substituídas por outra mais forte da mesma habilidade
/// (`replaces`: ex.: Inspiração de Bardo d8 no lugar da d6).
List<GrantedAction> withoutReplaced(List<GrantedAction> list) {
  final replaced = {for (final g in list) if (g.action['replaces'] is String) g.action['replaces'] as String};
  final seen = <String>{};
  return [
    for (final g in list)
      if (!replaced.contains(g.abilityKey) && !replaced.contains(g.actionId) && seen.add(g.key)) g,
  ];
}
