/// Construção de personagem pelos catálogos do compêndio (SF2e).
///
/// O assistente guarda só as decisões num rascunho (`Map` JSON) e a ficha é
/// sempre recalculada a partir dele: voltar uma etapa, trocar uma escolha,
/// cancelar ou reconectar nunca acumula concessões. O mesmo rascunho fica
/// salvo na ficha (`Character.build`), com a origem de cada ajuste.
///
/// Campos do rascunho:
/// - `ancestry`, `heritage`, `ancestryMode` ('standard' | 'alternate'),
///   `ancBoosts` (escolhas dos slots abertos da ancestralidade, na ordem),
///   `ancFlaws` (escolhas dos slots de falha abertos), `altBoosts` (2);
/// - `background`, `bgBoosts` (um por slot);
/// - `classId`, `keyAttr`, `free` (4 aumentos finais distintos);
/// - `ancestryFeat`, `classFeat`, `featChoices` {featId: {grupo: [..]}};
/// - `choices` (escolhas por origem, divindade, eixos da classe),
///   `fallbacks` {chave do ledger: perícia}, `skills` (perícias da classe),
///   `languages`, `manual` {chave: decisão do mestre}, `levels` {nível: {...}}.
library;

import '../games/translations.dart';
import 'ancestry_rules.dart';
import 'house_rules.dart' show ancestryBanned, rarityAllowed;
import 'character.dart';
import 'rules_engine.dart';

/// Um problema que impede confirmar uma etapa.
class BuildIssue {
  const BuildIssue(this.stage, this.code, [this.args = const {}]);
  final String stage;

  /// Chave de texto (`build.err.<code>`).
  final String code;
  final Map<String, String> args;

  @override
  String toString() => '$stage:$code$args';
}

/// Modificadores com a origem de cada ajuste.
class AttributeResult {
  AttributeResult(this.mods, this.sources, this.issues);
  final Map<String, int> mods;

  /// atributo → [(origem, ±1)].
  final Map<String, List<(String, int)>> sources;
  final List<BuildIssue> issues;
}

const buildStages = ['ancestry', 'background', 'class', 'attributes', 'skills', 'feats'];

extension CatalogBuild on RulesEngine {
  /// O sistema tem catálogos do compêndio (criação pelo rascunho).
  bool get usesCatalogBuild => system.raw['catalogInfo'] is Map;

  Map<String, dynamic> get _creation => Map<String, dynamic>.from(((system.raw['catalogInfo'] as Map?)?['creation'] as Map?)?['classes'] as Map? ?? const {});

  /// Máximo no 1º nível (+4) e limiar do aumento parcial (+4).
  int get levelOneMax => (_creation['levelOneMax'] as num?)?.toInt() ?? 4;
  int get partialThreshold => (_creation['partialThreshold'] as num?)?.toInt() ?? 4;
  List<int> get laterBoostLevels => [for (final l in ((_creation['laterBoostLevels'] as List?) ?? const [5, 10, 15, 20])) (l as num).toInt()];

  Map<String, dynamic>? backgroundById(Object? id) => system.listOf('backgrounds').where((b) => b['id'] == id).firstOrNull;
  Map<String, dynamic>? ancestryById(Object? id) => ancestries.where((a) => a['id'] == id).firstOrNull;

  Map<String, dynamic>? heritageById(Map<String, dynamic>? anc, Object? id) =>
      ((anc?['heritages'] as List?) ?? const []).whereType<Map>().where((h) => h['id'] == id).map((h) => Map<String, dynamic>.from(h)).firstOrNull;

  List<List<String>> _slots(Object? v) => [for (final s in ((v as List?) ?? const [])) [for (final a in (s as List)) '$a']];
  List<String?> _picks(Object? v) => [for (final x in ((v as List?) ?? const [])) x == null ? null : '$x'];

