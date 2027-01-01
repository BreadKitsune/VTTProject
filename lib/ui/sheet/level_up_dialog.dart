import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../games/translations.dart';
import '../../core/l10n.dart';
import '../../rules/ancestry_rules.dart';
import '../../rules/archetypes.dart';
import '../../rules/catalog_build.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import 'sheet_icons.dart';
import 'sheet_style.dart';
import '../widgets/cost_icons.dart';
import 'ancestry_panel.dart' show AncestryRecordInfo;
import 'character_sheet.dart' show signed;

/// Lista de talentos de um sistema (`games/<id>/_feats.json`), carregada sob demanda.
class FeatCatalog {
  static final Map<String, List<Map<String, dynamic>>> _cache = {};

  static Future<List<Map<String, dynamic>>> load(String systemId) async {
    final key = '$systemId|${GameTranslations.dataLanguage}';
    final c = _cache[key];
    if (c != null) return c;
    try {
      final j = await GameTranslations.localize(
          systemId, 'feats', jsonDecode(await rootBundle.loadString('games/$systemId/_feats.json')) as Map<String, dynamic>);
      return _cache[key] = ((j['feats'] as List?) ?? const [])
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    } catch (_) {
      return _cache[key] = [];
    }
  }
}

/// Resultado do assistente de level up.
class LevelUpChoices {
  String? classId;
  String? subclassId;
  final Map<String, int> attributeDelta = {};
  final List<Map<String, dynamic>> feats = [];

  /// Truques e magias novas (ids).
  final List<String> spells = [];

  /// Perícias que sobem um grau (aumentos de perícia).
  final List<String> skillIncreases = [];
}

/// Assistente de subir de nível: mostra as habilidades de classe do novo
/// nível, as escolhas (subclasse como estilo de luta), os talentos (com busca)
/// e os aumentos de atributo com + e -. Devolve null se cancelar.
/// [allowRestricted]: mestre (vê conteúdo incomum/raro sem liberação).
Future<LevelUpChoices?> showLevelUpDialog(BuildContext context,
    {required RulesEngine engine, required Character character, bool allowRestricted = true}) {
  return showDialog<LevelUpChoices>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _LevelUpDialog(engine: engine, character: character, allowRestricted: allowRestricted),
  );
}

class _LevelUpDialog extends StatefulWidget {
  const _LevelUpDialog({required this.engine, required this.character, required this.allowRestricted});
  final RulesEngine engine;
  final Character character;
  final bool allowRestricted;

  @override
  State<_LevelUpDialog> createState() => _LevelUpDialogState();
}

class _LevelUpDialogState extends State<_LevelUpDialog> {
  late final RulesEngine e = widget.engine;
  late final Character c = widget.character;
  late final LevelUpChoices _ch = LevelUpChoices()
    ..classId = e.classEntries(c).firstOrNull?['classId'] as String? ?? c.classId;

  /// Tipo de talento → talento escolhido (Paizo).
  final Map<String, Map<String, dynamic>?> _featSlots = {};

  Map<String, dynamic> get _cfg => e.system.mapOf('levelUp');
  int get _newLevel => c.level + 1;

  /// Nível que a classe escolhida terá depois de subir.
  int get _newClassLevel {
    final entry = e.classEntries(c).where((x) => x['classId'] == _ch.classId).firstOrNull;
    return ((entry?['level'] as num?)?.toInt() ?? 0) + 1;
  }

  Map<String, dynamic>? get _class => e.classById(_ch.classId);

  List<Map<String, dynamic>> get _newFeatures => [
        for (final f in ((_class?['features'] as List?) ?? const []).whereType<Map>())
          if ((f['level'] as num?)?.toInt() == _newClassLevel) Map<String, dynamic>.from(f),
      ];

  bool get _needsSubclass {
    final cls = _class;
    if (cls == null || ((cls['subclasses'] as List?) ?? const []).isEmpty) return false;
    final entry = e.classEntries(c).where((x) => x['classId'] == _ch.classId).firstOrNull;
    if (entry?['subclassId'] != null) return false;
    return _newClassLevel >= ((cls['subclassLevel'] as num?)?.toInt() ?? 3);
  }

  /// Tipos de talento ganhos neste nível.
  /// Catálogos (SF2e): os níveis vêm da classe (Mystic e Technomancer têm
  /// talento de classe só a partir do 2º nível, por exemplo).
  List<String> get _featTypes => [
        for (final f in ((_cfg['feats'] as List?) ?? const []).whereType<Map>())
          if ((e.usesCatalogBuild && e.featLevelsFor(c, '${f['type']}').isNotEmpty
                  ? e.featLevelsFor(c, '${f['type']}')
                  : ((f['levels'] as List?) ?? const []))
              .contains(_newLevel))
            '${f['type']}',
      ];

