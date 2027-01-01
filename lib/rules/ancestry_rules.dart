/// Motor genérico das ancestralidades (PF2e Remaster e futuras): lê as
/// concessões (`grants`) da ancestralidade, da herança, da variante, do
/// tamanho, das habilidades ligadas por origem e dos talentos, e as entrega
/// já somadas ao resto do motor (PV, deslocamentos, sentidos, resistências,
/// proficiência com armas, ataques naturais, magias inatas, Saberes...).
///
/// Nada aqui conhece uma ancestralidade específica: tudo vem dos dados
/// (`games/<sistema>/ancestries/*.json`, ver `tools/ancestry_import`).
///
/// Tipos de concessão:
/// - contínuos (recalculados sempre, nunca duplicam): speed, sense,
///   resistance, hp, ancestryHp, size, trait, unarmed, weaponFamiliarity,
///   weaponTraining, innateSpell, lore, feat, recoveryDc, conditionDecay,
///   armorSpeedPenalty, forbidTrait, noFallDamage, actionMod, note...;
/// - únicos (aplicados uma vez e anotados em [Character.grantLedger]): item
///   e skill. Remover a origem desfaz o que foi feito.
library;

import 'dart:math';

import '../combat/ability_actions.dart';
import '../games/catalog_translation.dart' show CatalogTranslation;
import '../games/translations.dart';
import 'character.dart';
import 'formula.dart';
import 'innate_from_text.dart';
import 'rules_engine.dart';
import 'sync_cache.dart';

/// Prefixo dos usos que voltam no descanso curto (frequência por minuto).
const shortRestUsePrefix = 'freq10:';

/// De onde vem uma concessão: a ancestralidade, a herança, uma habilidade,
/// um talento ou a opção escolhida num deles.
class GrantSource {
  GrantSource(this.key, this.kind, this.record, {this.feat, this.via});

  /// Chave estável (ex.: `heritage:anao_da_rocha`, `feat:sentidos_naturais#1`).
  final String key;

  /// 'ancestry', 'heritage', 'ability', 'feat' ou 'option'.
  final String kind;
  final Map<String, dynamic> record;

  /// Talento da ficha (para guardar as escolhas dentro dele).
  final Map<String, dynamic>? feat;

  String get id => '${record['id']}';

  /// Talento concedido: o tipo da origem que o concedeu (para a escolha dele
  /// aparecer e ser cobrada na etapa certa da criação).
  final String? via;

  /// Tipo da etapa a que a origem pertence: um talento concedido pela classe
  /// conta como classe, pelo antecedente como antecedente, e assim por diante.
  String get stageKind => switch (kind) {
        'granted' => via ?? 'background',
        'option' => feat != null ? 'feat' : 'heritage',
        _ => kind,
      };
}

/// Uma escolha a fazer (ou já feita) numa origem.
/// Grupo de escolha das formas do Mudar de Forma (das regras do Foundry).
const changeShapeGroup = 'change_shape';

/// A ação Mudar de Forma (concedida pela ancestralidade).
bool isChangeShape(Object? name) => originalText(name) == 'Change Shape';

class GrantChoice {
  GrantChoice(this.source, this.def, this.options, this.chosen);
  final GrantSource source;
  final Map<String, dynamic> def;

  /// Opções possíveis: `{id, label}` (+ o que a opção traz).
  final List<Map<String, dynamic>> options;
  final List<String> chosen;

  String get group => '${def['group'] ?? def['id']}';
  int get count => (def['count'] as num?)?.toInt() ?? 1;
  bool get done => chosen.length >= min(count, options.length);
  String get storeKey => '${source.key}/$group';
}

/// Resultado de um pré-requisito.
class PrereqResult {
  const PrereqResult(this.ok, {this.needsGm = false, this.outOfScope = false});
  final bool ok;

  /// Depende de algo que a ficha não registra (ex.: devoção a uma divindade):
  /// liberado, mas o mestre confirma.
  final bool needsGm;

  /// Depende de sistema ainda fora do escopo (ex.: herança versátil).
  final bool outOfScope;
}

const _sizes = ['tiny', 'small', 'medium', 'large', 'huge', 'gargantuan'];

/// Índices por ID (talentos com aliases e ataques naturais), montados uma
/// vez por lista de ancestralidades do sistema. Somente leitura.
class _AncestryIndex {
  _AncestryIndex(List<Map<String, dynamic>> ancestries, List<Map<String, dynamic>> catalogFeats, List<Map<String, dynamic>> spells) {
    final spellIdx = spells.isEmpty ? null : SpellNameIndex(spells);
    // Magias inatas que só o texto do talento descreve viram regra.
    Map<String, dynamic> withInnate(Map<String, dynamic> def) {
      final r = spellIdx == null ? null : innateFromText(def, spellIdx);
      if (r == null) return def;
      return {
        ...def,
        'grants': [...((def['grants'] as List?) ?? const []), ...r.grants],
        'choices': [...((def['choices'] as List?) ?? const []), ...r.choices],
      };
    }

    // Talentos dos catálogos do compêndio (um registro por talento, mesmo
    // quando várias ancestralidades ou classes o compartilham).
    for (final f in catalogFeats) {
      final ids = (f['ancestryIds'] as List?) ?? const [];
      final def = withInnate({...f, if (ids.isNotEmpty) 'ancestryId': ids.first});
      if (ids.isNotEmpty || f['heritageIds'] != null) feats.add(def);
      featById.putIfAbsent('${f['id']}', () => def);
      if (f['key'] != null) featById.putIfAbsent('${f['key']}', () => def);
      for (final a in ((f['aliases'] as List?) ?? const [])) {
        featById.putIfAbsent('$a', () => def);
      }
    }
    for (final a in ancestries) {
      for (final f in ((a['feats'] as List?) ?? const []).whereType<Map>()) {
        final def = withInnate({...Map<String, dynamic>.from(f), 'ancestryId': a['id']});
        feats.add(def);
        for (final id in [f['id'], ...((f['aliases'] as List?) ?? const [])]) {
          featById.putIfAbsent('$id', () => def);
        }
      }
      for (final n in ((a['naturalAttacks'] as List?) ?? const []).whereType<Map>()) {
        natural.putIfAbsent('${n['id']}', () => Map<String, dynamic>.from(n));
      }
    }
  }
  final List<Map<String, dynamic>> feats = [];
  final Map<String, Map<String, dynamic>> featById = {};
  final Map<String, Map<String, dynamic>> natural = {};
}

final _indexes = Expando<_AncestryIndex>();

extension AncestryRules on RulesEngine {
  // ------------------------------------------------------------ registros

  bool _matches(Map rec, Object? id) =>
      id != null && (rec['id'] == id || ((rec['aliases'] as List?) ?? const []).contains(id));

  Map<String, dynamic>? heritageOf(Character c) {
    final list = ((ancestryOf(c)?['heritages'] as List?) ?? const []).whereType<Map>();
    final h = list.where((h) => _matches(h, c.heritageId)).firstOrNull;
    return h == null ? null : Map<String, dynamic>.from(h);
  }

  /// Ancestralidade estruturada (vinda de um arquivo importado).
  bool isStructuredAncestry(Map<String, dynamic>? a) => a?['imported'] == true;

  _AncestryIndex get _index {
    final key = (system.raw['ancestries'] as List?) ?? const [];
    return _indexes[key] ??= _AncestryIndex(ancestries, system.listOf('catalogFeats'), allSpells);
  }

  /// O talento serve para a ancestralidade (ou herança versátil) da ficha?
  bool featFitsAncestry(Character c, Map<String, dynamic> f) {
    final anc = ancestryOf(c)?['id'];
    final ids = (f['ancestryIds'] as List?) ?? [?f['ancestryId']];
    if (ids.contains(anc)) return true;
    final her = heritageOf(c);
    return her != null && her['versatile'] == true && ((f['heritageIds'] as List?) ?? const []).contains(her['id']);
  }

  /// Talento estruturado (planilha ou catálogo do compêndio).
  bool isStructuredFeat(Map<String, dynamic> f) => f['ancestryId'] != null || f['catalog'] == true;

