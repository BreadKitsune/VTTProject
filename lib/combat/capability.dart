/// Modelo de capacidades da hotbar (revamp, estilo BG3).
///
/// A ficha, a classe/subclasse, a ancestralidade/talentos, o inventário e o
/// equipamento, as magias, as condições/efeitos e o estado do combate entram
/// no [ActionManager], que devolve as capacidades já classificadas:
/// disponíveis, indisponíveis (com o motivo), passivas/alternáveis e os
/// recursos/reações. A hotbar só desenha o que recebe daqui.
///
/// Cada capacidade tem origem, uma ou mais naturezas, tipo de ativação,
/// forma de apresentação, recuperação e estados (que podem coexistir). Só o
/// que se usa em turno/combate aparece: passivas permanentes e bônus só de
/// diálogo ficam escondidos (apresentação [CapPresentation.hidden]).
///
/// A classificação segue a árvore de decisão do projeto:
///   Ação → é ataque? (mágico / com arma / desarmado-especial) → é magia? →
///   é uso de item? → senão atividade/interação.
///   Habilidade → alternável? (botão de alternar) → ativação manual?
///   (efeito persistente = ativador; senão ação executável) → depende de
///   gatilho? (reação / efeito disparado) → tem condição? (passiva
///   condicional) → senão passiva permanente.
library;

import 'dart:math' show max, min;

import '../games/translations.dart' show originalText;
import '../games/bestiary.dart' show creatureStrikes;
import '../rules/ancestry_rules.dart';
import '../rules/character.dart';
import '../rules/ammo.dart';
import '../rules/rules_engine.dart';
import '../rules/spell_heightening.dart';
import '../rules/vitality_network.dart';
import 'ability_actions.dart';
import 'reaction_triggers.dart' show isReactionAbility;

enum CapOrigin {
  system,
  ancestry,
  heritage,
  background,
  classFeature,
  subclass,
  feat,
  skill,
  spell,
  weapon,
  equipment,
  consumable,
  condition,
  effect,
  environment,
  custom,
}

enum CapNature {
  attack,
  spell,
  activity,
  maneuver,
  itemUse,
  movement,
  interaction,
  healing,
  summon,
  transformation,
  stance,
  aura,
  passive,
  utility,
}

enum CapActivation { manual, toggle, activatePersistent, automatic, conditional, reaction, triggered, contextual }

enum CapPresentation { direct, group, toggle, indicator, counter, reactionConfig, contextual, hidden }

enum CapRecovery {
  unlimited,
  turnStart,
  turnEnd,
  roundStart,
  encounterEnd,
  shortRest,
  longRest,
  dailyPreparation,
  refocus,
  elapsedTime,
  reload,
  manual,
  customEvent,
  none,
}

enum CapState {
  available,
  selected,
  active,
  disabled,
  exhausted,
  cooldown,
  insufficientActions,
  insufficientResource,
  invalidEquipment,
  suppressed,
  targeting,
  pendingReaction,
  hidden,
}

/// Região da hotbar: comuns (esquerda), aba da classe (centro), itens
/// (direita do centro), especiais (direita) e passivas/reações.
enum HotbarRegion { common, classTab, items, special, passives }

/// Sub-abas que trocam a hotbar por um momento para escolher algo antes de
/// usar (na ordem: origem → variante → custo → modificadores → preparar →
/// alvos → confirmar).
enum SubTabKind { variant, intensity, rank, source, entity, form, equipment, quantity, modifier, variableCost }

/// Ordem das sub-abas (o fluxo do diagrama 4).
const subTabOrder = [
  SubTabKind.source,
  SubTabKind.entity,
  SubTabKind.variant,
  SubTabKind.form,
  SubTabKind.equipment,
  SubTabKind.rank,
  SubTabKind.intensity,
  SubTabKind.variableCost,
  SubTabKind.quantity,
  SubTabKind.modifier,
];

/// Estados que impedem o uso (os outros só marcam o botão).
const blockingStates = {
  CapState.disabled,
  CapState.exhausted,
  CapState.cooldown,
  CapState.insufficientActions,
  CapState.insufficientResource,
  CapState.invalidEquipment,
  CapState.suppressed,
};

/// Uma escolha de sub-aba. [name] é texto do dado (traduzível); [key] é uma
/// chave de tradução da interface com [args].
class CapOption {
  const CapOption(this.id, {this.name, this.key, this.args = const {}, this.cost, this.value, this.enabled = true});
  final String id;
  final Object? name;
  final String? key;
  final Map<String, String> args;
  final Object? cost;
  final int? value;
  final bool enabled;
}

class CapStep {
  const CapStep(this.kind, this.options);
  final SubTabKind kind;
  final List<CapOption> options;
}

/// Uma capacidade pronta para a hotbar.
class Capability {
  Capability({
    required this.id,
    required this.kind,
    required this.name,
    required this.origin,
    required this.natures,
    required this.region,
    this.description,
    this.activation = CapActivation.manual,
    this.presentation = CapPresentation.direct,
    this.recovery = CapRecovery.unlimited,
    this.cost,
    Set<String>? resources,
    Set<CapState>? states,
    this.reason,
    this.reasonArgs = const {},
    this.quantity,
    this.group,
    this.steps = const [],
    this.data = const {},
  })  : resources = resources ?? {},
        states = states ?? {};

  /// Chave estável (atalhos salvos, testes): `basic:stride`, `attack:main`,
  /// `spell:fireball`, `act:rage/rage`, `item:<id>`, `toggle:nonlethal`...
  final String id;

  /// Quem executa: basic, attack, strike, spell, ability, creatureAbility,
  /// grant, item, toggle, reaction.
  final String kind;
  final Object? name;
  final Object? description;
  final CapOrigin origin;
  final Set<CapNature> natures;
  final HotbarRegion region;
  final CapActivation activation;
  final CapPresentation presentation;
  final CapRecovery recovery;

  /// Custo no JSON: 1/2/3, 'reaction', 'free' ou null.
  final Object? cost;

  /// Recursos que a capacidade usa (filtro da barra de recursos): action,
  /// reaction, free, slot:N, focus, innate, uses.
  final Set<String> resources;
  final Set<CapState> states;

  /// Chave de tradução do motivo de estar indisponível.
  final String? reason;
  final Map<String, String> reasonArgs;

  /// Itens: quantas unidades restam (a última some ou desativa o atalho).
  final int? quantity;

  /// Agrupamento dentro da região (cantrip, rank:N, focus, innate...).
  final String? group;
  final List<CapStep> steps;

  /// Dados para quem executa (arma, magia, item, ação concedida...).
  final Map<String, dynamic> data;

  bool get blocked => states.any(blockingStates.contains);
  bool get visible => presentation != CapPresentation.hidden && presentation != CapPresentation.indicator && !states.contains(CapState.hidden);
  bool get isActive => states.contains(CapState.active);
}