  /// Aumentos de atributo neste nível: (quantidade, máximo por atributo).
  (int, int)? get _boosts {
    final b = _cfg['attributeBoosts'] as Map?;
    if (b == null || !((b['levels'] as List?) ?? const []).contains(_newLevel)) return null;
    return ((b['count'] as num?)?.toInt() ?? 4, (b['maxPerAttribute'] as num?)?.toInt() ?? 1);
  }

  int get _spent => _ch.attributeDelta.values.fold(0, (a, b) => a + b);

  /// Personagem como ficará depois de subir (para saber o círculo de magia novo).
  Character get _after {
    final copy = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    e.ensureClassLevels(copy);
    copy.level++;
    final entry = copy.classLevels.where((x) => x['classId'] == _ch.classId).firstOrNull;
    if (entry != null) {
      entry['level'] = ((entry['level'] as num?)?.toInt() ?? 0) + 1;
    } else if (_ch.classId != null) {
      copy.classLevels.add({'classId': _ch.classId, 'level': 1});
    }
    return copy;
  }

  /// Truques e magias novas deste nível: (truques, magias, círculo máximo).
  (int, int, int) get _spellPicks {
    final (cantrips, spells) = e.spellsOnLevelUp(_ch.classId, _newClassLevel);
    if (cantrips == 0 && spells == 0) return (0, 0, 0);
    final after = _after;
    final slots = e.spellSlots(after).length;
    return (cantrips, spells, slots);
  }

  final Set<String> _newCantrips = {};
  final Set<String> _newSpells = {};
  String _spellQuery = '';
  int _step = 0;

  List<Map<String, dynamic>> get _spellPool {
    final known = c.spells.map((k) => k['id']).toSet();
    final sc = e.classById(_ch.classId)?['spellcasting'];
    final list = sc is Map ? '${sc['list']}' : null;
    return [
      for (final sp in e.allSpells)
        if (sp['focus'] != true && !known.contains(sp['id']))
          if (list == null ||
              list == 'any' ||
              ((sp['classes'] as List?) ?? const []).contains(list) ||
              ((sp['traditions'] as List?) ?? const []).contains(list))
            sp,
    ];
  }

  int _need(bool cantrips) {
    final (nc, ns, maxLevel) = _spellPicks;
    final want = cantrips ? nc : ns;
    final have = _spellPool
        .where((sp) => cantrips
            ? e.isCantrip(sp)
            : !e.isCantrip(sp) && ((sp['level'] as num?) ?? 1) >= 1 && ((sp['level'] as num?) ?? 1) <= maxLevel)
        .length;
    return want < have ? want : have;
  }

  /// Etapas na ordem: classe, habilidades, subclasse, talentos, atributos e
  /// magias. Cada uma precisa estar completa para seguir.
  List<String> get _steps => [
        if (e.allowsMulticlass && e.classes.isNotEmpty) 'class',
        'features',
        if (_needsSubclass) 'subclass',
        if (_featTypes.isNotEmpty) 'feats',
        if (_boosts != null) 'boosts',
        if (_skillUps > 0) 'skills',
        if (_spellPicks.$1 > 0 || _spellPicks.$2 > 0) 'spells',
      ];

  bool _stepValid(String step) {
    switch (step) {
      case 'class':
        return _ch.classId != null;
      case 'subclass':
        return _ch.subclassId != null;
      case 'feats':
        return _featTypes.every((t) => _featSlots[t] != null);
      case 'boosts':
        return _spent == _boosts!.$1;
      case 'skills':
        return _skillPicks.length == _skillUps && _skillPicks.where((id) => (c.skillRanks[id] ?? 0) == 0).length >= _intTrained;
      case 'spells':
        return _newCantrips.length == _need(true) && _newSpells.length == _need(false);
    }
    return true;
  }