  /// Antecedente da ficha (catálogo).
  Map<String, dynamic>? backgroundOf(Character c) =>
      c.backgroundId == null ? null : system.listOf('backgrounds').where((b) => _matches(b, c.backgroundId)).firstOrNull;

  /// Divindade escolhida: do catálogo ou informada à mão (mestre confirma).
  Map<String, dynamic>? deityOf(Character c) {
    final id = c.choices['deity']?.firstOrNull;
    if (id == null) return null;
    final known = system.listOf('deities').where((d) => d['id'] == id).firstOrNull;
    if (known != null) return known;
    return {
      'id': id,
      'name': c.choices['deity:name']?.firstOrNull ?? id,
      'attributes': c.choices['deity:attributes'] ?? const <String>[],
      'skills': c.choices['deity:skills'] ?? const <String>[],
      'manual': true,
    };
  }

  /// Todos os talentos de ancestralidade definidos nos dados.
  List<Map<String, dynamic>> get ancestryFeatDefs => _index.feats;

  /// Definição de um talento de ancestralidade pelo ID (ou alias antigo).
  /// Somente leitura (compartilhada).
  Map<String, dynamic>? featDef(Object? id) => id == null ? null : _index.featById['$id'];

  /// Ataques naturais de todas as ancestralidades (como bases de arma).
  Map<String, dynamic>? naturalAttackBase(Object? id) {
    final n = id == null ? null : _index.natural['$id'];
    return n == null ? null : Map<String, dynamic>.from(n);
  }

  // ------------------------------------------------------------ origens ativas