  /// Slots de aumento abertos da ancestralidade no pacote padrão.
  List<List<String>> openAncestryBoostSlots(Map<String, dynamic>? anc) => [for (final s in _slots(anc?['boostSlots'])) if (s.length > 1) s];

  /// Slots de falha abertos (sem a falha definida pela herança).
  List<List<String>> openAncestryFlawSlots(Map<String, dynamic>? anc, Map<String, dynamic>? her) {
    final open = [for (final s in _slots(anc?['flawSlots'])) if (s.length > 1) s];
    if ((her?['creation'] as Map?)?['flaw'] != null && open.isNotEmpty) open.removeAt(0);
    return open;
  }

  /// Opções de cada slot do antecedente (o 1º pode depender da divindade).
  List<List<String>> backgroundSlotOptions(Map<String, dynamic> b) {
    final bg = backgroundById(b['background']);
    final slots = _slots(bg?['boostSlots']);
    final dep = (bg?['dependent'] as Map?) ?? const {};
    if (dep['boostSlot0'] != null && slots.isNotEmpty) {
      final deity = _deity(b);
      slots[0] = deity == null ? <String>[] : [for (final a in ((deity['attributes'] as List?) ?? const [])) '$a'];
    }
    return slots;
  }

  /// Quem escolhe cada aumento do antecedente ('player' ou 'gm').
  List<String> backgroundSelectors(Map<String, dynamic> b) {
    final bg = backgroundById(b['background']);
    final slots = _slots(bg?['boostSlots']);
    final sel = [for (final s in ((bg?['boostSelectors'] as List?) ?? const [])) '$s'];
    return [for (var i = 0; i < slots.length; i++) i < sel.length ? sel[i] : 'player'];
  }

  Map<String, dynamic>? _deity(Map<String, dynamic> b) {
    final ch = Map<String, dynamic>.from((b['choices'] as Map?) ?? const {});
    final id = (ch['deity'] as List?)?.firstOrNull;
    if (id == null) return null;
    final known = system.listOf('deities').where((d) => d['id'] == id).firstOrNull;
    if (known != null) return known;
    return {'id': id, 'attributes': ch['deity:attributes'] ?? const [], 'skills': ch['deity:skills'] ?? const []};
  }

  // ------------------------------------------------------------ atributos