  bool get _ready => _steps.every(_stepValid);

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final steps = _steps;
    final at = _step.clamp(0, steps.length - 1);
    final step = steps[at];
    final last = at >= steps.length - 1;
    final body = switch (step) {
      'class' => _classStep(s),
      'subclass' => _subclassStep(s),
      'feats' => [
          SheetTitle(s.t('lvl.feats')),
          for (final type in _featTypes) _featRow(type, _featSlots[type], (f) => setState(() => _featSlots[type] = f)),
        ],
      'boosts' => _boostsStep(s),
      'skills' => _skillsStep(s),
      'spells' => _spellsStep(s),
      _ => _featuresStep(s),
    };
    return AlertDialog(
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(s.t('lvl.title', {'name': c.name, 'from': '${c.level}', 'to': '$_newLevel'})),
        const SizedBox(height: 8),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (var k = 0; k < steps.length; k++)
            ChoiceChip(
              visualDensity: VisualDensity.compact,
              label: Text('${k + 1}. ${s.t('lvl.step.${steps[k]}')}', style: const TextStyle(fontSize: 12)),
              selected: k == at,
              onSelected: k <= at || steps.take(k).every(_stepValid) ? (_) => setState(() => _step = k) : null,
            ),
        ]),
      ]),
      content: SizedBox(
        width: 620,
        height: 480,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: body),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('sheet.later'))),
        if (at > 0) TextButton(onPressed: () => setState(() => _step = at - 1), child: Text(s.t('wiz.back'))),
        if (!last)
          FilledButton(
            onPressed: _stepValid(step) ? () => setState(() => _step = at + 1) : null,
            child: Text(s.t('wiz.next')),
          )
        else
          FilledButton.icon(
            onPressed: _ready
                ? () {
                    _ch.feats
                      ..clear()
                      ..addAll([
                        for (final e in _featSlots.entries)
                          if (e.value != null) {...e.value!, 'type': e.key, 'level': _newLevel},
                      ]);
                    _ch.spells
                      ..clear()
                      ..addAll([..._newCantrips, ..._newSpells]);
                    _ch.skillIncreases
                      ..clear()
                      ..addAll(_skillPicks);
                    Navigator.pop(context, _ch);
                  }
                : null,
            icon: const Icon(Icons.upgrade),
            label: Text(s.t('lvl.confirm')),
          ),
      ],
    );
  }

  List<Widget> _classStep(AppStrings s) => [
        Text(s.t('lvl.classHint'), style: const TextStyle(fontSize: 13)),
        const SizedBox(height: 8),
        DropdownButtonFormField<String?>(
          initialValue: _ch.classId,
          decoration: InputDecoration(labelText: s.t('class.levelIn')),
          items: [
            for (final k in e.classes)
              DropdownMenuItem(
                value: k['id'] as String,
                child: Text(
                    '${s.pick(k['name'])}${e.classEntries(c).any((x) => x['classId'] == k['id']) ? '' : '  (${s.t('class.newMulticlass')})'}'),
              ),
          ],
          onChanged: (v) => setState(() {
            _ch.classId = v;
            _ch.subclassId = null;
            _ch.attributeDelta.clear();
            _featSlots.clear();
            _newCantrips.clear();
            _newSpells.clear();
          }),
        ),
      ];

  List<Widget> _featuresStep(AppStrings s) => [
        SheetTitle(s.t('lvl.features', {'cls': s.pick(_class?['name']), 'n': '$_newClassLevel'})),
        if (_newFeatures.isEmpty)
          Text(s.t('lvl.noFeatures'), style: TextStyle(color: context.palette.inkMuted))
        else
          for (final f in _newFeatures)
            ExpansionTile(
              dense: true,
              tilePadding: EdgeInsets.zero,
              initiallyExpanded: _newFeatures.length <= 2,
              leading: Icon(Icons.workspace_premium, color: context.palette.accent),
              title: Text(s.pick(f['name'])),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 40, bottom: 8),
                    child: Text(s.pick(f['description']), style: const TextStyle(fontSize: 13)),
                  ),
                ),
              ],
            ),
        for (final t in e.system.listOf('levelFeatures').where((f) => ((f['levels'] as List?) ?? const []).contains(_newLevel)))
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.auto_awesome, color: context.palette.accent),
            title: Text(s.pick(t['text'])),
          ),
      ];

  List<Widget> _subclassStep(AppStrings s) => [
        SheetTitle(s.pick(_class?['subclassLabel'] ?? {'pt': 'Subclasse', 'en': 'Subclass'})),
        RadioGroup<String>(
          groupValue: _ch.subclassId,
          onChanged: (v) => setState(() => _ch.subclassId = v),
          child: Column(children: [
            for (final sc in ((_class?['subclasses'] as List?) ?? const []).whereType<Map>())
              RadioListTile<String>(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: '${sc['id']}',
                title: Text(s.pick(sc['name'])),
                subtitle: sc['description'] == null ? null : Text(s.pick(sc['description']), style: const TextStyle(fontSize: 12)),
              ),
          ]),
        ),
      ];

  /// Aumentos de perícia deste nível (Paizo): um nos níveis da tabela (e
  /// em todo nível para ladino/investigador), mais um "treinado" se a
  /// Inteligência subir.
  Map<String, dynamic> get _skillCfg => (_cfg['skillIncreases'] as Map?)?.cast<String, dynamic>() ?? const {};

  int get _baseSkillUps {
    final cfg = _skillCfg;
    if (cfg.isEmpty) return 0;
    if (((cfg['levels'] as List?) ?? const []).contains(_newLevel)) return 1;
    final from = ((cfg['everyLevelFrom'] as Map?) ?? const {})[_ch.classId];
    return from is num && _newClassLevel >= from ? 1 : 0;
  }

  int get _intTrained => _skillCfg.isNotEmpty && (_ch.attributeDelta['int'] ?? 0) > 0 ? 1 : 0;
  int get _skillUps => _baseSkillUps + _intTrained;
  final Set<String> _skillPicks = {};

  /// Grau máximo que a perícia pode alcançar neste nível (mestre no 7º, lendário no 15º).
  int _rankCap() {
    final min = ((_skillCfg['minLevel'] as Map?) ?? const {});
    var cap = e.ranks.length - 1;
    for (var r = e.ranks.length - 1; r >= 1; r--) {
      final need = min['$r'];
      if (need is num && _newLevel < need) cap = r - 1;
    }
    return cap;
  }

  List<Widget> _skillsStep(AppStrings s) {
    final cap = _rankCap();
    final skills = [...e.system.skills]..sort((a, b) => s.pick(a['name']).compareTo(s.pick(b['name'])));
    return [
      SheetTitle(s.t('lvl.skillsTitle', {'n': '$_skillUps'})),
      if (_intTrained > 0) Text(s.t('lvl.skillsInt'), style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
      Text(s.t('lvl.pointsLeft', {'n': '${_skillUps - _skillPicks.length}'}),
          style: TextStyle(color: _skillUps == _skillPicks.length ? context.palette.inkMuted : context.palette.accent)),
      const SizedBox(height: 6),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final sk in skills)
          Builder(builder: (context) {
            final id = '${sk['id']}';
            final rank = c.skillRanks[id] ?? 0;
            final on = _skillPicks.contains(id);
            final canRaise = rank < cap;
            final after = (rank + 1).clamp(0, e.ranks.length - 1);
            return FilterChip(
              key: ValueKey('lvl-skill-$id'),
              label: Text('${s.pick(sk['name'])}: ${s.pick(e.ranks[rank].name)}${on ? ' → ${s.pick(e.ranks[after].name)}' : ''}',
                  style: const TextStyle(fontSize: 12)),
              selected: on,
              onSelected: !canRaise || (!on && _skillPicks.length >= _skillUps)
                  ? null
                  : (v) => setState(() => v ? _skillPicks.add(id) : _skillPicks.remove(id)),
            );
          }),
      ]),
    ];
  }

  List<Widget> _boostsStep(AppStrings s) {
    final boosts = _boosts!;
    return [
      SheetTitle(s.t('lvl.boostsPaizo', {'n': '${boosts.$1}'})),
      Text(s.t('lvl.pointsLeft', {'n': '${boosts.$1 - _spent}'}),
          style: TextStyle(color: boosts.$1 - _spent == 0 ? context.palette.inkMuted : context.palette.accent)),
      const SizedBox(height: 6),
      for (final a in e.system.attributes) _attrRow(a, boosts),
    ];
  }

  List<Widget> _spellsStep(AppStrings s) {
    final (_, _, maxLevel) = _spellPicks;
    final q = _spellQuery.toLowerCase();
    bool match(Map<String, dynamic> sp) =>
        q.isEmpty || '${originalText(sp['name'])} ${translatedText(sp['name']) ?? ''}'.toLowerCase().contains(q);
    final pool = _spellPool.where(match).toList()
      ..sort((a, b) => ((a['level'] as num?) ?? 0).compareTo((b['level'] as num?) ?? 0));
    final cantrips = pool.where(e.isCantrip).toList();
    final spells = pool.where((sp) => !e.isCantrip(sp) && ((sp['level'] as num?) ?? 1) <= maxLevel).toList();

    Widget group(String title, List<Map<String, dynamic>> list, Set<String> chosen, int max) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SheetTitle('$title (${chosen.length}/$max)'),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final sp in list)
                Tooltip(
                  message: s.pick(sp['description'] ?? ''),
                  waitDuration: const Duration(milliseconds: 500),
                  child: FilterChip(
                    label: Text(
                        '${s.pick(sp['name'])}${e.isCantrip(sp) ? '' : ' · ${(sp['level'] as num?) ?? 1}'}',
                        style: const TextStyle(fontSize: 12)),
                    selected: chosen.contains(sp['id']),
                    onSelected: (on) => setState(() {
                      if (on && chosen.length < max) chosen.add('${sp['id']}');
                      if (!on) chosen.remove(sp['id']);
                    }),
                  ),
                ),
            ]),
          ],
        );

    return [
      Text(s.t('lvl.spellsHint', {'n': '$maxLevel', 'kind': s.t('spell.rank')}),
          style: const TextStyle(fontSize: 13)),
      const SizedBox(height: 6),
      TextField(
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('wiz.spellSearch'), isDense: true),
        onChanged: (v) => setState(() => _spellQuery = v),
      ),
      if (_need(true) > 0) group(s.t('wiz.cantrips'), cantrips, _newCantrips, _need(true)),
      if (_need(false) > 0) group(s.t('lvl.newSpells'), spells, _newSpells, _need(false)),
    ];
  }

  Widget _featRow(String type, Map<String, dynamic>? chosen, ValueChanged<Map<String, dynamic>?> onPick) {
    final s = context.strings;
    return Card(
      child: ListTile(
        leading: Icon(Icons.stars, color: context.palette.accent),
        title: Text(chosen == null ? s.t('lvl.feat.$type') : s.featName(chosen)),
        subtitle: Text(
          chosen == null ? s.t('lvl.pickFeat') : '${s.t('lvl.feat.$type')} · ${s.pick(chosen['summary'] ?? '')}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 12),
        ),
        trailing: chosen == null
            ? const Icon(Icons.search)
            : IconButton(icon: const Icon(Icons.close), onPressed: () => onPick(null)),
        onTap: () async {
          final f = await showFeatPicker(context,
              engine: e, character: c, type: type, level: _newLevel, allowRestricted: widget.allowRestricted);
          if (f != null) onPick(f);
        },
      ),
    );
  }

  Widget _attrRow(Map<String, dynamic> a, (int, int) boosts) {
    final s = context.strings;
    final id = a['id'] as String;
    final delta = _ch.attributeDelta[id] ?? 0;
    final current = e.modifier(c, id);
    final canAdd = _spent < boosts.$1 && delta < boosts.$2;
    final partial = current >= ((_cfg['attributeBoosts']?['partialAbove'] as num?) ?? 4);
    return Row(children: [
      SizedBox(width: 140, child: Text(s.pick(a['name']))),
      IconButton(
        icon: const Icon(Icons.remove_circle_outline),
        onPressed: delta > 0 ? () => setState(() => _ch.attributeDelta[id] = delta - 1) : null,
      ),
      SizedBox(
        width: 90,
        child: Text(
          '${signed(current)}${delta > 0 ? ' → ${signed(current + (partial ? 0 : delta))}' : ''}',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w800, color: delta > 0 ? context.palette.accent : context.palette.ink),
        ),
      ),
      IconButton(
        icon: const Icon(Icons.add_circle_outline),
        onPressed: canAdd ? () => setState(() => _ch.attributeDelta[id] = delta + 1) : null,
      ),
      if (partial && delta > 0)
        Expanded(
          child: Text(s.t(c.partialBoosts.contains(id) ? 'lvl.partialDone' : 'lvl.partial'),
              style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
        ),
    ]);
  }
}