/// Resultado da classificação (árvore de decisão).
class CapClass {
  const CapClass(this.activation, this.presentation, this.natures);
  final CapActivation activation;
  final CapPresentation presentation;
  final Set<CapNature> natures;
}

List<String> _traits(Map m) => [
      for (final t in ((m['traits'] is List ? m['traits'] : '${m['traits'] ?? ''}'.split(',')) as List))
        '$t'.trim().toLowerCase(),
    ]..removeWhere((t) => t.isEmpty);

/// Ramo "Ação" da árvore: natureza e ativação de uma ação executável.
CapClass classifyAction(Map ability, Map action, {bool spell = false, bool item = false}) {
  final traits = {..._traits(ability), ..._traits(action)};
  final natures = <CapNature>{};
  final attack = action['check'] == 'attack' || traits.contains('attack') || action['nature'] == 'attack';
  if (attack) {
    natures.add(CapNature.attack);
    if (spell || traits.contains('magical') || traits.contains('spell')) {
      natures.add(CapNature.spell); // ataque mágico
    } else if (action['weapon'] == null) {
      natures.add(CapNature.maneuver); // desarmado / especial
    }
  } else if (spell) {
    natures.add(CapNature.spell);
  } else if (item) {
    natures.add(CapNature.itemUse);
  } else {
    natures.add(action['move'] != null || action['moveMode'] != null ? CapNature.movement : CapNature.activity);
  }
  if (action['selfHeal'] != null || traits.contains('healing')) natures.add(CapNature.healing);
  if (traits.contains('stance')) natures.add(CapNature.stance);
  if (traits.contains('aura')) natures.add(CapNature.aura);
  if (traits.contains('polymorph') || traits.contains('morph')) natures.add(CapNature.transformation);
  if (traits.contains('summon')) natures.add(CapNature.summon);
  if (action['check'] == 'save') natures.add(CapNature.utility);

  final CapActivation activation;
  if (action['toggle'] == true || ability['toggle'] == true) {
    activation = CapActivation.toggle;
  } else if (action['cost'] == 'reaction') {
    activation = CapActivation.reaction;
  } else if (traits.contains('stance') || action['persistent'] == true || (action['effects'] is Map && action['until'] != null)) {
    activation = CapActivation.activatePersistent;
  } else if ('${action['trigger'] ?? ''}'.isNotEmpty && action['cost'] == 'free') {
    activation = CapActivation.triggered;
  } else {
    activation = CapActivation.manual;
  }
  final presentation = switch (activation) {
    CapActivation.toggle || CapActivation.activatePersistent => CapPresentation.toggle,
    CapActivation.reaction => CapPresentation.reactionConfig,
    _ => CapPresentation.direct,
  };
  return CapClass(activation, presentation, natures);
}

/// Ramo "Habilidade" da árvore: habilidade sem ação executável.
CapClass classifyAbility(Map ability) {
  final traits = _traits(ability);
  if (ability['toggle'] == true) return const CapClass(CapActivation.toggle, CapPresentation.toggle, {CapNature.passive});
  final acts = originalText(ability['actions']).toLowerCase();
  if (acts.startsWith('reaction')) {
    return CapClass(CapActivation.reaction, CapPresentation.reactionConfig,
        {traits.contains('attack') ? CapNature.attack : CapNature.utility});
  }
  if ('${ability['trigger'] ?? ''}'.isNotEmpty) {
    return const CapClass(CapActivation.triggered, CapPresentation.indicator, {CapNature.passive});
  }
  if (situationalOf(ability).isNotEmpty || ability['condition'] != null) {
    return const CapClass(CapActivation.conditional, CapPresentation.indicator, {CapNature.passive});
  }
  return const CapClass(CapActivation.automatic, CapPresentation.hidden, {CapNature.passive});
}

/// Ataque de oportunidade / Golpe Reativo: a configuração da reação vale
/// para o pedido automático da mesa (perguntar, sempre, nunca).
const opportunityIds = {'reactive_strike', 'attack_of_opportunity', 'opportunity_attack'};
const opportunityKey = 'react:opportunity';

/// Configuração de uma reação: ask (pergunta), auto (sempre usa) ou off.
String reactionMode(Map? state, String key) {
  final v = (state?['reactions'] as Map?)?[key];
  return v == 'auto' || v == 'off' ? v as String : 'ask';
}

void setReactionMode(Map<String, dynamic> state, String key, String mode) {
  final r = Map<String, dynamic>.from((state['reactions'] as Map?) ?? const {});
  if (mode == 'ask') {
    r.remove(key);
  } else {
    r[key] = mode;
  }
  if (r.isEmpty) {
    state.remove('reactions');
  } else {
    state['reactions'] = r;
  }
}

/// Alternáveis ligados (ex.: ataques não letais).
bool toggleOn(Map? state, String id) => ((state?['toggles'] as List?) ?? const []).contains(id);

void setToggle(Map<String, dynamic> state, String id, bool on) {
  final list = [...((state['toggles'] as List?) ?? const []).map((e) => '$e')]..remove(id);
  if (on) list.add(id);
  if (list.isEmpty) {
    state.remove('toggles');
  } else {
    state['toggles'] = list;
  }
}

/// Um recurso da barra de cima (pips de ação, reação, espaços por círculo,
/// pontos de foco). Clicar filtra as capacidades que usam o recurso.
class HotbarResource {
  const HotbarResource(this.id, {required this.total, required this.left, this.rank});
  final String id;
  final int total;
  final int left;
  final int? rank;
}

/// Ações por turno do sistema (`combat.actions` com `perTurn`).
int perTurn(RulesEngine e, String id) {
  final def = ((e.system.combat['actions'] as List?) ?? const [])
      .whereType<Map>()
      .where((d) => d['id'] == id && d['perTurn'] != null)
      .firstOrNull;
  return ((def?['perTurn'] as num?) ?? 0).toInt();
}

int _used(Map used, String id) => ((used[id] as num?) ?? 0).toInt();

/// Quanto o custo pede de cada recurso do turno: (id, quantidade).
(String, int)? costNeed(Object? cost) => switch (cost) {
      num n => ('action', n.toInt()),
      'action' => ('action', 1),
      'reaction' => ('reaction', 1),
      _ => null,
    };

/// Dá para pagar [cost] com o que resta em [used]?
bool canPay(RulesEngine e, Map used, Object? cost) {
  final need = costNeed(cost);
  if (need == null) return true;
  final max = perTurn(e, need.$1);
  if (max <= 0) return true;
  return _used(used, need.$1) + need.$2 <= max;
}

/// Gasta [cost] em [used]. Falso (e nada muda) se não houver.
bool pay(RulesEngine e, Map used, Object? cost) {
  if (!canPay(e, used, cost)) return false;
  final need = costNeed(cost);
  if (need == null || perTurn(e, need.$1) <= 0) return true;
  used[need.$1] = _used(used, need.$1) + need.$2;
  return true;
}