  /// Modificadores do rascunho, com a origem de cada ajuste e os problemas
  /// por etapa. Começa com os seis em 0 (nível 1).
  AttributeResult buildAttributes(Map<String, dynamic> b) {
    final ids = [for (final a in system.attributes) '${a['id']}'];
    final mods = {for (final id in ids) id: 0};
    final sources = {for (final id in ids) id: <(String, int)>[]};
    final issues = <BuildIssue>[];
    void add(String? id, int v, String source) {
      if (id == null || !mods.containsKey(id)) return;
      mods[id] = mods[id]! + v;
      sources[id]!.add((source, v));
    }

    final anc = ancestryById(b['ancestry']);
    final her = heritageById(anc, b['heritage']);
    final creation = Map<String, dynamic>.from((her?['creation'] as Map?) ?? const {});
    if (anc != null) {
      if (b['ancestryMode'] == 'alternate') {
        final alt = _picks(b['altBoosts']);
        if (alt.length < 2 || alt.contains(null)) issues.add(const BuildIssue('ancestry', 'boostMissing'));
        if (alt.whereType<String>().toSet().length != alt.whereType<String>().length) issues.add(const BuildIssue('ancestry', 'boostRepeated'));
        for (final a in alt) {
          add(a, 1, 'ancestry:alternate');
        }
      } else {
        final boosted = <String>{};
        final picks = _picks(b['ancBoosts']);
        var open = 0;
        for (final slot in _slots(anc['boostSlots'])) {
          if (slot.length == 1) {
            add(slot.first, 1, 'ancestry');
            boosted.add(slot.first);
          }
        }
        final heritageBoost = creation['boost'] as String?;
        if (heritageBoost != null) {
          add(heritageBoost, 1, 'heritage');
          boosted.add(heritageBoost);
        }
        final excluded = {for (final x in ((creation['excludeFromFree'] as List?) ?? const [])) '$x'};
        for (final slot in _slots(anc['boostSlots'])) {
          if (slot.length == 1) continue;
          final p = open < picks.length ? picks[open] : null;
          open++;
          if (p == null) {
            issues.add(const BuildIssue('ancestry', 'boostMissing'));
          } else if (!slot.contains(p)) {
            issues.add(BuildIssue('ancestry', 'boostNotAllowed', {'attr': p}));
          } else if (excluded.contains(p)) {
            issues.add(BuildIssue('ancestry', 'boostExcluded', {'attr': p}));
          } else if (boosted.contains(p)) {
            issues.add(BuildIssue('ancestry', 'boostRepeated', {'attr': p}));
          } else {
            add(p, 1, 'ancestry:free');
            boosted.add(p);
          }
        }
        // Falhas: fixas, da herança (substitui o slot aberto) ou escolhidas.
        final flawPicks = _picks(b['ancFlaws']);
        var heritageFlaw = creation['flaw'] as String?;
        var f = 0;
        for (final slot in _slots(anc['flawSlots'])) {
          if (slot.length == 1) {
            add(slot.first, -1, 'ancestry');
          } else if (heritageFlaw != null) {
            add(heritageFlaw, -1, 'heritage');
            heritageFlaw = null;
          } else {
            final p = f < flawPicks.length ? flawPicks[f] : null;
            f++;
            if (p == null) {
              issues.add(const BuildIssue('ancestry', 'flawMissing'));
            } else if (!slot.contains(p) || boosted.contains(p)) {
              issues.add(BuildIssue('ancestry', 'flawNotAllowed', {'attr': p}));
            } else {
              add(p, -1, 'ancestry:flaw');
            }
          }
        }
        if (heritageFlaw != null) add(heritageFlaw, -1, 'heritage');
      }
    }

    // Antecedente: um atributo por slot, distintos na etapa.
    final bg = backgroundById(b['background']);
    if (bg != null) {
      final options = backgroundSlotOptions(b);
      final selectors = backgroundSelectors(b);
      final picks = _picks(b['bgBoosts']);
      final used = <String>{};
      for (var i = 0; i < options.length; i++) {
        final p = i < picks.length ? picks[i] : null;
        if (options[i].isEmpty) {
          issues.add(const BuildIssue('background', 'deityMissing'));
        } else if (p == null) {
          issues.add(BuildIssue('background', selectors[i] == 'gm' ? 'gmBoostMissing' : 'boostMissing'));
        } else if (!options[i].contains(p)) {
          issues.add(BuildIssue('background', 'boostNotAllowed', {'attr': p}));
        } else if (!used.add(p)) {
          issues.add(BuildIssue('background', 'boostRepeated', {'attr': p}));
        } else {
          add(p, 1, selectors[i] == 'gm' ? 'background:gm' : 'background');
        }
      }
    }

    // Classe: atributo-chave.
    final keys = keyAttributes(b['classId'] as String?);
    final key = b['keyAttr'] as String?;
    if (b['classId'] != null) {
      if (key == null || !keys.contains(key)) {
        issues.add(const BuildIssue('class', 'keyMissing'));
      } else {
        add(key, 1, 'class');
      }
    }

    // Quatro aumentos livres distintos.
    final free = _picks(b['free']).whereType<String>().toList();
    if (free.length != 4) issues.add(BuildIssue('attributes', 'freeCount', {'n': '${free.length}'}));
    if (free.toSet().length != free.length) issues.add(const BuildIssue('attributes', 'freeRepeated'));
    for (final a in free.toSet()) {
      add(a, 1, 'free');
    }
    // Validação antes de confirmar: nada acima de +4 no 1º nível.
    for (final e in mods.entries) {
      if (e.value > levelOneMax) issues.add(BuildIssue('attributes', 'aboveMax', {'attr': e.key, 'value': '${e.value}'}));
    }
    return AttributeResult(mods, sources, issues);
  }