/// Aplica as escolhas depois de [RulesEngine.levelUp].
void applyLevelUpChoices(RulesEngine e, Character c, LevelUpChoices ch) {
  if (ch.subclassId != null) {
    e.ensureClassLevels(c);
    final entry = c.classLevels.where((x) => x['classId'] == (ch.classId ?? c.classId)).firstOrNull;
    entry?['subclassId'] = ch.subclassId;
  }
  final partialAbove = ((e.system.mapOf('levelUp')['attributeBoosts'] as Map?)?['partialAbove'] as num?) ?? 4;
  if (e.usesCatalogBuild && ch.attributeDelta.values.any((v) => v > 0)) {
    // Catálogos: quatro aumentos distintos, o parcial fica registrado no rascunho.
    e.applyLevelBoosts(c, c.level, [for (final x in ch.attributeDelta.entries) if (x.value > 0) x.key]);
  }
  for (final entry in e.usesCatalogBuild ? const <MapEntry<String, int>>[] : ch.attributeDelta.entries) {
    if (entry.value <= 0) continue;
    // Acima de +4 cada aumento vale meio (dois aumentos = +1).
    var v = c.scores[entry.key] ?? 0;
    for (var i = 0; i < entry.value; i++) {
      if (v >= partialAbove) {
        if (c.partialBoosts.remove(entry.key)) {
          v++;
        } else {
          c.partialBoosts.add(entry.key);
        }
      } else {
        v++;
      }
    }
    c.scores[entry.key] = v;
  }
  c.feats.addAll(ch.feats);
  for (final id in ch.skillIncreases) {
    c.skillRanks[id] = ((c.skillRanks[id] ?? 0) + 1).clamp(0, e.ranks.length - 1);
  }
  for (final id in ch.spells) {
    if (!c.spells.any((k) => k['id'] == id)) c.spells.add({'id': id, 'prepared': false});
  }
  // Concessões únicas dos talentos novos (perícias, itens).
  e.syncGrants(c);
}