/// Custo de uma magia pelo tempo de conjuração (PF2e/SF2e).
Object spellCost(Map sp) {
  final t = '${sp['castingTime'] ?? sp['actions'] ?? ''}'.toLowerCase();
  if (t.contains('reaction')) return 'reaction';
  if (t.contains('free')) return 'free';
  if (t.startsWith('three')) return 3;
  if (t.startsWith('two')) return 2;
  if (t.contains('minute') || t.contains('hour')) return 'special';
  return 1;
}

/// Custo variável ("Single Action to Three Actions"): as opções de ações.
List<int> spellCostRange(Map sp) {
  final t = '${sp['castingTime'] ?? ''}'.toLowerCase();
  if (!t.contains(' to ') && !t.contains(' or ')) return const [];
  int n(String w) => w.startsWith('three') ? 3 : (w.startsWith('two') ? 2 : 1);
  final parts = t.split(RegExp(r'\s+(?:to|or)\s+'));
  if (parts.length != 2) return const [];
  final a = n(parts[0].trim()), b = n(parts[1].trim());
  if (t.contains(' or ')) return a == b ? const [] : [a, b];
  return [for (var i = a; i <= b; i++) i];
}

/// Contexto do momento: modo da mesa, vez, movimento, mãos, condições.
class HotbarContext {
  const HotbarContext({
    required this.mode,
    this.myTurn = true,
    this.moveMode = 'walk',
    this.moveSquares = const {'walk': 6},
    this.conditions = const {},
    this.freeHands = 2,
    this.hasShield = false,
    this.hiding = false,
  });

  final TableMode mode;
  final bool myTurn;
  final String moveMode;

  /// Deslocamento de cada modo que a criatura tem (sem 'walk' = não anda).
  final Map<String, int> moveSquares;
  final Set<String> conditions;
  final int freeHands;
  final bool hasShield;
  final bool hiding;

  bool get exploration => mode == TableMode.exploration;
}

/// Gerenciador de ações: monta as capacidades de um personagem ou criatura.
class ActionManager {
  ActionManager(this.engine);
  final RulesEngine engine;

  // ------------------------------------------------------------ Estados

  /// Estados ligados ao custo e à vez: sem ações/reação, fora da vez.
  void _costStates(Capability cap, Map used, HotbarContext ctx) {
    final cost = cap.cost;
    final offTurnOk = cost == 'reaction' || cost == 'free';
    if (!ctx.myTurn && !offTurnOk) {
      cap.states.add(CapState.disabled);
      return;
    }
    if (!canPay(engine, used, cost)) cap.states.add(CapState.insufficientActions);
  }

  Set<String> _resourcesFor(Object? cost, [Iterable<String> more = const []]) => {
        if (costNeed(cost) case (final id, _)) id,
        if (cost == 'free') 'free',
        ...more,
      };

  // ------------------------------------------------------------ Básicas

  /// Ações básicas do sistema conforme os modos de movimento, as condições,
  /// o escudo e as mãos livres (ex.: quem só escava não salta; caído pode
  /// Rastejar e Levantar-se).
  List<Capability> basicActions(Map used, HotbarContext ctx) {
    final out = <Capability>[];
    final walks = ctx.moveSquares.containsKey('walk');
    // Ações que trocam de lugar com o estado (José, 31/12), como Esconder-se
    // vira Revelar-se: caído, Caminhar vira Rastejar e Deitar vira
    // Levantar-se (sem Passo nem Saltar); escondido, Caminhar vira
    // Esgueirar-se (Esgueirar-se só aparece escondido).
    final byId = {for (final a in engine.basicActions) '${a['id']}': a};
    final prone = ctx.conditions.contains('prone');
    final swap = <String, String>{
      if (prone) ...{'stride': 'crawl', 'drop_prone': 'stand'} else if (ctx.hiding) 'stride': 'sneak',
    };
    final placed = swap.values.where(byId.containsKey).toSet();
    for (final orig in engine.basicActions) {
      final origId = '${orig['id']}';
      if (placed.contains(origId)) continue;
      if (prone && const {'step', 'leap'}.contains(origId)) continue;
      if (origId == 'sneak' && !ctx.hiding) continue;
      final a = byId[swap[origId]] ?? orig;
      final id = '${a['id']}';
      if (a['needsShield'] == true && !ctx.hasShield) continue;
      final needMode = a['requiresMode'] as String?;
      if (needMode != null && !ctx.moveSquares.containsKey(needMode)) continue;
      if (!walks && const {'stride', 'step', 'leap', 'crawl'}.contains(id)) continue;
      final needCond = ((a['requiresCondition'] as List?) ?? const []).map((e) => '$e');
      if (needCond.isNotEmpty && !needCond.any(ctx.conditions.contains)) continue;
      final blockCond = ((a['blockedByCondition'] as List?) ?? const []).map((e) => '$e');
      if (blockCond.any(ctx.conditions.contains)) continue;
      // Esconder-se vira Revelar-se (sem custo) enquanto escondido.
      if (id == 'hide' && ctx.hiding) {
        out.add(Capability(
          id: 'basic:reveal',
          kind: 'basic',
          name: null,
          origin: CapOrigin.system,
          natures: {CapNature.interaction},
          region: HotbarRegion.common,
          data: {'reveal': true, 'action': a},
        ));
        continue;
      }
      final cost = a['cost'];
      final cls = classifyAction(a, a);
      final cap = Capability(
        id: 'basic:$id',
        kind: 'basic',
        name: a['name'],
        description: a['description'],
        origin: CapOrigin.system,
        natures: cls.natures,
        region: a['region'] == 'special' ? HotbarRegion.special : (cost == 'reaction' ? HotbarRegion.passives : HotbarRegion.common),
        activation: cls.activation,
        // "hotbar": false = só na lista de ações da ficha (sem efeito na mesa,
        // como Apontar ou Perceber Intenções).
        presentation: a['hotbar'] == false
            ? CapPresentation.hidden
            : needCond.isNotEmpty
                ? CapPresentation.contextual
                : cls.presentation,
        recovery: cost == 'reaction' ? CapRecovery.roundStart : CapRecovery.unlimited,
        cost: cost,
        resources: _resourcesFor(cost),
        data: {'action': a},
      );
      final blockedModes = ((a['blockedInModes'] as List?) ?? const []).map((e) => '$e');
      if (blockedModes.contains(ctx.moveMode)) {
        cap.states.add(CapState.disabled);
        out.add(_withReason(cap, 'cap.reason.mode'));
        continue;
      }
      final hands = (a['requiresFreeHands'] as num?)?.toInt() ?? 0;
      if (ctx.freeHands < hands) {
        cap.states.add(CapState.invalidEquipment);
        out.add(_withReason(cap, 'anc.needHands', {'n': '$hands'}));
        continue;
      }
      _costStates(cap, used, ctx);
      out.add(cap);
    }
    return out;
  }