  // ------------------------------------------------------------ ficha

  /// Monta a ficha inteira a partir do rascunho [b] (sempre do zero).
  Character materializeBuild(Map<String, dynamic> b, {String name = '', String owner = 'DM', String? id}) {
    final c = createCharacter(name: name, owner: owner, classId: b['classId'] as String?, ancestryId: b['ancestry'] as String?);
    final fresh = c;
    final out = id == null ? fresh : (Character(id: id, name: name, owner: owner, classId: fresh.classId, ancestryId: fresh.ancestryId)
      ..saveRanks.addAll(fresh.saveRanks)
      ..inputs.addAll(fresh.inputs));
    out.heritageId = b['heritage'] as String?;
    out.backgroundId = b['background'] as String?;
    out.keyAttribute = b['keyAttr'] as String?;
    out.scores.addAll(buildAttributes(b).mods);
    ((b['choices'] as Map?) ?? const {}).forEach((k, v) {
      if (v is List) out.choices['$k'] = [for (final x in v) '$x'];
    });
    // Raised by Belief: Assurance na perícia divina da divindade escolhida.
    final bgRec = backgroundById(out.backgroundId);
    final dep = (bgRec?['dependent'] as Map?) ?? const {};
    final deitySkill = (_deity(b)?['skills'] as List?)?.firstOrNull;
    if (dep['assuranceSkill'] != null && deitySkill != null) out.choices['granted:assurance/assurance'] = ['$deitySkill'];
    // 1º eixo da classe = subclasse das telas antigas.
    final cls = classById(out.classId);
    final firstAxis = ((cls?['choiceAxes'] as List?) ?? const []).whereType<Map>().firstOrNull;
    final firstPick = firstAxis == null ? null : out.choices['classAxis:${firstAxis['id']}']?.firstOrNull;
    if (out.classId != null) {
      out.classLevels.add({'classId': out.classId, 'level': out.level, 'subclassId': ?firstPick});
    }
    final featChoices = Map<String, dynamic>.from((b['featChoices'] as Map?) ?? const {});
    void addFeat(Object? fid, String type) {
      final def = fid == null ? null : featDef(fid);
      if (def == null) return;
      final ch = featChoices['${def['id']}'];
      out.feats.add({
        'id': def['id'],
        'name': def['name'],
        'type': type,
        'level': 1,
        if (ch is Map && ch.isNotEmpty) 'choices': {for (final e in ch.entries) '${e.key}': [for (final x in (e.value as List)) '$x']},
      });
    }

    addFeat(b['ancestryFeat'], 'ancestry');
    addFeat(b['classFeat'], 'class');
    applyClassProficiencyRanks(out);
    syncGrants(out);
    final fallbacks = Map<String, dynamic>.from((b['fallbacks'] as Map?) ?? const {});
    fallbacks.forEach((k, v) {
      if (out.grantLedger[k]?['fallback'] == 'choice' && v != null) chooseFallbackSkill(out, k, '$v');
    });
    for (final sk in ((b['skills'] as List?) ?? const [])) {
      if ((out.skillRanks['$sk'] ?? 0) < 1) out.skillRanks['$sk'] = 1;
    }
    out.build
      ..clear()
      ..addAll(_deepCopy(b));
    out.hp = maxHp(out);
    return out;
  }

  Map<String, dynamic> _deepCopy(Map<String, dynamic> m) => {
        for (final e in m.entries)
          e.key: switch (e.value) {
            final Map v => _deepCopy(Map<String, dynamic>.from(v)),
            final List v => [for (final x in v) x is Map ? _deepCopy(Map<String, dynamic>.from(x)) : x],
            final v => v,
          },
      };