/// Pop-up de busca de talentos. [type]: class, skill, general, ancestry ou any.
/// Talentos de ancestralidades estruturadas vêm dos dados delas, com os
/// pré-requisitos checados; incomum/raro só com [allowRestricted] (mestre)
/// ou com a liberação do mestre na ficha.
Future<Map<String, dynamic>?> showFeatPicker(BuildContext context,
    {required RulesEngine engine,
    required Character character,
    required String type,
    required int level,
    bool allowRestricted = true}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => _FeatPicker(engine: engine, character: character, type: type, level: level, allowRestricted: allowRestricted),
  );
}

class _FeatPicker extends StatefulWidget {
  const _FeatPicker(
      {required this.engine, required this.character, required this.type, required this.level, required this.allowRestricted});
  final RulesEngine engine;
  final Character character;
  final String type;
  final int level;
  final bool allowRestricted;

  @override
  State<_FeatPicker> createState() => _FeatPickerState();
}

class _FeatPickerState extends State<_FeatPicker> {
  List<Map<String, dynamic>>? _all;
  String _q = '';
  bool _anyType = false;

  /// Só os talentos que a ficha pode escolher agora (José, 31/12): esconde
  /// os de outra herança, os sem pré-requisito, os já escolhidos e os
  /// travados pelo mestre.
  bool _onlyAvailable = true;