  Capability _withReason(Capability c, String reason, [Map<String, String> args = const {}]) => Capability(
        id: c.id,
        kind: c.kind,
        name: c.name,
        description: c.description,
        origin: c.origin,
        natures: c.natures,
        region: c.region,
        activation: c.activation,
        presentation: c.presentation,
        recovery: c.recovery,
        cost: c.cost,
        resources: c.resources,
        states: c.states,
        reason: reason,
        reasonArgs: args,
        quantity: c.quantity,
        group: c.group,
        steps: c.steps,
        data: c.data,
      );

  /// Motivo padrão pelo estado mais forte.
  Capability _explained(Capability c) {
    if (c.reason != null || !c.blocked) return c;
    final key = c.states.contains(CapState.disabled)
        ? 'turn.notYours'
        : c.states.contains(CapState.insufficientActions)
            ? 'bar.noActions'
            : c.states.contains(CapState.insufficientResource)
                ? 'spell.noSlots'
                : c.states.contains(CapState.exhausted)
                    ? 'anc.usedUp'
                    : c.states.contains(CapState.cooldown)
                        ? 'ability.waiting'
                        : 'cap.reason.unavailable';
    return _withReason(c, key);
  }

  // ------------------------------------------------------------ Personagem

  /// Todas as capacidades do personagem para o momento [ctx].
  List<Capability> forCharacter(Character c, HotbarContext ctx) {
    final e = engine;
    final used = c.actionsUsed;
    final out = <Capability>[...basicActions(used, ctx)];

    // Ataques recalculados pelo equipamento: arma na mão principal (corpo a
    // corpo ou a distância), segunda arma, sem arma = desarmado.
    Map<String, dynamic>? weaponIn(String slot) {
      final i = c.item(c.equipped[slot]);
      return i != null && i['kind'] == 'weapon' && e.weaponBase(i['baseId']) != null ? i : null;
    }

    // Desarmado padrão: o punho (corpo a corpo). Antes pegava a primeira arma
    // "desarmada" da lista, que no SF2e é o Lançador de Discos (à distância).
    // Corpo a corpo primeiro: o ataque sem arma na mão é sempre um golpe com o corpo.
    // Corpo a corpo primeiro, mantendo a ordem (o punho continua à frente).
    final all = e.unarmedAttacks(c) ?? [e.fistBase];
    final naturals = [...all.where((w) => w['ranged'] != true), ...all.where((w) => w['ranged'] == true)];
    // Golpes do compêndio não estão nas armas do sistema: levam os dados junto.
    Map<String, dynamic> unarmedItem(Map<String, dynamic> u) =>
        {'kind': 'weapon', 'baseId': u['id'], 'name': u['name'], if (e.weaponBase(u['id']) == null) 'natural': u};
    final mainW = weaponIn('mainHand');
    final main = mainW ?? (naturals.isEmpty ? null : unarmedItem(naturals.first));
    final off = weaponIn('offHand');
    void attack(String id, Map<String, dynamic> w, String hand, {bool unarmed = false}) {
      final base = e.weaponBase(w['baseId']) ?? w['natural'] as Map?;
      final ranged = base?['ranged'] == true;
      // Munição: disparos prontos (carregados, reserva ou a mágica escolhida).
      final ammo = unarmed ? null : e.ammoHud(c, w);
      final ready = ammo == null ? null : e.readyShots(c, w);
      final reloadable = ammo != null && e.canReload(c, w);
      final cap = Capability(
        id: id,
        kind: 'attack',
        name: w['name'],
        origin: unarmed ? CapOrigin.system : CapOrigin.weapon,
        natures: {CapNature.attack, if (unarmed) CapNature.maneuver},
        region: HotbarRegion.common,
        cost: 1,
        resources: {'action', if (ammo != null) 'ammo'},
        quantity: ready,
        recovery: ammo == null ? CapRecovery.unlimited : CapRecovery.reload,
        data: {'weapon': w, 'hand': hand, 'ranged': ranged, 'unarmed': unarmed, 'ammo': ?ammo},
      );
      _costStates(cap, used, ctx);
      // Vazia com reserva: o clique recarrega (gasta a ação); sem reserva, trava.
      if (ready != null && ready <= 0 && !reloadable) {
        cap.states.add(CapState.insufficientResource);
        out.add(_withReason(cap, 'ammo.emptyNoSpare'));
      } else {
        out.add(cap);
      }
      if (!unarmed && ranged && w['id'] != null && e.ammoFamilyOf(w) != null) {
        final wName = w['name'] is Map ? (w['name'] as Map)['pt'] ?? originalText(w['name'], '') : '${w['name']}';
        // Recarregar: ações da recarga da arma (mínimo 1). Some quando a
        // munição comum é de graça ou a mágica está em uso.
        if (ammo != null && !e.normalAmmoFree(w)) {
          final rc = Capability(
            id: 'reload:${w['id']}',
            kind: 'reload',
            name: {'en': 'Reload: ${originalText(w['name'], '')}', 'pt': 'Recarregar: $wName'},
            origin: CapOrigin.weapon,
            natures: {CapNature.itemUse},
            region: HotbarRegion.common,
            cost: max(1, e.reloadOf(w)),
            resources: {'action'},
            quantity: ammo.reserve,
            data: {'weapon': w},
          );
          _costStates(rc, used, ctx);
          if (!reloadable) {
            rc.states.add(CapState.insufficientResource);
            out.add(_withReason(rc, ammo.reserve <= 0 ? 'ammo.emptyNoSpare' : 'ammo.full'));
          } else {
            out.add(_explained(rc));
          }
        }
        // Verificar munição (livre): estado e troca para munição mágica.
        out.add(Capability(
          id: 'ammoCheck:${w['id']}',
          kind: 'ammoCheck',
          name: {'en': 'Check ammo: ${originalText(w['name'], '')}', 'pt': 'Verificar munição: $wName'},
          origin: CapOrigin.weapon,
          natures: {CapNature.itemUse},
          region: HotbarRegion.common,
          cost: 0,
          data: {'weapon': w},
        ));
      }
    }

    if (main != null) attack('attack:main', main, 'bar.mainHand', unarmed: mainW == null);
    if (off != null && off['id'] != main?['id']) attack('attack:off', off, 'bar.offHand');
    for (final (i, u) in naturals.indexed) {
      if (main?['baseId'] == u['id']) continue;
      attack(i == 0 ? 'attack:unarmed' : 'attack:unarmed:${u['id']}', unarmedItem(u), 'bar.unarmed', unarmed: true);
    }

    // Ações das habilidades (classe, talentos, ancestralidade).
    final freeHands = ctx.freeHands;
    for (final ga in e.actionsOf(c)) {
      final cls = classifyAction(ga.ability, ga.action);
      final origin = switch (ga.source) {
        'ancestry' => CapOrigin.ancestry,
        'feat' => CapOrigin.feat,
        _ => CapOrigin.classFeature,
      };
      final cap = Capability(
        id: ga.key,
        kind: 'ability',
        name: ga.name,
        description: ga.ability['description'] ?? ga.ability['text'] ?? ga.ability['summary'],
        origin: origin,
        natures: cls.natures,
        region: cls.presentation == CapPresentation.reactionConfig ? HotbarRegion.passives : HotbarRegion.classTab,
        activation: cls.activation,
        presentation: cls.presentation,
        recovery: ga.action['frequency'] != null ? CapRecovery.dailyPreparation : CapRecovery.unlimited,
        cost: ga.cost,
        resources: _resourcesFor(ga.cost, [if (ga.action['frequency'] != null) 'uses']),
        group: ga.source,
        data: {'granted': ga},
      );
      if (c.activeEffects.any((x) => x['abilityId'] == ga.key)) {
        cap.states.add(CapState.active);
      } else {
        if (e.frequencyLeft(c, ga.action, ga.key) <= 0) cap.states.add(CapState.exhausted);
        final need = (ga.action['requiresFreeHands'] as num?)?.toInt() ?? 0;
        if (freeHands < need) {
          cap.states.add(CapState.invalidEquipment);
          out.add(_withReason(cap, 'anc.needHands', {'n': '$need'}));
          continue;
        }
        _costStates(cap, used, ctx);
      }
      out.add(_explained(cap));
    }

    // Reações das habilidades (talentos com "Reaction"): configuráveis.
    for (final (f, source) in e.abilitiesOf(c)) {
      if (grantedActionsOf(f).isNotEmpty) continue;
      final aid = abilityId(f);
      // Golpe Reativo / Ataque de Oportunidade é sempre uma reação.
      // Reação pelo custo ("cost": "reaction") também conta, como na mesa.
      final base = classifyAbility(f);
      final cls = opportunityIds.contains(aid)
          ? const CapClass(CapActivation.reaction, CapPresentation.reactionConfig, {CapNature.attack})
          : base.activation != CapActivation.reaction && base.activation != CapActivation.toggle && isReactionAbility(f)
              ? const CapClass(CapActivation.reaction, CapPresentation.reactionConfig, {CapNature.utility})
              : base;
      if (cls.activation != CapActivation.reaction && cls.activation != CapActivation.toggle) continue;
      final reaction = cls.activation == CapActivation.reaction;
      final key = opportunityIds.contains(aid) ? opportunityKey : 'react:$aid';
      final cap = Capability(
        id: reaction ? key : 'toggle:$aid',
        kind: reaction ? 'reaction' : 'toggle',
        name: f['name'],
        description: f['description'] ?? f['text'] ?? f['summary'],
        origin: source == 'ancestry' ? CapOrigin.ancestry : (source == 'feat' ? CapOrigin.feat : CapOrigin.classFeature),
        natures: cls.natures,
        region: HotbarRegion.passives,
        activation: cls.activation,
        presentation: cls.presentation,
        recovery: reaction ? CapRecovery.roundStart : CapRecovery.manual,
        cost: reaction ? 'reaction' : null,
        resources: reaction ? {'reaction'} : {},
        data: {'ability': f, 'mode': reaction ? reactionMode(c.hotbarState, key) : null},
      );
      if (!reaction && toggleOn(c.hotbarState, cap.id)) cap.states.add(CapState.active);
      if (reaction && !canPay(e, used, 'reaction')) cap.states.add(CapState.insufficientActions);
      out.add(_explained(cap));
    }

    // Itens equipados que concedem ações ou magias.
    for (final (item, g) in e.itemGrants(c)) {
      if (g['kind'] == 'spell') {
        final sp = e.spellById(g['spellId']);
        if (sp != null) out.add(_spellCap(c, Map<String, dynamic>.from(sp), used, ctx, fromItem: item, grant: g));
        continue;
      }
      final left = _usesLeft(item, g);
      final cap = Capability(
        id: 'grant:${item['id']}:${g['name']}',
        kind: 'grant',
        name: g['name'],
        description: g['description'],
        origin: CapOrigin.equipment,
        natures: classifyAction(item, g, item: true).natures,
        region: HotbarRegion.items,
        cost: g['cost'],
        resources: _resourcesFor(g['cost'], [if (g['uses'] != null) 'uses']),
        quantity: g['uses'] == null ? null : left,
        recovery: g['uses'] == null ? CapRecovery.unlimited : CapRecovery.dailyPreparation,
        data: {'item': item, 'grant': g},
      );
      if (g['uses'] != null && left <= 0) cap.states.add(CapState.exhausted);
      _costStates(cap, used, ctx);
      out.add(_explained(cap));
    }

    // Consumíveis do inventário (com quantidade): beber/usar ou arremessar.
    for (final item in c.inventory) {
      if (!(item['use'] is Map || e.isConsumable(item))) continue;
      if ((item['use'] as Map?)?['treatWounds'] == true) continue; // fora do combate
      final qty = (item['qty'] as num?)?.toInt() ?? 1;
      // Munição (José, 28/12): a comum só carrega as armas (fora da hotbar);
      // a mágica é um disparo de uma arma à distância equipada da família.
      if (ammoFamilyOfItem(item) != null) {
        if (!isMagicAmmo(item)) continue;
        final w = e.magicShotWeapon(c, item);
        final cap = Capability(
          id: 'ammoShot:${item['id']}',
          kind: 'ammoShot',
          name: item['name'],
          origin: CapOrigin.consumable,
          natures: {CapNature.attack},
          region: HotbarRegion.items,
          cost: 1,
          resources: {'action'},
          quantity: qty,
          recovery: CapRecovery.none,
          data: {'item': item, 'weapon': ?w, 'ranged': true},
        );
        if (qty <= 0) cap.states.add(CapState.exhausted);
        _costStates(cap, used, ctx);
        if (w == null) {
          cap.states.add(CapState.insufficientResource);
          out.add(_withReason(cap, 'ammo.needWeapon'));
        } else {
          out.add(_explained(cap));
        }
        continue;
      }
      // Arma que se gasta (bomba, granada): ataque com o item, sem "consumir".
      final strike = e.isAttackItem(item);
      if (strike && !e.spentOnAttack(item)) continue;
      // Granada/bomba sem dano (fumaça, antimagia): só arremessa.
      final thrownOnly = !strike && e.isThrownItem(item);
      final cap = Capability(
        id: 'item:${item['id']}',
        kind: 'item',
        name: item['name'],
        origin: CapOrigin.consumable,
        natures: {strike || thrownOnly ? CapNature.attack : CapNature.itemUse, if ((item['use'] as Map?)?['heal'] != null) CapNature.healing},
        region: HotbarRegion.items,
        cost: 1,
        resources: {'action'},
        quantity: qty,
        recovery: CapRecovery.none,
        steps: [
          CapStep(SubTabKind.form, [
            if (strike)
              const CapOption('strike', key: 'inv.strike', cost: 1)
            else if (thrownOnly)
              const CapOption('throw', key: 'inv.throw', cost: 1)
            else ...[
              const CapOption('consume', key: 'inv.consume', cost: 1),
              const CapOption('throw', key: 'inv.throw', cost: 1),
            ],
          ]),
        ],
        data: {'item': item},
      );
      if (qty <= 0) cap.states.add(CapState.exhausted);
      _costStates(cap, used, ctx);
      out.add(_explained(cap));
    }

    // Magias (truques, por círculo, foco) e inatas.
    for (final k in c.spells) {
      final sp = k['custom'] == true ? k : e.spellById(k['id']);
      if (sp == null) continue;
      out.add(_spellCap(c, Map<String, dynamic>.from(sp), used, ctx, prepared: k['prepared'] == true));
    }
    for (final sp in e.innateSpellsOf(c)) {
      out.add(_spellCap(c, sp, used, ctx));
    }

    out.add(_nonlethal(c.hotbarState));
    _companionCaps(c, out, used, ctx);
    // Transferir Vitalidade do Místico (SF2e; José, 30/12): ação especial
    // que gasta a Rede de Vitalidade.
    if (hasVitalityNetwork(e, c)) {
      final left = vitalityLeft(c);
      final vit = Capability(
        id: 'vitality:transfer',
        kind: 'vitality',
        name: {'pt': 'Transferir Vitalidade', 'en': 'Transfer Vitality'},
        description: {
          'pt': 'Até ${min(transferCap(c), vitalityMax(c))} PV da Rede de Vitalidade ($left/${vitalityMax(c)}) para você ou um aliado do vínculo a até 18 m.',
          'en': 'Up to ${min(transferCap(c), vitalityMax(c))} HP from your vitality network ($left/${vitalityMax(c)}) to you or a bonded ally within 60 feet.',
        },
        origin: CapOrigin.classFeature,
        natures: {CapNature.utility},
        region: HotbarRegion.special,
        cost: 1,
        resources: _resourcesFor(1, const []),
        quantity: left,
        recovery: CapRecovery.refocus,
      );
      if (left <= 0) vit.states.add(CapState.insufficientResource);
      _costStates(vit, used, ctx);
      out.add(_explained(vit));
    }
    // Mudar de Forma da ancestralidade (kitsune, tanuki...; José, 30/12).
    if (e.changeShapeForms(c).isNotEmpty) {
      final shape = Capability(
        id: 'shape:change',
        kind: 'shape',
        name: {'pt': 'Mudar de Forma', 'en': 'Change Shape'},
        description: c.form?['kind'] == 'shape' ? c.form!['name'] : null,
        origin: CapOrigin.ancestry,
        natures: {CapNature.transformation},
        region: HotbarRegion.special,
        cost: 1,
        resources: _resourcesFor(1, const []),
        states: {if (c.form?['kind'] == 'shape') CapState.active},
      );
      _costStates(shape, used, ctx);
      out.add(_explained(shape));
    }
    return _formCaps(c, out, used, ctx);
  }