  /// Perícias que a classe deixa escolher (adicionais + INT).
  int classSkillPicks(Map<String, dynamic> b) {
    final cls = classById(b['classId']);
    if (cls == null) return 0;
    final cfg = (cls['skillChoices'] as Map?) ?? const {};
    var n = (cfg['count'] as num?)?.toInt() ?? 0;
    if (cfg['plusInt'] == true) n += buildAttributes(b).mods['int'] ?? 0;
    return n < 0 ? 0 : n;
  }

  /// Problemas da etapa [stage] (vazio = pode confirmar).
  List<BuildIssue> buildIssues(Map<String, dynamic> b, String stage, {Character? draft, bool allowRestricted = true}) {
    final out = [for (final i in buildAttributes(b).issues) if (i.stage == stage) i];
    final c = draft ?? materializeBuild(b);
    switch (stage) {
      case 'ancestry':
        final anc = ancestryById(b['ancestry']);
        if (anc == null) return [const BuildIssue('ancestry', 'ancestryMissing')];
        // Regras de casa: banida para os jogadores; rara liberada até o limite.
        if (!allowRestricted && ancestryBanned(house, anc)) out.add(const BuildIssue('ancestry', 'banned'));
        final her = heritageById(anc, b['heritage']);
        if (her == null) out.add(const BuildIssue('ancestry', 'heritageMissing'));
        if (her != null && !allowRestricted && restricted(her) && !rarityAllowed(house, her)) out.add(const BuildIssue('ancestry', 'rarity'));
        for (final ch in grantChoices(c)) {
          if (const {'ancestry', 'heritage', 'ability'}.contains(ch.source.stageKind) && ch.def['required'] == true && !ch.done) {
            out.add(BuildIssue('ancestry', 'choiceMissing', {'choice': '${ch.def['label'] ?? ch.group}'}));
          }
        }
      case 'background':
        final bg = backgroundById(b['background']);
        if (bg == null) return [const BuildIssue('background', 'backgroundMissing')];
        final dep = (bg['dependent'] as Map?) ?? const {};
        if (dep.isNotEmpty) {
          final deity = _deity(b);
          if (deity == null) out.add(const BuildIssue('background', 'deityMissing'));
        }
        for (final ch in grantChoices(c)) {
          if (ch.source.stageKind == 'background' && !ch.done && ch.options.isNotEmpty) {
            out.add(BuildIssue('background', 'choiceMissing', {'choice': '${ch.def['label'] ?? ch.group}'}));
          }
        }
      case 'class':
        final cls = classById(b['classId']);
        if (cls == null) return [const BuildIssue('class', 'classMissing')];
        for (final axis in ((cls['choiceAxes'] as List?) ?? const []).whereType<Map>()) {
          if (((axis['level'] as num?) ?? 1) > 1) continue;
          final picked = classAxisChoice(c, '${axis['id']}');
          final need = (axis['pick'] as num?)?.toInt() ?? 1;
          if (picked.length != need) out.add(BuildIssue('class', 'axisMissing', {'axis': '${axis['label']}'}));
        }
        for (final ch in grantChoices(c)) {
          if (const {'classFeature', 'class'}.contains(ch.source.stageKind) && !ch.done && ch.options.isNotEmpty && ch.def['mutable'] != true) {
            out.add(BuildIssue('class', 'choiceMissing', {'choice': '${ch.def['label'] ?? ch.group}'}));
          }
        }
      case 'skills':
        for (final ch in grantChoices(c)) {
          if (ch.source.kind == 'fallback' && !ch.done) out.add(BuildIssue('skills', 'fallbackMissing', {'skill': '${ch.def['skillFor']}'}));
        }
        final chosen = [for (final s in ((b['skills'] as List?) ?? const [])) '$s'];
        final want = classSkillPicks(b);
        final free = [for (final sk in system.skills) if ((c.skillRanks[sk['id']] ?? 0) < 1 || chosen.contains(sk['id'])) sk['id']].length;
        final need = want < free ? want : free;
        if (chosen.length != need) out.add(BuildIssue('skills', 'skillCount', {'n': '${chosen.length}', 'max': '$need'}));
      case 'feats':
        for (final type in featTypesAtLevel1(b)) {
          final id = b[type == 'ancestry' ? 'ancestryFeat' : 'classFeat'];
          final def = id == null ? null : featDef(id);
          if (def == null) {
            out.add(BuildIssue('feats', 'featMissing', {'type': type}));
            continue;
          }
          final probe = Character.fromJson(c.toJson())..feats.removeWhere((f) => f['id'] == def['id']);
          final ok = canTakeFeat(probe, def, 1);
          if (!ok.ok) out.add(BuildIssue('feats', 'featNotAllowed', {'feat': '${def['name']}'}));
          if (type == 'ancestry' && !featFitsAncestry(c, def)) out.add(BuildIssue('feats', 'featNotAllowed', {'feat': '${def['name']}'}));
          if (type == 'class' && !((def['classIds'] as List?) ?? const []).contains(b['classId'])) {
            out.add(BuildIssue('feats', 'featNotAllowed', {'feat': '${def['name']}'}));
          }
        }
        for (final ch in grantChoices(c)) {
          if (ch.source.stageKind == 'feat' && !ch.done && ch.options.isNotEmpty) {
            out.add(BuildIssue('feats', 'choiceMissing', {'choice': '${ch.def['label'] ?? ch.group}'}));
          }
        }
    }
    return out;
  }