  /// O talento aparece bloqueado (e com o motivo) para a ficha?
  bool _blocked(Map<String, dynamic> f, Set<Object?> taken, bool unlocked) {
    final e = widget.engine;
    final c = widget.character;
    if (taken.contains(f['id']) && f['repeatable'] != true) return true;
    if (e.isStructuredFeat(f) && !e.canTakeFeat(c, f, widget.level).ok) return true;
    if (!unlocked && e.restricted(f)) return true;
    return isArchetypeFeat(f) && _arch?.blockReason(c, f, className: originalText(e.classById(c.classId)?['name'])) != null;
  }

  /// Talentos de arquétipo no lugar do talento de classe (ou de perícia).
  bool _archetypes = false;
  ArchetypeIndex? _arch;
  bool get _archSlot => widget.type == 'class' || widget.type == 'skill';

  @override
  void initState() {
    super.initState();
    FeatCatalog.load(widget.engine.system.id).then((l) {
      if (!mounted) return;
      // Talentos estruturados (planilhas e catálogos) têm prioridade; a
      // lista geral não repete o mesmo ID.
      final e = widget.engine;
      // Catálogos: todos os talentos estruturados (ancestralidade, classe,
      // perícia, gerais) vêm primeiro; a lista geral não repete ID nem nome.
      final structured = [...e.ancestryFeatDefs, if (e.usesCatalogBuild) ...e.system.listOf('catalogFeats').where((f) => ((f['ancestryIds'] as List?) ?? const []).isEmpty && f['heritageIds'] == null)];
      final ids = {for (final f in structured) f['id']};
      final names = {for (final f in structured) originalText(f['name']).toLowerCase()};
      setState(() {
        _all = [...structured, ...l.where((f) => !ids.contains(f['id']) && !names.contains(originalText(f['name']).toLowerCase()))];
        _arch = ArchetypeIndex(l);
      });
    });
  }