  /// Origens ativas da ficha, na ordem: ancestralidade, habilidades dela,
  /// herança, habilidades da herança (e da variante), talentos e as opções
  /// escolhidas em cada um.
  List<GrantSource> grantSources(Character c) {
    final out = <GrantSource>[];
    final anc = ancestryOf(c);
    if (anc == null) return out;
    void addWithOptions(GrantSource s) {
      // Saber à escolha (Saber Adicional): sem especialidade (decisão do
      // José, um Conhecimento só); a origem treina o Conhecimento.
      if (s.record['loreChoice'] == true && !((s.record['grants'] as List?) ?? const []).any((g) => g is Map && g['type'] == 'lore')) {
        s = GrantSource(s.key, s.kind, {...s.record, 'grants': [...((s.record['grants'] as List?) ?? const []), {'type': 'lore', 'name': 'Lore'}]}, feat: s.feat);
      }
      out.add(s);
      for (final ch in _choiceDefs(s.record)) {
        final picked = chosenFor(c, s, '${ch['group'] ?? ch['id']}');
        for (final opt in _resolveOptions(c, s, ch)) {
          if (!picked.contains(opt['id'])) continue;
          final grants = [
            ...((opt['grants'] as List?) ?? const []).whereType<Map>(),
            for (final g in ((ch['grants'] as List?) ?? const []).whereType<Map>()) _withOption(g, '${opt['id']}'),
          ];
          out.add(GrantSource('${s.key}/${ch['group'] ?? ch['id']}:${opt['id']}', 'option', {...opt, 'grants': grants, 'sourceName': s.record['name']},
              feat: s.feat));
        }
      }
    }

    addWithOptions(GrantSource('ancestry:${anc['id']}', 'ancestry', anc));
    final variant = _chosenVariant(c);
    bool levelOk(Map r) => ((r['level'] as num?) ?? 1) <= c.level;
    for (final t in ((anc['traits'] as List?) ?? const []).whereType<Map>()) {
      if (levelOk(t)) addWithOptions(GrantSource('ability:${t['id']}', 'ability', Map<String, dynamic>.from(t)));
    }
    final her = heritageOf(c);
    if (her != null) addWithOptions(GrantSource('heritage:${her['id']}', 'heritage', her));
    final abilities = ((anc['abilities'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m));
    for (final ab in abilities) {
      final o = (ab['origin'] as Map?) ?? const {};
      if (o['type'] != 'heritage' || her == null || o['id'] != her['id'] || !levelOk(ab)) continue;
      if (ab['variant'] != null && ab['variant'] != variant) continue;
      addWithOptions(GrantSource('ability:${ab['id']}', 'ability', ab));
    }
    final counts = <String, int>{};
    for (final entry in c.feats) {
      final def = featDef(entry['id']);
      if (def == null) continue;
      final n = counts[def['id']] = (counts[def['id']] ?? 0) + 1;
      addWithOptions(GrantSource('feat:${def['id']}#$n', 'feat', def, feat: entry));
      for (final ab in abilities) {
        final o = (ab['origin'] as Map?) ?? const {};
        if (o['type'] == 'feat' && o['id'] == def['id'] && levelOk(ab)) {
          addWithOptions(GrantSource('ability:${ab['id']}', 'ability', ab));
        }
      }
    }
    _catalogSources(c, out, addWithOptions, levelOk);
    return out;
  }

  /// Origens dos catálogos: antecedente (com as escolhas dependentes da
  /// divindade), classe (perícias fixas, progressão até o nível, eixos de
  /// escolha) e os talentos concedidos por outra origem (com as regras deles).
  void _catalogSources(Character c, List<GrantSource> out, void Function(GrantSource) addWithOptions, bool Function(Map) levelOk) {
    final bg = backgroundOf(c);
    if (bg != null) {
      final rec = Map<String, dynamic>.from(bg);
      final dep = (rec['dependent'] as Map?) ?? const {};
      if (dep.isNotEmpty) {
        final deity = deityOf(c);
        final grants = [...((rec['grants'] as List?) ?? const []).whereType<Map>()];
        final skill = (deity?['skills'] as List?)?.firstOrNull;
        if (skill != null && dep['trainedSkill'] != null) {
          grants.add({'type': 'skill', 'skill': '$skill', 'rank': 1, 'fallback': 'choice'});
        }
        if (dep['trainedLore'] != null) grants.add({'type': 'lore', 'name': 'Lore'});
        rec['grants'] = grants;
      }
      addWithOptions(GrantSource('background:${rec['id']}', 'background', rec));
    }
    final cls = classById(c.classId);
    if (cls != null && cls['catalog'] == true) {
      addWithOptions(GrantSource('class:${cls['id']}', 'class', {
        'id': cls['id'],
        'name': cls['name'],
        'grants': [
          for (final sk in ((cls['trainedSkills'] as List?) ?? const [])) {'type': 'skill', 'skill': '$sk', 'rank': 1, 'fallback': 'choice'},
        ],
      }));
      for (final f in ((cls['progression'] as List?) ?? const []).whereType<Map>()) {
        if (levelOk(f)) addWithOptions(GrantSource('classFeature:${f['id']}', 'classFeature', Map<String, dynamic>.from(f)));
      }
      for (final axis in ((cls['choiceAxes'] as List?) ?? const []).whereType<Map>()) {
        if (!levelOk(axis)) continue;
        final picked = classAxisChoice(c, '${axis['id']}');
        for (final o in ((axis['options'] as List?) ?? const []).whereType<Map>()) {
          if (picked.contains(o['id'])) addWithOptions(GrantSource('classOption:${axis['id']}:${o['id']}', 'classFeature', Map<String, dynamic>.from(o)));
        }
      }
    }
    // Talentos concedidos (Phreaker do Hacker, Saber Adicional...) também
    // trazem as próprias concessões e escolhas. Uma vez cada, sem ciclos.
    final seen = <String>{for (final f in c.feats) '${featDef(f['id'])?['id'] ?? f['id']}'};
    for (var i = 0; i < out.length; i++) {
      final s = out[i];
      for (final g in ((s.record['grants'] as List?) ?? const []).whereType<Map>()) {
        if (g['type'] != 'feat' || g['feat'] == '@option') continue;
        final def = featDef(g['feat']);
        if (def == null || !seen.add('${def['id']}')) continue;
        if (((def['grants'] as List?) ?? const []).isEmpty && ((def['choices'] as List?) ?? const []).isEmpty) continue;
        addWithOptions(GrantSource('granted:${def['id']}', 'granted', def, via: s.stageKind));
      }
    }
  }

  /// Opções escolhidas num eixo da classe (`paradox`, `anchor`...). O 1º eixo
  /// também fica em `classLevels[0].subclassId` (compatível com as telas).
  List<String> classAxisChoice(Character c, String axis) {
    final v = c.choices['classAxis:$axis'];
    if (v != null && v.isNotEmpty) return v;
    final cls = classById(c.classId);
    final first = ((cls?['choiceAxes'] as List?) ?? const []).whereType<Map>().firstOrNull;
    if (first?['id'] == axis) {
      final sub = c.classLevels.where((x) => x['classId'] == c.classId).firstOrNull?['subclassId'];
      if (sub != null) return ['$sub'];
    }
    return const [];
  }

  Map<String, dynamic> _withOption(Map g, String option) => {
        for (final e in g.entries) '${e.key}': e.value == '@option' ? option : e.value,
      };

  List<Map<String, dynamic>> _choiceDefs(Map rec) =>
      [for (final ch in ((rec['choices'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(ch)];

  String? _chosenVariant(Character c) {
    final her = heritageOf(c);
    if (her == null) return null;
    final picked = c.choices['heritage:${her['id']}/variant'];
    return picked == null || picked.isEmpty ? null : picked.first;
  }

  /// Opções já escolhidas num grupo da origem [s].
  List<String> chosenFor(Character c, GrantSource s, String group) {
    if (s.feat != null) {
      final m = (s.feat!['choices'] as Map?) ?? const {};
      return [for (final x in ((m[group] as List?) ?? const [])) '$x'];
    }
    return c.choices['${s.key}/$group'] ?? const [];
  }

  /// Grava a escolha (no talento, se a origem for talento).
  void setChoice(Character c, GrantSource s, String group, List<String> values) {
    if (s.feat != null) {
      final m = Map<String, dynamic>.from((s.feat!['choices'] as Map?) ?? const {});
      m[group] = values;
      s.feat!['choices'] = m;
    } else if (values.isEmpty) {
      c.choices.remove('${s.key}/$group');
    } else {
      c.choices['${s.key}/$group'] = values;
    }
  }

  /// Opções de um grupo: listadas no dado, ou vindas dos ataques naturais
  /// da ancestralidade, das magias (com filtro) ou das perícias.
  List<Map<String, dynamic>> _resolveOptions(Character c, GrantSource s, Map ch) {
    final explicit = ch['options'];
    if (explicit is List) return [for (final o in explicit.whereType<Map>()) Map<String, dynamic>.from(o)];
    switch (ch['from']) {
      case 'naturalAttacks':
        return [
          for (final n in ((ancestryOf(c)?['naturalAttacks'] as List?) ?? const []).whereType<Map>())
            {'id': n['id'], 'label': n['name'], 'detail': '${n['damage']} ${n['damageType']}'},
        ];
      case 'spells':
        var f = (ch['filter'] as Map?) ?? const {};
        // Parâmetros por ancestralidade (Truque Ancestral do SF2e).
        final per = (f['byAncestry'] as Map?)?[ancestryOf(c)?['id']];
        if (per is Map) f = {...f, ...per};
        var ids = (f['ids'] as List?)?.map((x) => '$x').toSet();
        final trad = f['tradition'] as String?;
        var maxRank = (f['maxRank'] as num?)?.toInt();
        var innate = ch['innate'] as Map?;
        // Magia Ancestral: o grau sobe com o nível em que o talento foi
        // pego (1º; 9º → 3º; 13º → 5º; 17º → 7º) e a lista é a da ancestralidade.
        if (f['tierByFeatLevel'] == true && f['ranks'] is Map) {
          final lvl = ((s.feat?['level'] as num?) ?? c.level).toInt();
          final tier = lvl >= 17 ? 7 : (lvl >= 13 ? 5 : (lvl >= 9 ? 3 : 1));
          ids = {
            for (final e in (f['ranks'] as Map).entries)
              if ((int.tryParse('${e.key}') ?? 99) <= tier) ...((e.value as List?) ?? const []).map((x) => '$x'),
          };
          maxRank = tier;
          innate = {...?innate, 'rank': tier};
        }
        bool hasTrad(Map sp) => ((sp['traditions'] as List?) ?? const []).any((t) => '$t'.toLowerCase() == trad);
        return [
          for (final sp in allSpells)
            if ((ids == null || ids.contains('${sp['id']}')) &&
                (ids != null || f['cantrip'] != true || isCantrip(sp)) &&
                (ids != null || f['cantrip'] == true || maxRank == null || (!isCantrip(sp) && ((sp['level'] as num?) ?? 1) <= maxRank)) &&
                (ids != null || trad == null || hasTrad(sp)))
              {
                'id': sp['id'],
                'label': sp['name'],
                if (!isCantrip(sp)) 'detail': '${sp['level']}',
                // Escolha de magia inata: a opção concede a magia.
                if (innate != null)
                  'grants': [
                    {
                      ...Map<String, dynamic>.from(innate),
                      'type': 'innateSpell',
                      'spell': sp['id'],
                      'tradition': trad ?? ((sp['traditions'] as List?)?.map((t) => '$t'.toLowerCase()).firstOrNull),
                    },
                  ],
              },
        ];
      case 'skills':
        return [
          for (final sk in system.skills)
            {'id': sk['id'], 'label': sk['name']},
        ];
    }
    return const [];
  }

  /// Escolhas das origens ativas (feitas ou pendentes), mais a perícia
  /// substituta das perícias que o personagem já tinha.
  List<GrantChoice> grantChoices(Character c) {
    final out = <GrantChoice>[];
    for (final s in grantSources(c)) {
      if (s.kind == 'option') continue;
      for (final ch in _choiceDefs(s.record)) {
        var options = _resolveOptions(c, s, ch);
        final group = '${ch['group'] ?? ch['id']}';
        // Únicas entre cópias do mesmo talento (ex.: Sentidos Naturais).
        if (ch['uniqueAcrossInstances'] == true && s.feat != null) {
          final taken = <String>{
            for (final other in grantSources(c))
              if (other.kind == 'feat' && other.id == s.id && other.key != s.key) ...chosenFor(c, other, group),
          };
          options = options.where((o) => !taken.contains(o['id'])).toList();
        }
        // Ataques naturais: não repetir um já escolhido em outro grupo.
        if (ch['from'] == 'naturalAttacks') {
          final mine = chosenFor(c, s, group);
          final taken = unarmedAttackIds(c).where((id) => !mine.contains(id)).toSet();
          options = options.where((o) => !taken.contains(o['id'])).toList();
        }
        out.add(GrantChoice(s, ch, options, chosenFor(c, s, group)));
      }
    }
    // Perícia que já vinha treinada: o jogador escolhe outra.
    c.grantLedger.forEach((key, l) {
      if (l['fallback'] == 'choice') {
        final src = GrantSource('fallback:$key', 'fallback', {'id': key, 'name': l['sourceName']});
        out.add(GrantChoice(
          src,
          {'group': 'skill', 'count': 1, 'label': {'en': 'Replacement skill', 'pt': 'Perícia substituta'}, 'skillFor': l['skill']},
          [
            for (final sk in system.skills)
              if ((c.skillRanks[sk['id']] ?? 0) < 1 || l['chosen'] == sk['id']) {'id': sk['id'], 'label': sk['name']},
          ],
          [if (l['chosen'] != null) '${l['chosen']}'],
        ));
      }
    });
    return out;
  }

  List<GrantChoice> pendingChoices(Character c) => [for (final ch in grantChoices(c)) if (!ch.done) ch];

  // ------------------------------------------------------------ concessões

  /// Concessões ativas: (origem, concessão), já filtradas por `when`
  /// (interação condicional), `minLevel` e `confirm` (só com o "sim").
  List<(GrantSource, Map<String, dynamic>)> grants(Character c, [String? type]) {
    final all = _cachedGrants(c);
    return type == null ? all : [for (final x in all) if (x.$2['type'] == type) x];
  }

  /// [grants] é chamado por cada linha da ficha (perícias, salvamentos...).
  /// O resultado fica guardado até o fim do trecho de código atual (some na
  /// próxima microtarefa) e enquanto a ficha não mudar no básico (nível,
  /// origem, talentos, escolhas); [syncGrants] também limpa.
  List<(GrantSource, Map<String, dynamic>)> _cachedGrants(Character c) =>
      syncCached(c, 'grants', sheetSignature(c), () => List<(GrantSource, Map<String, dynamic>)>.unmodifiable(_allGrants(c)));

  /// Assinatura barata do que muda concessões e habilidades.
  int sheetSignature(Character c) => Object.hash(
      identityHashCode(this),
      c.level,
      c.ancestryId,
      c.heritageId,
      c.classId,
      Object.hashAll(c.feats.map((f) => Object.hash(f['id'], f['level'], f['choices']?.toString()))),
      Object.hashAll(c.choices.entries.map((e) => Object.hash(e.key, Object.hashAll(e.value)))),
      Object.hashAll(c.classLevels.map((x) => Object.hash(x['classId'], x['level'], x['subclassId']))),
      c.features.length);

  List<(GrantSource, Map<String, dynamic>)> _allGrants(Character c) {
    final out = <(GrantSource, Map<String, dynamic>)>[];
    final sources = grantSources(c);
    final featIds = {
      for (final f in c.feats) '${featDef(f['id'])?['id'] ?? f['id']}',
      for (final s in sources)
        for (final g in ((s.record['grants'] as List?) ?? const []).whereType<Map>())
          if (g['type'] == 'feat' && g['feat'] != '@option') '${g['feat']}',
    };
    for (final s in sources) {
      final list = ((s.record['grants'] as List?) ?? const []).whereType<Map>().toList();
      for (var i = 0; i < list.length; i++) {
        final g = Map<String, dynamic>.from(list[i]);
        if (((g['minLevel'] as num?) ?? 0) > c.level) continue;
        final when = g['when'];
        if (when is Map && !_whenOk(c, s, when, featIds)) continue;
        g['_key'] = '${s.key}#$i';
        if (g['confirm'] != null && !(c.choices['confirm:${g['_key']}']?.contains('yes') ?? false)) continue;
        out.add((s, g));
      }
    }
    return out;
  }

  bool _whenOk(Character c, GrantSource s, Map when, Set<String> featIds) {
    if (when['feat'] != null && !featIds.contains(when['feat'])) return false;
    if (when['classId'] != null && when['classId'] != c.classId) return false;
    if (when['ancestryVision'] != null && ancestryOf(c)?['vision'] != when['ancestryVision']) return false;
    // Herança pelo slug do Foundry (ou ID do app): `heritage:swimming-animal`.
    bool isHeritage(Object? slug) {
      final h = heritageOf(c);
      return h != null && (h['slug'] == slug || h['id'] == '$slug'.replaceAll('-', '_') || ((h['aliases'] as List?) ?? const []).contains('$slug'.replaceAll('-', '_')));
    }
    if (when['heritage'] != null && !isHeritage(when['heritage'])) return false;
    if (when['notHeritage'] != null && isHeritage(when['notHeritage'])) return false;
    if (when['option'] != null) {
      // Golpe que depende de uma escolha (ex.: ataque desarmado ancestral).
      final all = {for (final v in c.choices.values) ...v, for (final f in c.feats) ...(((f['choices'] as Map?) ?? const {}).values.expand((x) => x as List).map((x) => '$x'))};
      if (!all.contains(when['option'])) return false;
    }
    return true;
  }

  /// Concessões que pedem um "sim" do jogador/mestre (ex.: deslocamento
  /// terrestre do Habitante das Águas, só se o animal anda em terra).
  List<(GrantSource, Map<String, dynamic>, bool)> confirmableGrants(Character c) {
    final out = <(GrantSource, Map<String, dynamic>, bool)>[];
    for (final s in grantSources(c)) {
      final list = ((s.record['grants'] as List?) ?? const []).whereType<Map>().toList();
      for (var i = 0; i < list.length; i++) {
        if (list[i]['confirm'] == null) continue;
        final key = '${s.key}#$i';
        out.add((s, {...Map<String, dynamic>.from(list[i]), '_key': key}, c.choices['confirm:$key']?.contains('yes') ?? false));
      }
    }
    return out;
  }

  // ------------------------------------------------------------ bônus fixos

  /// Bônus fixos de talentos/habilidades (`modifier`, do FlatModifier):
  /// entram nas rolagens como os efeitos das condições (mesmas regras de
  /// tipo: status/circunstância/item não somam entre si).
  List<(String, int, Map, String)> grantModifierSources(Character c) => [
        for (final (s, g) in grants(c, 'modifier'))
          (
            'feat:${s.record['name'] is Map ? (s.record['name'] as Map)['en'] ?? '' : s.record['name'] ?? ''}',
            1,
            {
              'modifiers': [
                {
                  'to': g['to'],
                  'skills': ?g['skills'],
                  'skillsOnly': ?g['skillsOnly'],
                  'exceptSkills': ?g['exceptSkills'],
                  'type': ?g['bonusType'],
                  'amount': _evalGrant(c, g['amount']),
                },
              ],
            },
            'grant:${g['_key']}',
          ),
      ];

  /// Bônus de dano das concessões `damageMod` (ex.: Queime! do goblin: magias
  /// e itens alquímicos de fogo). [on] é 'strike' ou 'spell'; vale a
  /// concessão do mesmo tipo de dano (ou sem tipo), com os traços pedidos.
  /// Bônus do mesmo tipo (status, circunstância, item) não somam: fica o maior.
  num damageModifier(Character c,
      {required String on, String? damageType, Iterable<String> traits = const [], num itemLevel = 0, num rank = 1}) {
    final typed = <String, num>{};
    num untyped = 0;
    final have = {for (final t in traits) t.toLowerCase()};
    for (final (_, g) in grants(c, 'damageMod')) {
      if (g['on'] != 'any' && g['on'] != on) continue;
      final dt = g['damageType'];
      if (dt != null && dt != damageType) continue;
      final need = ((g['itemTraits'] as List?) ?? const []).map((x) => '$x'.toLowerCase());
      if (!need.every(have.contains)) continue;
      num v;
      try {
        v = Formula.eval('${g['value']}', {'level': c.level, 'rank': rank, 'itemLevel': itemLevel});
      } on FormulaException {
        continue;
      }
      final t = g['bonusType'] as String?;
      if (t == null) {
        untyped += v;
      } else if (v > (typed[t] ?? 0)) {
        typed[t] = v;
      }
    }
    return untyped + typed.values.fold<num>(0, (a, b) => a + b);
  }

  num _evalGrant(Character c, Object? v) {
    if (v is num) return v;
    if (v is String) {
      try {
        return Formula.eval(v, {'level': c.level});
      } on FormulaException {
        return 0;
      }
    }
    return 0;
  }

  /// PV da ancestralidade pelo tamanho escolhido (null = o do dado).
  num? ancestryHpFromChoice(Character c) {
    num? hp;
    for (final (_, g) in grants(c, 'ancestryHp')) {
      hp = _evalGrant(c, g['value']);
    }
    return hp;
  }

  /// PV extras das concessões (ex.: Robustez da Montanha = nível).
  num grantedHp(Character c) => grants(c, 'hp').fold<num>(0, (a, e) => a + _evalGrant(c, e.$2['value']));

  /// Tamanho atual ('tiny', 'small', 'medium', 'large'...).
  String? sizeOf(Character c) {
    String? size = ancestryOf(c)?['size'] as String?;
    for (final (_, g) in grants(c, 'size')) {
      size = '${g['size']}';
    }
    return size;
  }

  /// Deslocamentos em metros por modo (land, climb, swim, fly, burrow).
  /// Cada modo vale o maior valor concedido (não se somam). Sem concessão
  /// terrestre, usa o deslocamento do dado (a não ser que venha da herança).
  Map<String, num> speedsOf(Character c) {
    final anc = ancestryOf(c);
    final out = <String, num>{};
    final base = (anc?['fields'] as Map?)?['speed'];
    if (base is num && anc?['speedFromHeritage'] != true) out['land'] = base;
    for (final (_, g) in grants(c, 'speed')) {
      final mode = '${g['mode']}';
      final v = _evalGrant(c, g['value']);
      if (v > (out[mode] ?? 0)) out[mode] = v;
    }
    return out;
  }

  /// Sentidos: `{sense, precision, range}` (range em metros; null = sem limite).
  List<Map<String, dynamic>> sensesOf(Character c) {
    final by = <String, Map<String, dynamic>>{};
    void add(Map g) {
      final id = '${g['sense']}';
      final old = by[id];
      final r = g['range'] as num?;
      if (old == null || (old['range'] != null && (r == null || r > (old['range'] as num)))) {
        by[id] = {'sense': id, 'precision': g['precision'] ?? 'precise', 'range': r};
      }
    }

    for (final (_, g) in grants(c, 'sense')) {
      add(g);
    }
    for (final fx in c.activeEffects) {
      if (fx['pending'] == true) continue;
      for (final s in (((fx['effects'] as Map?)?['senses'] as List?) ?? const []).whereType<Map>()) {
        add(s);
      }
    }
    // Visão no escuro maior inclui a comum.
    if (by.containsKey('greater_darkvision')) by.putIfAbsent('darkvision', () => {'sense': 'darkvision', 'precision': 'precise'});
    return by.values.toList();
  }

  bool hasSense(Character c, String sense) => sensesOf(c).any((s) => s['sense'] == sense);

  /// Resistências por tipo de dano (vale a maior de cada tipo).
  Map<String, int> resistancesOf(Character c) {
    final out = <String, int>{};
    for (final (_, g) in grants(c, 'resistance')) {
      final t = '${g['damage']}';
      final v = _evalGrant(c, g['value']).floor();
      if (v > (out[t] ?? 0)) out[t] = v;
    }
    return out;
  }

  /// Traços de criatura (ancestralidade + concedidos, ex.: aquático).
  Set<String> creatureTraitsOf(Character c) => {
        for (final t in ((ancestryOf(c)?['creatureTraits'] as List?) ?? const [])) '$t'.toLowerCase(),
        for (final (_, g) in grants(c, 'trait')) '${g['trait']}'.toLowerCase(),
      };

  /// IDs dos talentos que a ficha tem, inclusive os concedidos por outros
  /// (Saber Adicional pelo Saber Anão, por exemplo).
  Set<String> ownedFeatIds(Character c) => {
        for (final f in c.feats) '${featDef(f['id'])?['id'] ?? f['id']}',
        for (final (_, g) in grants(c, 'feat')) '${g['feat']}',
        for (final l in c.grantLedger.values)
          if (l['fallbackFeat'] != null) '${l['fallbackFeat']}',
      };

  /// Talentos concedidos por outra origem: (id, nota, nome da origem).
  List<(String, Object?, Object?)> grantedFeats(Character c) => [
        for (final (s, g) in grants(c, 'feat')) ('${g['feat']}', g['note'], s.record['name'] ?? s.record['sourceName']),
        for (final l in c.grantLedger.values)
          if (l['fallbackFeat'] != null) ('${l['fallbackFeat']}', l['fallbackNote'], l['sourceName']),
      ];

  /// IDs dos ataques naturais escolhidos.
  List<String> unarmedAttackIds(Character c) => [
        for (final (_, g) in grants(c, 'unarmed'))
          if (g['attack'] != null && g['attack'] != '@option') '${g['attack']}',
      ];

  /// Ataques desarmados da ficha como bases de arma: os naturais escolhidos
  /// (que substituem o punho) ou null para usar o punho padrão do sistema.
  List<Map<String, dynamic>>? unarmedAttacks(Character c) {
    final ids = unarmedAttackIds(c);
    // Golpes do compêndio (rule element Strike): somam-se ao punho.
    final strikes = [
      for (final (_, g) in grants(c, 'strike'))
        {
          'id': g['attack'],
          // Nome do Foundry ("Claw") pela memória dos catálogos (Garra).
          'name': CatalogTranslation.localizeText(system.id, GameTranslations.dataLanguage, g['name']),
          'category': g['category'] == 'unarmed' || ((g['traits'] as List?) ?? const []).contains('unarmed') ? 'unarmed' : g['category'],
          'group': g['group'],
          'ranged': g['range'] != null,
          if (g['range'] != null) 'range': g['range'],
          'damage': g['damage'],
          'damageType': g['damageType'],
          'traits': g['traits'],
          'natural': true,
        },
    ];
    if (ids.isEmpty && strikes.isEmpty) return null;
    if (ids.isEmpty) {
      return [fistBase, ...strikes];
    }
    return [
      for (final id in ids.toSet()) ?naturalAttackBase(id),
      ...strikes,
    ];
  }

  /// Grau do Conhecimento (Lore) dado pelas origens no nível atual. Um só
  /// Conhecimento geral (decisão do José): especialidades não se separam.
  int loreGrantRank(Character c) {
    var rank = 0;
    for (final (_, g) in grants(c, 'lore')) {
      final ranks = (g['ranks'] as Map?) ?? const {'1': 1};
      ranks.forEach((lvl, r) {
        if ((int.tryParse('$lvl') ?? 99) <= c.level && (r as num) > rank) rank = r.toInt();
      });
    }
    return rank;
  }

  /// O Conhecimento (perícia "lore") como entrada única, com as origens.
  List<Map<String, dynamic>> loresOf(Character c) {
    final sources = [for (final (s, _) in grants(c, 'lore')) s.record['name']];
    if (sources.isEmpty) return const [];
    final rank = max(c.skillRanks['lore'] ?? 0, loreGrantRank(c));
    final skill = system.skills.where((sk) => sk['id'] == 'lore').firstOrNull;
    return [
      {
        'name': skill?['name'] ?? {'en': 'Lore', 'pt': 'Conhecimento'},
        'rank': rank,
        'bonus': modifier(c, 'int') + profFor(c, rank),
        'source': {for (final x in sources) originalText(x)}.join(', '),
      },
    ];
  }

  /// Magias inatas concedidas: a magia do sistema + tradição, círculo, usos.
  List<Map<String, dynamic>> innateSpellsOf(Character c) {
    final out = <Map<String, dynamic>>[];
    for (final (s, g) in grants(c, 'innateSpell')) {
      final sp = spellById(g['spell']);
      if (sp == null) continue;
      final rank = g['rank'] == 'halfLevel' ? (c.level / 2).ceil() : ((g['rank'] as num?) ?? sp['level'] ?? 1);
      out.add({
        ...sp,
        'innate': true,
        'innateKey': 'innate:${g['spell']}',
        'tradition': g['tradition'],
        'innateRank': isCantrip(sp) ? max(1, (c.level / 2).ceil()) : rank,
        if (g['uses'] != null) 'uses': g['uses'],
        'per': g['per'],
        'atWill': g['atWill'] == true || isCantrip(sp),
        'restriction': g['restriction'],
        'grantedBy': s.record['name'],
      });
    }
    return out;
  }

  /// Ataque de magia inata: Carisma e no mínimo treinado; quem já conjura
  /// usa a proficiência de conjuração se ela for maior (PF2e/SF2e).
  int innateSpellAttack(Character c) {
    final ab = castingAbility(c);
    final atk = spellAttack(c);
    final casterProf = atk == null || ab == null ? 0 : atk - modifier(c, ab);
    return max(profFor(c, 1), casterProf) + modifier(c, 'cha');
  }

  int innateSpellDc(Character c) => 10 + innateSpellAttack(c);

  /// Usos restantes de uma magia inata (por dia).
  int innateUsesLeft(Character c, Map<String, dynamic> sp) {
    final uses = (sp['uses'] as num?)?.toInt();
    if (uses == null || sp['atWill'] == true) return 999;
    return uses - (c.slotsUsed['${sp['innateKey']}'] ?? 0);
  }

  /// Traços proibidos (ex.: Desafiar a Escuridão proíbe magias de escuridão).
  Set<String> forbiddenTraits(Character c) => {for (final (_, g) in grants(c, 'forbidTrait')) '${g['trait']}'.toLowerCase()};

  /// CD base do teste de recuperação (10 sem concessões; a menor vale).
  int recoveryDcBase(Character c) =>
      grants(c, 'recoveryDc').fold<int>(10, (a, e) => min(a, ((e.$2['base'] as num?) ?? 10).toInt()));

  /// Quanto a condição [id] cai no fim do turno (padrão 1).
  int conditionDecay(Character c, String id) => grants(c, 'conditionDecay')
      .where((e) => e.$2['condition'] == id)
      .fold<int>(1, (a, e) => max(a, ((e.$2['amount'] as num?) ?? 1).toInt()));

  bool ignoresArmorSpeedPenalty(Character c) => grants(c, 'armorSpeedPenalty').any((e) => e.$2['ignore'] == true);

  bool ignoresFallDamage(Character c) => grants(c, 'noFallDamage').isNotEmpty;

  /// Formas do Mudar de Forma (kitsune, tanuki, yaoguai...): as alternâncias
  /// "change-shape" das regras do Foundry viram escolhas desse grupo; aqui
  /// elas são as formas que a ação oferece (José, 30/12). Vazio = não muda.
  List<Map<String, dynamic>> changeShapeForms(Character c) {
    final seen = <String>{};
    return [
      for (final ch in grantChoices(c))
        if (ch.group == changeShapeGroup)
          for (final o in ch.options)
            if (seen.add('${o['id']}')) o,
    ];
  }

  /// Quanto do dano de queda a ficha sofre: 0 (asas do strix e do dragonete,
  /// concessão noFallDamage), 0,5 (Cair de Pé) ou 1. Lido do texto original
  /// das habilidades de ancestralidade (José, 30/12).
  double fallDamageFactor(Character c) {
    if (ignoresFallDamage(c)) return 0;
    var f = 1.0;
    for (final a in ancestryAbilities(c)) {
      final t = originalText(a['text']).toLowerCase();
      if (t.contains('no damage from falling')) return 0;
      if (t.contains('when you fall, you take only half')) f = 0.5;
    }
    return f;
  }

  /// Notas informativas das concessões (o que a ficha mostra mas o VTT não
  /// automatiza): respiração, notas condicionais etc.
  List<(GrantSource, Map<String, dynamic>)> grantNotes(Character c) => [
        for (final e in grants(c))
          if (const {'note', 'breath'}.contains(e.$2['type'])) e,
      ];

  // ------------------------------------------------------------ armas

  /// Categoria usada só para a proficiência (familiaridade com armas: marcial
  /// conta como simples etc.). A categoria real da arma não muda.
  String proficiencyCategory(Character c, Map<String, dynamic> base) {
    var cat = '${base['category']}';
    for (final (_, g) in grants(c, 'weaponFamiliarity')) {
      if (!_weaponMatches(g, base)) continue;
      final shifted = (g['shift'] as Map?)?[cat];
      if (shifted is String) cat = shifted;
    }
    return cat;
  }

  bool _weaponMatches(Map g, Map<String, dynamic> base) {
    final traits = ((base['traits'] as List?) ?? const []).map((t) => '$t'.toLowerCase()).toSet();
    final byTrait = ((g['traits'] as List?) ?? const []).any((t) => traits.contains('$t'.toLowerCase()));
    final byId = ((g['weapons'] as List?) ?? const []).contains(base['id']);
    final byGroup = ((g['groups'] as List?) ?? const []).contains(base['group']);
    final cats = g['categories'] as List?;
    if (cats != null && !cats.contains(base['category'])) return false;
    return byTrait || byId || byGroup;
  }

  /// Grau de treinamento específico com a arma (ex.: Pistola de Clã), ou 0.
  int weaponTrainingRank(Character c, Map<String, dynamic> base) {
    var best = 0;
    for (final (_, g) in grants(c, 'weaponTraining')) {
      if (!_weaponMatches(g, base)) continue;
      final r = g['rank'];
      final v = r == 'classWeapons'
          ? max((c.inputs['simpleRank'] ?? 0).toInt(), (c.inputs['martialRank'] ?? 0).toInt())
          : ((r as num?) ?? 0).toInt();
      best = max(best, v);
    }
    return best;
  }

  /// Especialização crítica pela familiaridade (a partir do nível dado).
  bool critSpecialization(Character c, Map<String, dynamic> base) => grants(c, 'weaponFamiliarity')
      .any((e) => e.$2['critSpecLevel'] is num && c.level >= (e.$2['critSpecLevel'] as num) && _weaponMatches(e.$2, base));

  // ------------------------------------------------------------ ações

  /// Aplica as modificações de outros talentos numa ação (ex.: Asas Fortes
  /// muda o voo de Alçar Voo; Passada Desperta muda a Passada Selvagem).
  Map<String, dynamic> modifiedAction(Character c, Map<String, dynamic> action) {
    final mods = grants(c, 'actionMod').where((e) => e.$2['action'] == action['id']).toList();
    if (mods.isEmpty) return action;
    final out = Map<String, dynamic>.from(action);
    for (final (_, g) in mods) {
      final set = Map<String, dynamic>.from((g['set'] as Map?) ?? const {});
      if (out['move'] is Map) {
        out['move'] = {...Map<String, dynamic>.from(out['move'] as Map), ...set};
      } else {
        out.addAll(set);
      }
    }
    return out;
  }

  /// Habilidades de ancestralidade da ficha (para consulta e para as ações):
  /// traços da ancestralidade, habilidades da herança/variante e dos talentos.
  List<Map<String, dynamic>> ancestryAbilities(Character c) => [
        for (final s in grantSources(c))
          if (s.kind == 'ability') localizedAbility(s.record),
        // Ações concedidas pela ancestralidade, herança e talentos.
        for (final (_, g) in grants(c, 'action')) localizedAbility(actionGrantAbility(g)),
      ];

  /// Nome e textos montados depois da tradução do sistema saem traduzidos
  /// pela memória dos catálogos (José, 30/12: Asas do strix em inglês).
  Map<String, dynamic> localizedAbility(Map<String, dynamic> a) {
    Object? tr(Object? v) => CatalogTranslation.localizeText(system.id, GameTranslations.dataLanguage, v);
    if (a['name'] is! String && a['text'] is! String && a['summary'] is! String) return a;
    return {
      ...a,
      'name': tr(a['name']),
      if (a.containsKey('text')) 'text': tr(a['text']),
      if (a.containsKey('summary')) 'summary': tr(a['summary']),
    };
  }

  /// Talento da ficha com os dados completos (definição + o que a ficha guarda).
  Map<String, dynamic> featWithDef(Map<String, dynamic> entry) {
    final def = featDef(entry['id']);
    return def == null ? entry : {...def, ...entry, 'id': def['id'], 'name': def['name'], 'summary': def['summary']};
  }

  /// Chave de uso de uma frequência: por rodada fica nas ações do turno
  /// (zeradas no começo do turno); por minuto, nos usos do descanso curto;
  /// o resto (dia, hora), nos usos do descanso.
  (Map<String, int>, String)? frequencyStore(Character c, Map action, String key) {
    final f = action['frequency'];
    if (f is! Map) return null;
    final per = f['per'];
    if (per == 'round' || per == 'turn') return (c.actionsUsed, 'freq:$key');
    return (c.slotsUsed, per == 'minute' ? '$shortRestUsePrefix$key' : 'freq:$key');
  }

  int frequencyLeft(Character c, Map action, String key) {
    final st = frequencyStore(c, action, key);
    if (st == null) return 999;
    final times = ((action['frequency'] as Map)['times'] as num?)?.toInt() ?? 1;
    return times - (st.$1[st.$2] ?? 0);
  }

  void useFrequency(Character c, Map action, String key) {
    final st = frequencyStore(c, action, key);
    if (st != null) st.$1[st.$2] = (st.$1[st.$2] ?? 0) + 1;
  }

  /// Bônus que depende do grau numa perícia (ex.: Reforço Anão +1/+2/+3).
  num? valueByRank(Character c, Map byRank) {
    final rank = c.skillRanks['${byRank['skill']}'] ?? 0;
    num? v;
    ((byRank['values'] as Map?) ?? const {}).forEach((k, val) {
      if ((int.tryParse('$k') ?? 99) <= rank) v = val as num;
    });
    return v;
  }

  // ------------------------------------------------------------ pré-requisitos

  /// Pré-requisito em texto que cita heranças da ancestralidade da ficha
  /// (José, 31/12). Cada alternativa ("A, B or C") é uma herança ou um
  /// talento: com uma atendida, libera; com todas conhecidas e nenhuma
  /// atendida, bloqueia; com alguma que o app não entende, o mestre confirma.
  /// "any heritage except X" bloqueia só a herança X. Null quando o texto não
  /// cita herança nenhuma.
  PrereqResult? heritageTextCheck(Character c, String text) {
    final heritages = [
      for (final h in ((ancestryOf(c)?['heritages'] as List?) ?? const []).whereType<Map>()) (h, originalText(h['name']).toLowerCase()),
    ];
    if (heritages.isEmpty) return null;
    final low = text.toLowerCase().trim();
    final mine = heritageOf(c);
    String strip(String s) => s.replaceAll(RegExp(r'\s+heritage$'), '').replaceAll(RegExp(r'^(?:the|a|an)\s+'), '').trim();
    Map? heritageNamed(String alt) {
      final a = strip(alt);
      if (a.length < 3) return null;
      return heritages.where((h) => h.$2 == a || h.$2.startsWith('$a ') || a.startsWith('${h.$2} ')).firstOrNull?.$1 ??
          heritages.where((h) => h.$2.contains(a) || a.contains(h.$2)).firstOrNull?.$1;
    }

    final except = RegExp(r'^any heritage except (.+)$').firstMatch(low);
    if (except != null) {
      final h = heritageNamed(except.group(1)!);
      if (h == null) return null;
      return PrereqResult(mine != null && !_matches(h, mine['id']));
    }
    final alts = [for (final a in low.split(RegExp(r',\s*(?:or\s+)?|\s+or\s+'))) if (a.trim().isNotEmpty) a.trim()];
    var cited = false, unknown = false;
    for (final alt in alts) {
      final h = heritageNamed(alt);
      if (h != null) {
        cited = true;
        if (mine != null && _matches(h, mine['id'])) return const PrereqResult(true);
        continue;
      }
      final feat = _index.feats.where((x) => originalText(x['name']).toLowerCase() == strip(alt)).firstOrNull;
      if (feat != null) {
        if (ownedFeatIds(c).contains(feat['id'])) return const PrereqResult(true);
        continue;
      }
      unknown = true;
    }
    if (!cited) return null;
    return unknown ? const PrereqResult(true, needsGm: true) : const PrereqResult(false);
  }

  PrereqResult prereqCheck(Character c, Object? p) {
    if (p == null) return const PrereqResult(true);
    if (p is! Map) return const PrereqResult(true);
    if (p['all'] is List) {
      var gm = false;
      for (final x in p['all'] as List) {
        final r = prereqCheck(c, x);
        if (!r.ok) return r;
        gm |= r.needsGm;
      }
      return PrereqResult(true, needsGm: gm);
    }
    if (p['any'] is List) {
      final rs = [for (final x in p['any'] as List) prereqCheck(c, x)];
      final ok = rs.where((r) => r.ok).toList();
      return ok.isEmpty ? const PrereqResult(false) : PrereqResult(true, needsGm: ok.every((r) => r.needsGm));
    }
    if (p['not'] != null) {
      final r = prereqCheck(c, p['not']);
      return PrereqResult(!r.ok);
    }
    if (p['feat'] != null) return PrereqResult(ownedFeatIds(c).contains(featDef(p['feat'])?['id'] ?? p['feat']));
    if (p['ability'] != null) return PrereqResult(ancestryAbilities(c).any((a) => a['id'] == p['ability']));
    if (p['heritage'] != null) return PrereqResult(heritageOf(c)?['id'] == p['heritage']);
    if (p['sense'] != null) return PrereqResult(hasSense(c, '${p['sense']}'));
    if (p['skill'] != null) {
      final id = '${p['skill']}';
      final rank = id == 'perception' ? (c.saveRanks[id] ?? 0) : (c.skillRanks[id] ?? 0);
      return PrereqResult(rank >= ((p['rank'] as num?) ?? 1));
    }
    if (p['size'] != null) return PrereqResult(sizeOf(c) == p['size']);
    if (p['trait'] != null) return PrereqResult(creatureTraitsOf(c).contains('${p['trait']}'.toLowerCase()));
    if (p['speed'] != null) return PrereqResult((speedsOf(c)['${p['speed']}'] ?? 0) > 0);
    if (p['deity'] != null) return const PrereqResult(true, needsGm: true);
    // Texto citando heranças (José, 31/12): "irongut goblin or razortooth
    // goblin heritage" confere a herança da ficha (e talentos citados).
    if (p['text'] != null) return heritageTextCheck(c, '${p['text']}') ?? const PrereqResult(true, needsGm: true);
    if (p['versatileHeritage'] == true) {
      return PrereqResult(heritageOf(c)?['versatile'] == true, outOfScope: true);
    }
    return const PrereqResult(true);
  }

  /// O talento pode ser escolhido agora? (nível, herança, pré-requisitos,
  /// repetição). Raridade fica com o mestre (ver [restricted]).
  PrereqResult canTakeFeat(Character c, Map<String, dynamic> def, int level) {
    if (def['outOfScope'] == true) return const PrereqResult(false, outOfScope: true);
    if (((def['level'] as num?) ?? 1) > level) return const PrereqResult(false);
    if (def['heritage'] != null && heritageOf(c)?['id'] != def['heritage']) return const PrereqResult(false);
    if (def['repeatable'] != true && ownedFeatIds(c).contains(def['id'])) return const PrereqResult(false);
    return prereqCheck(c, def['prereqs']);
  }

  /// Conteúdo incomum/raro/único: precisa da liberação do mestre.
  bool restricted(Map<String, dynamic> rec) {
    final r = '${rec['rarity'] ?? 'common'}';
    return r != 'common';
  }

  // ------------------------------------------------------------ concessões únicas

  /// Aplica (uma vez) e desfaz as concessões únicas das origens ativas:
  /// itens (com substituição, ex.: Pistola de Clã no lugar da Adaga de Clã)
  /// e treinamento em perícias (com a perícia substituta quando já treinado).
  /// Pode ser chamado a qualquer momento: nunca duplica.
  /// [itemName]: nome do item na língua da interface.
  void syncGrants(Character c, {String Function(Map<String, dynamic> base)? itemName}) {
    clearSyncCache();
    final desired = <String, (GrantSource, Map<String, dynamic>)>{};
    final replaced = <String>{};
    for (final (_, g) in grants(c)) {
      if (g['type'] == 'item' && g['replaces'] != null) replaced.add('${g['replaces']}');
    }
    for (final (s, g) in grants(c)) {
      if (g['type'] == 'item' && !replaced.contains(g['key'])) desired['item:${g['key']}'] = (s, g);
      if (g['type'] == 'skill') desired['skill:${s.key}:${g['skill']}'] = (s, g);
      // Conhecimento único: todas as origens de Saber treinam a mesma perícia
      // (uma entrada; o grau acompanha o nível).
      if (g['type'] == 'lore' && !desired.containsKey('skill:lore')) {
        desired['skill:lore'] = (s, {'type': 'skill', 'skill': 'lore', 'rank': loreGrantRank(c)});
      }
      // Catálogo: "treinado na perícia escolhida" chega como grau (rank) com
      // alvo = perícia; vira treinamento comum (com substituta se repetir).
      if (g['type'] == 'rank' && system.skills.any((sk) => sk['id'] == g['target'])) {
        desired['skill:${s.key}:${g['target']}'] = (s, {'type': 'skill', 'skill': '${g['target']}', 'rank': g['rank'] ?? 1, 'fallback': 'choice'});
      }
    }
    // Desfaz o que não vale mais (o Conhecimento também quando o grau muda).
    for (final key in c.grantLedger.keys.toList()) {
      if (desired.containsKey(key) && !(key == 'skill:lore' && c.grantLedger[key]!['rank'] != desired[key]!.$2['rank'])) continue;
      final l = c.grantLedger.remove(key)!;
      if (l['itemId'] != null) c.inventory.removeWhere((i) => i['id'] == l['itemId']);
      for (final sk in [l['skill'], l['chosen']]) {
        if (sk == null || (sk == l['skill'] && l['applied'] != true)) continue;
        if ((c.skillRanks['$sk'] ?? 0) == ((l['rank'] as num?) ?? 1)) {
          final prev = ((sk == l['skill'] ? l['prev'] : l['chosenPrev']) as num? ?? 0).toInt();
          if (prev <= 0) {
            c.skillRanks.remove('$sk');
          } else {
            c.skillRanks['$sk'] = prev;
          }
        }
      }
    }
    // Aplica o que falta.
    for (final MapEntry(:key, value: (s, g)) in desired.entries) {
      final l = c.grantLedger[key];
      if (g['type'] == 'item') {
        if (l != null) continue;
        final base = weaponBase(g['weapon']);
        if (base == null) continue;
        final id = Character.newId();
        c.inventory.add({
          'id': id,
          'name': itemName?.call(base) ?? originalText(base['name']),
          'kind': 'weapon',
          'baseId': base['id'],
          'qty': 1,
          'grantedBy': key,
        });
        c.grantLedger[key] = {'type': 'item', 'itemId': id, 'source': s.key};
        continue;
      }
      // Perícia.
      final skill = '${g['skill']}';
      final rank = ((g['rank'] as num?) ?? 1).toInt();
      if (l == null) {
        final prev = c.skillRanks[skill] ?? 0;
        if (prev >= rank && g['fallback'] != null) {
          final fb = g['fallback'];
          c.grantLedger[key] = {
            'type': 'skill', 'skill': skill, 'rank': rank, 'applied': false, 'source': s.key, 'sourceName': s.record['name'],
            if (fb == 'choice') 'fallback': 'choice',
            if (fb is Map) 'fallbackFeat': fb['feat'],
            if (fb is Map) 'fallbackNote': fb['note'],
          };
        } else {
          if (prev < rank) c.skillRanks[skill] = rank;
          c.grantLedger[key] = {'type': 'skill', 'skill': skill, 'rank': rank, 'prev': prev, 'applied': prev < rank, 'source': s.key};
        }
      }
    }
    syncRanks(c);
  }

  /// Graus de proficiência concedidos (classe do catálogo: salvamentos,
  /// Percepção, armas, defesa, magia). Só sobem, nunca descem: chamar de novo
  /// não muda nada. A base vem da classe; cada concessão `rank` até o nível
  /// atual eleva o alvo.
  void syncRanks(Character c) {
    final cls = classById(c.classId);
    if (cls == null || cls['catalog'] != true) return;
    void up(Map<String, num> m, String k, int r) {
      if ((m[k] ?? 0) < r) m[k] = r;
    }

    final saves = <String, num>{...c.saveRanks};
    ((cls['saveRanks'] as Map?) ?? const {}).forEach((k, v) => up(saves, '$k', (v as num).toInt()));
    ((cls['otherRanks'] as Map?) ?? const {}).forEach((k, v) => up(saves, '$k', (v as num).toInt()));
    final inputsNow = <String, num>{...c.inputs};
    for (final (_, g) in grants(c, 'rank')) {
      var r = ((g['rank'] as num?) ?? 1).toInt();
      ((g['ranks'] as Map?) ?? const {}).forEach((lvl, v) {
        if ((int.tryParse('$lvl') ?? 99) <= c.level && (v as num) > r) r = v.toInt();
      });
      final t = '${g['target']}';
      if (const ['fortitude', 'reflex', 'will', 'perception'].contains(t)) {
        up(saves, t, r);
      } else if (const ['unarmed', 'simple', 'martial', 'advanced'].contains(t)) {
        if (inputs.any((i) => i['id'] == '${t}Rank')) up(inputsNow, '${t}Rank', r);
      } else if (t == 'spell') {
        if (((cls['inputDefaults'] as Map?)?['spellRank'] as num? ?? 0) > 0) up(inputsNow, 'spellRank', r);
      } else if (t == 'unarmored' || t == 'light') {
        // A ficha tem um grau só de armadura: vale o da defesa sem armadura/leve.
        up(inputsNow, 'armorRank', r);
      } else if (t == 'classDC') {
        if (inputs.any((i) => i['id'] == 'classDcRank')) up(inputsNow, 'classDcRank', r);
      }
    }
    saves.forEach((k, v) => c.saveRanks[k] = v.toInt());
    inputsNow.forEach((k, v) => c.inputs[k] = v);
  }

  /// Escolhe a perícia substituta de uma concessão (ledger [key]).
  void chooseFallbackSkill(Character c, String key, String? skill) {
    final l = c.grantLedger[key];
    if (l == null) return;
    final rank = ((l['rank'] as num?) ?? 1).toInt();
    final old = l['chosen'];
    if (old != null && (c.skillRanks['$old'] ?? 0) == rank) {
      final prev = (l['chosenPrev'] as num? ?? 0).toInt();
      if (prev <= 0) {
        c.skillRanks.remove('$old');
      } else {
        c.skillRanks['$old'] = prev;
      }
    }
    l.remove('chosen');
    l.remove('chosenPrev');
    if (skill != null) {
      l['chosen'] = skill;
      l['chosenPrev'] = c.skillRanks[skill] ?? 0;
      if ((c.skillRanks[skill] ?? 0) < rank) c.skillRanks[skill] = rank;
    }
  }

  /// Muda a ancestralidade/herança antiga (ID ou alias) para o ID atual
  /// dos dados, sem perder nada. Devolve true se mudou.
  bool migrateAncestryIds(Character c) {
    var changed = false;
    final anc = ancestries.where((a) => _matches(a, c.ancestryId)).firstOrNull;
    if (anc != null && anc['id'] != c.ancestryId) {
      c.ancestryId = '${anc['id']}';
      changed = true;
    }
    final her = heritageOf(c);
    if (her != null && her['id'] != c.heritageId) {
      c.heritageId = '${her['id']}';
      changed = true;
    }
    for (final f in c.feats) {
      final def = featDef(f['id']);
      if (def != null && def['id'] != f['id']) {
        f['id'] = def['id'];
        changed = true;
      }
    }
    return changed;
  }

  /// Ordem dos tamanhos (para comparar).
  int sizeIndex(String? size) => _sizes.indexOf(size ?? 'medium');
}

/// Ações das habilidades de ancestralidade com as modificações aplicadas.
List<GrantedAction> modifiedActions(RulesEngine e, Character c, List<GrantedAction> list) => [
      for (final g in list)
        g.source == 'feat' || g.source == 'ancestry'
            ? GrantedAction(g.ability, e.modifiedAction(c, g.action), source: g.source)
            : g,
    ];

/// Concessão `{type: action}` do catálogo como habilidade da ficha: nome,
/// texto e custo (o custo vira botão na hotbar; reação e passiva ficam só
/// na ficha para ler). Dados antigos sem texto mostram um aviso no lugar.
Map<String, dynamic> actionGrantAbility(Map g) {
  final text = g['text'];
  final hasText = text != null && '$text'.trim().isNotEmpty;
  return {
    'id': '${g['action'] ?? slugId('${g['name']}')}',
    'name': g['name'],
    'actions': g['actions'] ?? '',
    'summary': g['summary'] ?? (hasText ? null : {'pt': 'Ação concedida (veja o livro para os detalhes).', 'en': 'Granted action (see the book for details).'}),
    'text': hasText ? text : {'pt': 'Ação concedida pela origem. Os dados não trazem a descrição.', 'en': 'Action granted by the origin. The data has no description.'},
    if (g['frequency'] != null) 'frequency': g['frequency'],
    if (g['traits'] != null) 'traits': g['traits'],
    'granted': true,
  };
}