  /// Talentos do 1º nível: ancestralidade sempre; classe só se a classe tem
  /// talento no nível 1 (Soldier sim; Mystic e Technomancer começam no 2).
  List<String> featTypesAtLevel1(Map<String, dynamic> b) {
    final cls = classById(b['classId']);
    final levels = ((cls?['featLevels'] as Map?)?['classFeatLevels'] as List?) ?? const [];
    return ['ancestry', if (levels.contains(1)) 'class'];
  }

  /// Níveis de talento por tipo para a classe da ficha (catálogo).
  List<int> featLevelsFor(Character c, String type) {
    final cls = classById(c.classId);
    final key = '${type}FeatLevels';
    final v = (cls?['featLevels'] as Map?)?[key] ?? ((cls?['featLevels'] as Map?)?['${type}IncreaseLevels']);
    return [for (final l in ((v as List?) ?? const [])) (l as num).toInt()];
  }

  // ------------------------------------------------------------ evolução

  /// Valida os aumentos de um nível de aumento (5, 10, 15, 20): quatro
  /// atributos distintos.
  List<BuildIssue> levelBoostIssues(List<String> attrs) => [
        if (attrs.length != 4) BuildIssue('levelUp', 'freeCount', {'n': '${attrs.length}'}),
        if (attrs.toSet().length != attrs.length) const BuildIssue('levelUp', 'freeRepeated'),
      ];

  /// Aplica os aumentos do nível [level] com o aumento parcial acima de +4
  /// (o 1º aumento fica marcado; o 2º completa o ponto) e registra no rascunho.
  void applyLevelBoosts(Character c, int level, List<String> attrs) {
    for (final a in attrs.toSet()) {
      final v = c.scores[a] ?? 0;
      if (v >= partialThreshold) {
        if (c.partialBoosts.remove(a)) {
          c.scores[a] = v + 1;
        } else {
          c.partialBoosts.add(a);
        }
      } else {
        c.scores[a] = v + 1;
      }
    }
    final levels = Map<String, dynamic>.from((c.build['levels'] as Map?) ?? const {});
    levels['$level'] = {...Map<String, dynamic>.from((levels['$level'] as Map?) ?? const {}), 'boosts': attrs};
    c.build['levels'] = levels;
  }

  // ------------------------------------------------------------ resumo