  /// Ações especiais de invocar familiar, companheiro e drone (uma por
  /// fonte; José, 30/12). Grátis: o companheiro já está com você.
  void _companionCaps(Character c, List<Capability> out, Map used, HotbarContext ctx) {
    for (final comp in c.companions) {
      final kind = '${comp['kind']}';
      out.add(_explained(Capability(
        id: 'companion:${comp['id']}',
        kind: 'companion',
        name: {'pt': 'Invocar ${_companionPt(kind)}', 'en': 'Summon ${_companionEn(kind)}'},
        description: comp['name'],
        origin: CapOrigin.classFeature,
        natures: {CapNature.summon},
        region: HotbarRegion.special,
        cost: 'free',
        data: {'companion': comp},
      )));
    }
  }

  static String _companionPt(String kind) => switch (kind) { 'familiar' => 'familiar', 'drone' => 'drone', _ => 'companhia animal' };
  static String _companionEn(String kind) => switch (kind) { 'familiar' => 'familiar', 'drone' => 'drone', _ => 'animal companion' };

  /// Forma temporária: disfarce ganha "Desfazer disfarce" (livre); forma de
  /// batalha troca armas e magias pelos golpes e habilidades da criatura e
  /// ganha "Dispensar forma" (1 ação).
  List<Capability> _formCaps(Character c, List<Capability> out, Map used, HotbarContext ctx) {
    final f = c.form;
    // Mudar de Forma: volta pela própria ação (1 ação), sem "Desfazer".
    if (f == null || f['kind'] == 'shape') return out;
    final transform = f['kind'] == 'transform' && f['creature'] is Map;
    var list = out;
    if (transform) {
      const drop = {'attack', 'reload', 'ammoCheck', 'ammoShot', 'spell', 'grant'};
      final cr = {...Map<String, dynamic>.from(f['creature'] as Map), 'actionsUsed': used};
      final caps = forCreature(cr, ctx,
          strikes: creatureStrikes(cr, unarmedName: 'Strike'),
          abilities: [for (final a in ((cr['abilities'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(a)]);
      list = [
        ...out.where((x) => !drop.contains(x.kind)),
        ...caps.where((x) => x.kind == 'strike' || x.kind == 'creatureAbility'),
      ];
    }
    final end = Capability(
      id: 'form:end',
      kind: 'formEnd',
      name: transform ? {'pt': 'Dispensar forma', 'en': 'Dismiss form'} : {'pt': 'Desfazer disfarce', 'en': 'Drop disguise'},
      description: f['name'],
      origin: CapOrigin.effect,
      natures: {CapNature.transformation},
      region: HotbarRegion.special,
      cost: transform ? 1 : 'free',
      data: {'form': f},
    );
    _costStates(end, used, ctx);
    return [...list, _explained(end)];
  }

  /// Alternável de todos: ataques não letais.
  Capability _nonlethal(Map? state) => Capability(
        id: 'toggle:nonlethal',
        kind: 'toggle',
        name: null,
        origin: CapOrigin.system,
        natures: {CapNature.attack, CapNature.passive},
        region: HotbarRegion.passives,
        activation: CapActivation.toggle,
        presentation: CapPresentation.toggle,
        recovery: CapRecovery.manual,
        states: {if (toggleOn(state, 'toggle:nonlethal')) CapState.active},
      );

  int _usesLeft(Map<String, dynamic> item, Map<String, dynamic> g) =>
      ((g['uses'] as num?) ?? 0).toInt() - ((item['usesSpent'] as Map?)?['${g['name'] ?? g['spellId']}'] as num? ?? 0).toInt();

  /// Espaços que restam por círculo (índice 0 = 1º círculo).
  List<int> slotsLeft(Character c) {
    final slots = engine.spellSlots(c);
    return [for (var l = 1; l <= slots.length; l++) slots[l - 1] - (c.slotsUsed['$l'] ?? 0)];
  }

  int focusMax(Character c) => (((engine.spellCfg['focus'] as Map?)?['max'] as num?) ?? 3).toInt();
  int focusLeft(Character c) => focusMax(c) - (c.slotsUsed['focus'] ?? 0);

  Capability _spellCap(Character c, Map<String, dynamic> sp, Map used, HotbarContext ctx,
      {bool prepared = true, Map<String, dynamic>? fromItem, Map<String, dynamic>? grant}) {
    final e = engine;
    final innate = sp['innate'] == true;
    final cantrip = e.isCantrip(sp);
    final focus = sp['focus'] == true;
    final level = innate && !cantrip
        ? (sp['innateRank'] as num?)?.toInt() ?? 1
        : (sp['level'] as num?)?.toInt() ?? 0;
    final cost = spellCost(sp);
    final range = spellCostRange(sp);
    final left = slotsLeft(c);
    final prepares = e.casterClasses(c).any((x) => (x.$1['spellcasting'] as Map)['prepared'] == true);
    final group = fromItem != null
        ? 'item'
        : innate
            ? 'innate'
            : focus
                ? 'focus'
                : cantrip
                    ? 'cantrip'
                    : 'rank:$level';
    final steps = <CapStep>[];
    // Magia que melhora por grau (José, 30/12): com "perguntar o grau" nas
    // opções do jogo, escolhe entre os graus com espaço; senão, o menor.
    final usesSlot = fromItem == null && !innate && !focus && !cantrip && level > 0;
    if (usesSlot && askSpellRank && (!prepares || SpellHeightening.heightens(e.system.id, sp))) {
      final ranks = [for (var l = level; l <= left.length; l++) if (left[l - 1] > 0) l];
      if (ranks.length > 1) {
        steps.add(CapStep(SubTabKind.rank, [
          for (final r in ranks)
            CapOption('$r', key: e.spellCfg['model'] == 'ranks' ? 'spell.rankN' : 'spell.levelN', args: {'n': '$r'}, value: r),
        ]));
      }
    }
    if (range.isNotEmpty) {
      steps.add(CapStep(SubTabKind.variableCost, [
        for (final n in range) CapOption('$n', key: 'cap.actions', args: {'n': '$n'}, cost: n, value: n),
      ]));
    }
    final variants = ((sp['variants'] as List?) ?? const []).whereType<Map>().toList();
    if (variants.isNotEmpty) {
      steps.insert(0, CapStep(SubTabKind.variant, [
        for (final v in variants) CapOption('${v['id'] ?? v['name']}', name: v['name'], cost: v['cost']),
      ]));
    }
    final cap = Capability(
      id: fromItem != null ? 'grant:${fromItem['id']}:${sp['id']}' : (innate ? 'innate:${sp['id']}' : 'spell:${sp['id']}'),
      kind: 'spell',
      name: sp['name'],
      description: sp['description'],
      origin: fromItem != null ? CapOrigin.equipment : (innate ? CapOrigin.ancestry : CapOrigin.spell),
      natures: classifyAction(sp, sp, spell: true).natures,
      region: fromItem != null ? HotbarRegion.items : HotbarRegion.classTab,
      activation: cost == 'reaction' ? CapActivation.reaction : CapActivation.manual,
      recovery: cantrip
          ? CapRecovery.unlimited
          : focus
              ? CapRecovery.refocus
              : CapRecovery.dailyPreparation,
      cost: range.isNotEmpty ? range.first : cost,
      resources: _resourcesFor(range.isNotEmpty ? range.first : cost, [
        if (usesSlot) 'slot:$level',
        if (focus) 'focus',
        if (innate) 'innate',
        if (grant?['uses'] != null) 'uses',
      ]),
      group: group,
      steps: steps,
      data: {'spell': sp, 'level': level, 'item': ?fromItem, 'grant': ?grant},
    );
    if (innate && e.innateUsesLeft(c, sp) <= 0) cap.states.add(CapState.exhausted);
    if (grant != null && grant['uses'] != null && _usesLeft(fromItem!, grant) <= 0) cap.states.add(CapState.exhausted);
    if (usesSlot && prepares && !prepared) {
      cap.states.add(CapState.disabled);
      return _withReason(cap, 'spell.notPrepared');
    }
    if (usesSlot && !left.skip(level - 1).any((n) => n > 0)) cap.states.add(CapState.insufficientResource);
    if (focus && focusLeft(c) <= 0) {
      cap.states.add(CapState.insufficientResource);
      _costStates(cap, used, ctx);
      return _withReason(cap, 'cap.reason.noFocus');
    }
    _costStates(cap, used, ctx);
    return _explained(cap);
  }

  /// Recursos do personagem: ações, reação, espaços por círculo e foco.
  List<HotbarResource> resourcesOf(Character c) {
    final out = turnResources(c.actionsUsed);
    final left = slotsLeft(c);
    final slots = engine.spellSlots(c);
    for (var l = 1; l <= slots.length; l++) {
      if (slots[l - 1] > 0) out.add(HotbarResource('slot:$l', total: slots[l - 1], left: left[l - 1], rank: l));
    }
    final hasFocus = c.spells.any((k) => (k['custom'] == true ? k : engine.spellById(k['id']))?['focus'] == true);
    if (hasFocus) out.add(HotbarResource('focus', total: focusMax(c), left: focusLeft(c)));
    return out;
  }

  /// Ações e reação do turno.
  List<HotbarResource> turnResources(Map used) => [
        for (final id in const ['action', 'reaction'])
          if (perTurn(engine, id) > 0)
            // Ações extras (uso negativo) aumentam o total mostrado.
            HotbarResource(id, total: perTurn(engine, id) - min(0, _used(used, id)), left: perTurn(engine, id) - _used(used, id)),
      ];

  // ------------------------------------------------------------ Criatura

  /// Capacidades de uma criatura do bestiário (golpes, habilidades com
  /// ação, ações básicas pelos deslocamentos dela).
  List<Capability> forCreature(Map<String, dynamic> cr, HotbarContext ctx, {required List<Map<String, dynamic>> strikes,
      required List<Map<String, dynamic>> abilities}) {
    final used = (cr['actionsUsed'] as Map?) ?? const {};
    final out = <Capability>[...basicActions(used, ctx)];
    for (final (i, st) in strikes.indexed) {
      final cap = Capability(
        id: 'strike:$i',
        kind: 'strike',
        name: st['name'],
        origin: st['unarmed'] == true ? CapOrigin.system : CapOrigin.weapon,
        natures: {CapNature.attack},
        region: HotbarRegion.common,
        cost: 1,
        resources: {'action'},
        data: {'strike': st, 'ranged': st['kind'] == 'ranged'},
      );
      _costStates(cap, used, ctx);
      out.add(_explained(cap));
    }
    // Invocação/companheiro: dispensar (some do mapa).
    if (cr['summoner'] != null) {
      out.add(_explained(Capability(
        id: 'summon:dismiss',
        kind: 'formEnd',
        name: const {'pt': 'Dispensar invocação', 'en': 'Dismiss summon'},
        origin: CapOrigin.effect,
        natures: {CapNature.summon},
        region: HotbarRegion.special,
        cost: 'free',
      )));
    }
    final spent = (cr['spent'] as Map?) ?? const {};
    final granted = withoutReplaced([
      for (final a in abilities)
        for (final act in grantedActionsOf(a)) GrantedAction(a, act, source: 'creature'),
    ]);
    for (final ga in granted) {
      final cls = classifyAction(ga.ability, ga.action);
      final cap = Capability(
        id: ga.key,
        kind: 'creatureAbility',
        name: ga.name,
        description: ga.ability['text'],
        origin: CapOrigin.custom,
        natures: cls.natures,
        region: cls.presentation == CapPresentation.reactionConfig ? HotbarRegion.passives : HotbarRegion.classTab,
        activation: cls.activation,
        presentation: cls.presentation == CapPresentation.reactionConfig ? CapPresentation.direct : cls.presentation,
        recovery: ga.recharge.isEmpty ? CapRecovery.unlimited : CapRecovery.turnStart,
        cost: ga.cost,
        resources: _resourcesFor(ga.cost),
        data: {'granted': ga},
      );
      if (spent[ga.key] != null) cap.states.add(CapState.cooldown);
      _costStates(cap, used, ctx);
      out.add(_explained(cap));
    }
    // Reações das habilidades da criatura (ex.: Golpe Reativo).
    for (final a in abilities) {
      if (grantedActionsOf(a).isNotEmpty) continue;
      final aid = abilityId(a);
      if (!opportunityIds.contains(aid) && !originalText(a['actions']).toLowerCase().startsWith('reaction')) continue;
      final key = opportunityIds.contains(aid) ? opportunityKey : 'react:$aid';
      final state = cr['hotbarState'] as Map?;
      final cap = Capability(
        id: key,
        kind: 'reaction',
        name: a['name'],
        description: a['text'],
        origin: CapOrigin.custom,
        natures: {opportunityIds.contains(aid) ? CapNature.attack : CapNature.utility},
        region: HotbarRegion.passives,
        activation: CapActivation.reaction,
        presentation: CapPresentation.reactionConfig,
        recovery: CapRecovery.roundStart,
        cost: 'reaction',
        resources: {'reaction'},
        data: {'ability': a, 'mode': reactionMode(state, key)},
      );
      if (!canPay(engine, used, 'reaction')) cap.states.add(CapState.insufficientActions);
      out.add(_explained(cap));
    }
    out.add(_nonlethal(cr['hotbarState'] as Map?));
    return out;
  }
}

/// Filtra pelas capacidades que usam o recurso [resource] (null = todas).
List<Capability> filterByResource(List<Capability> caps, String? resource) =>
    resource == null ? caps : caps.where((c) => c.resources.contains(resource)).toList();

// ------------------------------------------------------------ Modo de jogo

/// Tema de uma capacidade para o filtro por modo de jogo.
enum CapTheme { movement, stealth, attack, spell, consumable, perception, interaction, turnOnly, reaction, other }

/// Ações básicas de furtividade e de percepção (IDs do PF2e/SF2e).
const stealthActionIds = {'hide', 'sneak', 'take_cover', 'create_diversion', 'avert_gaze', 'reveal'};
const perceptionActionIds = {'seek', 'sense_motive', 'recall', 'point_out'};

/// Ações que só fazem sentido com a ordem de turnos (Atrasar, Preparar,
/// Levantar escudo).
const turnOnlyActionIds = {'delay', 'ready', 'raise_shield'};

/// Classifica [cap] pelo que ela faz na mesa.
CapTheme capTheme(Capability cap) {
  final basic = cap.kind == 'basic' ? cap.id.substring('basic:'.length) : null;
  if (basic != null) {
    if (stealthActionIds.contains(basic)) return CapTheme.stealth;
    if (perceptionActionIds.contains(basic)) return CapTheme.perception;
    if (turnOnlyActionIds.contains(basic)) return CapTheme.turnOnly;
  }
  if (cap.kind == 'reaction' || cap.kind == 'toggle') return CapTheme.reaction;
  if (cap.kind == 'spell') return CapTheme.spell;
  if (cap.kind == 'item' || cap.kind == 'grant') return CapTheme.consumable;
  if (cap.kind == 'attack' || cap.kind == 'strike' || cap.natures.contains(CapNature.attack)) return CapTheme.attack;
  if (cap.natures.contains(CapNature.movement)) return CapTheme.movement;
  if (cap.natures.contains(CapNature.stance)) return CapTheme.turnOnly;
  if (cap.natures.contains(CapNature.spell)) return CapTheme.spell;
  if (cap.natures.contains(CapNature.interaction) && basic != null) return CapTheme.interaction;
  return CapTheme.other;
}

/// O que cada modo da mesa mostra na hotbar. Cada sistema pode ter a sua
/// (ver `lib/ui/hotbar/`); a padrão segue o pedido para PF2e/SF2e:
/// - exploração: movimento, furtividade, ataques (ataque surpresa),
///   percepção e interação; sem magias, consumíveis nem ações de turno;
/// - turnos: movimento, furtividade e magias (preparar algo complexo);
///   consumíveis ainda escondidos;
/// - combate: tudo.
/// Atalhos favoritos e o botão "Mostrar tudo" passam por cima do filtro.
class HotbarModePolicy {
  const HotbarModePolicy({this.hidden = defaultHidden});

  final Map<TableMode, Set<CapTheme>> hidden;

  static const defaultHidden = <TableMode, Set<CapTheme>>{
    TableMode.exploration: {CapTheme.spell, CapTheme.consumable, CapTheme.turnOnly},
    TableMode.turns: {CapTheme.consumable},
    TableMode.combat: {},
  };

  bool shows(Capability cap, TableMode mode) => !(hidden[mode] ?? const {}).contains(capTheme(cap));

  /// Capacidades que o modo [mode] mostra (todas com [showAll]).
  List<Capability> filter(List<Capability> caps, TableMode mode, {bool showAll = false}) =>
      showAll ? caps : [for (final c in caps) if (shows(c, mode)) c];

  /// Quantas o filtro escondeu (para o aviso "N escondidas neste modo").
  int hiddenCount(List<Capability> caps, TableMode mode) => caps.where((c) => !shows(c, mode)).length;
}