  bool _matchesType(Map<String, dynamic> f) {
    final e = widget.engine;
    final c = widget.character;
    // Habilidades de classe/ancestralidade do catálogo não são talentos escolhíveis.
    if (const {'classfeature', 'ancestryfeature', 'bonus'}.contains(f['category'])) return false;
    // Arquétipos: lista própria, nos espaços de talento de classe e de perícia.
    if (_archetypes) {
      return isArchetypeFeat(f) && (widget.type == 'class' || ((f['traits'] as List?) ?? const []).any((t) => '$t'.toLowerCase() == 'skill'));
    }
    // Dedicação e talentos de arquétipo só no espaço de talento de classe
    // (ou de perícia), pela chave de arquétipos (José, 31/12): nunca no de
    // ancestralidade nem em "todos os tipos".
    if (isArchetypeFeat(f) && widget.type != 'any') return false;
    // Talento de outra ancestralidade estruturada: só com "todos os tipos".
    if (f['ancestryId'] != null && !e.featFitsAncestry(c, f)) return _anyType;
    if (_anyType || widget.type == 'any') return true;
    // Catálogos: talento de classe/ancestralidade só dos registros estruturados.
    if (e.usesCatalogBuild && (widget.type == 'class' || widget.type == 'ancestry') && !e.isStructuredFeat(f)) return false;
    // Catálogo: a categoria e as classes vêm do próprio registro.
    if (f['catalog'] == true && f['category'] != null) {
      final cat = '${f['category']}';
      if (widget.type == 'class') {
        final ids = (f['classIds'] as List?) ?? const [];
        return cat == 'class' && (ids.isEmpty || e.classEntries(c).any((x) => ids.contains(x['classId'])) || ids.contains(c.classId));
      }
      // Um talento pode valer em mais de uma categoria (perícia e geral) sem
      // virar duas entradas; sem a lista, talento de perícia com o traço
      // General também serve no espaço de talento geral.
      final traits = ((f['traits'] as List?) ?? const []).map((t) => '$t');
      final cats = (f['categories'] as List?) ?? [cat, if (cat == 'skill' && traits.contains('General')) 'general'];
      return cats.contains(widget.type);
    }
    final traits = ((f['traits'] as List?) ?? const []).map((t) => '$t').toList();
    switch (widget.type) {
      case 'class':
        final names = e.classEntries(c).map((x) => originalText(e.classById(x['classId'])?['name']));
        return traits.any(names.contains) || traits.contains('Archetype');
      case 'skill':
        return traits.contains('Skill');
      case 'general':
        return traits.contains('General');
      case 'ancestry':
        if (f['ancestryId'] != null) return true;
        final anc = originalText(e.ancestries.where((a) => a['id'] == c.ancestryId).firstOrNull?['name']);
        return anc.isNotEmpty ? traits.contains(anc) : ((f['groups'] as List?) ?? const []).contains('Ancestry');
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final all = _all;
    final e = widget.engine;
    final c = widget.character;
    final taken = e.ownedFeatIds(c);
    final unlocked = widget.allowRestricted || (c.choices['gm:rarity']?.contains('open') ?? false);
    final q = _q.toLowerCase();
    final list = all == null
        ? const <Map<String, dynamic>>[]
        : all
            .where((f) =>
                ((f['level'] as num?) ?? 1) <= widget.level &&
                _matchesType(f) &&
                (!_onlyAvailable || !_blocked(f, taken, unlocked)) &&
                (q.isEmpty ||
                    originalText(f['name']).toLowerCase().contains(q) ||
                    s.featName(f).toLowerCase().contains(q) ||
                    ((f['traits'] as List?) ?? const []).any((t) => '$t'.toLowerCase().contains(q))))
            .toList();
    return AlertDialog(
      title: Text(s.t('lvl.featPickerTitle', {'type': s.t('lvl.feat.${widget.type}')})),
      content: SizedBox(
        width: 640,
        height: 560,
        child: Column(children: [
          TextField(
            autofocus: true,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('lvl.searchFeat'), isDense: true),
            onChanged: (v) => setState(() => _q = v),
          ),
          // Filtros numa linha de chips (José, 31/12): cabem em janela baixa;
          // as explicações ficam nas dicas.
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 2),
            // Uma linha só (rola para o lado se não couber).
            child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(spacing: 6, children: [
              Tooltip(
                message: s.t('lvl.onlyAvailableHint'),
                child: FilterChip(
                  key: const ValueKey('lvl-only-available'),
                  visualDensity: VisualDensity.compact,
                  label: Text(s.t('lvl.onlyAvailable'), style: const TextStyle(fontSize: 12)),
                  selected: _onlyAvailable,
                  onSelected: (v) => setState(() => _onlyAvailable = v),
                ),
              ),
              if (_archSlot && (_arch?.dedications.isNotEmpty ?? false))
                Tooltip(
                  message: s.t(widget.type == 'skill' ? 'arch.showSkillHint' : 'arch.showHint'),
                  child: FilterChip(
                    key: const ValueKey('lvl-archetypes'),
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(Icons.call_split, size: 16, color: context.palette.accent),
                    label: Text(s.t('arch.show'), style: const TextStyle(fontSize: 12)),
                    selected: _archetypes,
                    onSelected: (v) => setState(() {
                      _archetypes = v;
                      if (v) _anyType = false;
                    }),
                  ),
                ),
              if (widget.type != 'any' && !_archetypes)
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(s.t('lvl.allTypes'), style: const TextStyle(fontSize: 12)),
                  selected: _anyType,
                  onSelected: (v) => setState(() => _anyType = v),
                ),
            ])),
          ),
          Expanded(
            child: all == null
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) {
                      final f = list[i];
                      final structured = e.isStructuredFeat(f);
                      // Talento padronizado: parâmetros da ancestralidade da ficha.
                      final params = (f['standardParams'] as Map?)?[e.ancestryOf(c)?['id']];
                      final has = taken.contains(f['id']) && f['repeatable'] != true;
                      final check = structured ? e.canTakeFeat(c, f, widget.level) : const PrereqResult(true);
                      final locked = !unlocked && e.restricted(f);
                      final archDed = isArchetypeFeat(f) ? _arch?.dedicationOf(f) : null;
                      final archBlock = isArchetypeFeat(f)
                          ? _arch?.blockReason(c, f, className: originalText(e.classById(c.classId)?['name']))
                          : null;
                      final blocked = has || !check.ok || locked || archBlock != null;
                      final reason = locked
                          ? s.t('anc.rareLocked')
                          : archBlock != null
                              ? s.t(archBlock, {'name': archDed == null ? '' : s.featName(_arch!.dedications[archDed]!)})
                          : check.outOfScope
                              ? s.t('anc.outOfScope')
                              : !check.ok && !has
                                  ? s.t('anc.prereqFail')
                                  : check.needsGm
                                      ? s.t('anc.needsGm')
                                      : null;
                      return Card(
                        child: ListTile(
                          enabled: !blocked,
                          title: Row(children: [
                            Flexible(child: Text(s.featName(f))),
                            const SizedBox(width: 8),
                            CostIcons(f['actions'], fallback: false),
                          ]),
                          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(
                              '${s.t('lvl.featLevel', {'n': '${f['level']}'})} · ${((f['traits'] as List?) ?? const []).join(', ')}',
                              style: TextStyle(fontSize: 11, color: context.palette.accent),
                            ),
                            if (structured)
                              AncestryRecordInfo(record: f, padding: EdgeInsets.zero)
                            else if ('${f['prereq'] ?? ''}'.isNotEmpty)
                              Text('${s.t('lvl.prereq')}: ${f['prereq']}', style: const TextStyle(fontSize: 11)),
                            if (archDed != null && _arch!.dedications[archDed] != null)
                              Text(s.t('arch.of', {'name': s.featName(_arch!.dedications[archDed]!)}),
                                  style: TextStyle(fontSize: 11, color: context.palette.accent)),
                            if (params != null)
                              Text('${s.t('lvl.params')}: ${s.pick(params)}', style: TextStyle(fontSize: 11, color: context.palette.accent)),
                            if (reason != null)
                              Text(reason, style: TextStyle(fontSize: 11, color: context.palette.danger)),
                            Text(s.pick(f['summary'] ?? ''), style: const TextStyle(fontSize: 12)),
                          ]),
                          trailing: has
                              ? Icon(Icons.check, color: context.palette.inkMuted)
                              : locked
                                  ? Icon(Icons.lock_outline, color: context.palette.inkMuted)
                                  : null,
                          onTap: blocked ? null : () => Navigator.pop(context, {
                                'id': f['id'],
                                if (f['foundryUuid'] != null) 'foundryUuid': f['foundryUuid'],
                                'name': f['name'],
                                if (f['namePt'] != null) 'namePt': f['namePt'],
                                'summary': f['summary'],
                                if (f['text'] != null && f['foundryUuid'] != null) 'text': f['text'],
                                if (f['prereq'] != null && f['foundryUuid'] != null) 'prereq': f['prereq'],
                                'params': ?params,
                                'traits': f['traits'],
                                'archetype': ?archDed,
                                if (archDed != null && f['prereq'] != null) 'prereq': f['prereq'],
                                if ('${f['actions'] ?? ''}'.isNotEmpty) 'actions': f['actions'],
                              }),
                        ),
                      );
                    },
                  ),
          ),
        ]),
      ),
      actions: [
        TextButton.icon(
          icon: const Icon(Icons.edit_note),
          label: Text(s.t('lvl.customFeat')),
          onPressed: () async {
            final name = TextEditingController();
            final desc = TextEditingController();
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(scrollable: true,
                title: Text(s.t('lvl.customFeat')),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: s.t('inv.name'))),
                  TextField(controller: desc, minLines: 2, maxLines: 5, decoration: InputDecoration(labelText: s.t('planet.description'))),
                ]),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.save'))),
                ],
              ),
            );
            if (ok == true && name.text.trim().isNotEmpty && context.mounted) {
              Navigator.pop(context, {'name': name.text.trim(), 'summary': desc.text.trim(), 'custom': true});
            }
          },
        ),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
      ],
    );
  }
}