  /// Origem de cada alteração da ficha: atributos, PV, perícias, Saberes,
  /// talentos, sentidos, deslocamentos e o que ainda é manual.
  List<Map<String, String>> buildSummary(Character c) {
    final out = <Map<String, String>>[];
    final attrs = buildAttributes(c.build);
    attrs.sources.forEach((a, list) {
      for (final (src, d) in list) {
        out.add({'kind': 'attribute', 'what': a, 'value': d > 0 ? '+$d' : '$d', 'source': src});
      }
    });
    final v = variables(c);
    out.add({'kind': 'hp', 'what': 'ancestry', 'value': '${v['ancestry.hp'] ?? 0}', 'source': 'ancestry:${c.ancestryId}'});
    out.add({'kind': 'hp', 'what': 'class', 'value': '${v['class.hp'] ?? 0}', 'source': 'class:${c.classId}'});
    out.add({'kind': 'hp', 'what': 'con', 'value': '${modifier(c, 'con')}', 'source': 'attribute'});
    c.grantLedger.forEach((k, l) {
      if (l['type'] != 'skill') return;
      if (l['applied'] == true) out.add({'kind': 'skill', 'what': '${l['skill']}', 'value': 'trained', 'source': '${l['source']}'});
      if (l['chosen'] != null) out.add({'kind': 'skill', 'what': '${l['chosen']}', 'value': 'trained', 'source': 'replacement:${l['source']}'});
    });
    for (final sk in ((c.build['skills'] as List?) ?? const [])) {
      out.add({'kind': 'skill', 'what': '$sk', 'value': 'trained', 'source': 'class:choice'});
    }
    for (final l in loresOf(c)) {
      out.add({'kind': 'lore', 'what': '${l['name']}', 'value': 'trained', 'source': '${l['source']}'});
    }
    for (final f in c.feats) {
      out.add({'kind': 'feat', 'what': '${f['id']}', 'value': '${f['type']}', 'source': 'choice'});
    }
    for (final (s, g) in grants(c, 'feat')) {
      out.add({'kind': 'feat', 'what': '${g['feat']}', 'value': 'granted', 'source': s.key});
    }
    for (final s in sensesOf(c)) {
      out.add({'kind': 'sense', 'what': '${s['sense']}', 'value': '${s['range'] ?? ''}', 'source': 'grant'});
    }
    speedsOf(c).forEach((m, sp) => out.add({'kind': 'speed', 'what': m, 'value': '$sp', 'source': 'grant'}));
    for (final m in manualEffects(c)) {
      final t = m['text'];
      final what = shownText(t);
      out.add({'kind': 'manual', 'what': what, 'value': '${m['condition'] ?? ''}', 'source': '${m['source']}'});
    }
    return out;
  }

  /// Efeitos que o app mostra mas o mestre ainda aplica à mão.
  List<Map<String, dynamic>> manualEffects(Character c) => [
        for (final s in grantSources(c))
          for (final m in ((s.record['manual'] as List?) ?? const []).whereType<Map>()) {...Map<String, dynamic>.from(m), 'source': s.key},
      ];

  /// Migra uma ficha antiga do SF2e (sem rascunho) para o modelo dos
  /// catálogos sem perder nada: IDs equivalentes ficam; a subclasse antiga
  /// do Solarian (que agora tem as três manifestações) é preservada e
  /// marcada para revisão. Devolve true se mudou.
  bool migrateLegacyCatalogSheet(Character c) {
    if (!usesCatalogBuild) return false;
    var changed = migrateAncestryIds(c);
    final cls = classById(c.classId);
    if (cls == null) return changed;
    for (final entry in c.classLevels.where((x) => x['classId'] == c.classId)) {
      final sub = entry['subclassId'];
      if (sub == null) continue;
      final valid = ((cls['subclasses'] as List?) ?? const []).whereType<Map>().any((s) => s['id'] == sub);
      if (!valid && c.build['legacy']?['subclassId'] == null) {
        c.build['legacy'] = {...Map<String, dynamic>.from((c.build['legacy'] as Map?) ?? const {}), 'subclassId': sub, 'review': true};
        changed = true;
      }
    }
    return changed;
  }
}
