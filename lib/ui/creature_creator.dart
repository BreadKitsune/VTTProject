import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../games/bestiary.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';

/// Funções de criatura (guia de criação de criaturas): cada uma puxa algumas
/// estatísticas para cima e outras para baixo.
const creatureRoles = ['brute', 'magical_striker', 'skill_paragon', 'skirmisher', 'sniper', 'soldier', 'spellcaster'];

/// Tabelas de referência por nível (-1 a 24) do guia de José (Paizo):
/// atributos [extremo, alto, moderado, baixo], Percepção e perícias.
const _attrTable = <int, List<int>>{
  -1: [3, 3, 2, 0], 0: [3, 3, 2, 0], 1: [5, 4, 3, 1], 2: [5, 4, 3, 1], 3: [5, 4, 3, 1], 4: [6, 5, 3, 2], 5: [6, 5, 4, 2],
  6: [7, 5, 4, 2], 7: [7, 6, 4, 2], 8: [7, 6, 4, 3], 9: [7, 6, 4, 3], 10: [8, 7, 5, 3], 11: [8, 7, 5, 3], 12: [8, 7, 5, 4],
  13: [9, 8, 5, 4], 14: [9, 8, 5, 4], 15: [9, 8, 6, 4], 16: [10, 9, 6, 5], 17: [10, 9, 6, 5], 18: [10, 9, 6, 5],
  19: [11, 10, 6, 5], 20: [11, 10, 7, 6], 21: [11, 10, 7, 6], 22: [12, 10, 8, 6], 23: [12, 10, 8, 6], 24: [13, 12, 9, 7],
};
const _percTable = <int, List<int>>{
  -1: [9, 8, 5, 2, 0], 0: [10, 9, 6, 3, 1], 1: [11, 10, 7, 4, 2], 2: [12, 11, 8, 5, 3], 3: [14, 12, 9, 6, 4],
  4: [15, 14, 11, 8, 6], 5: [17, 15, 12, 9, 7], 6: [18, 17, 14, 11, 8], 7: [20, 18, 15, 12, 10], 8: [21, 19, 16, 13, 11],
  9: [23, 21, 18, 15, 12], 10: [24, 22, 19, 16, 14], 11: [26, 24, 21, 18, 15], 12: [27, 25, 22, 19, 16],
  13: [29, 26, 23, 20, 18], 14: [30, 28, 25, 22, 19], 15: [32, 29, 26, 23, 20], 16: [33, 30, 28, 25, 22],
  17: [35, 32, 29, 26, 23], 18: [36, 33, 30, 27, 24], 19: [38, 35, 32, 29, 26], 20: [39, 36, 33, 30, 27],
  21: [41, 38, 35, 32, 28], 22: [43, 39, 36, 33, 30], 23: [44, 40, 37, 34, 31], 24: [46, 42, 38, 36, 32],
};
const _skillTable = <int, List<int>>{
  -1: [8, 5, 4, 1], 0: [9, 6, 5, 2], 1: [10, 7, 6, 3], 2: [11, 8, 7, 4], 3: [13, 10, 9, 5], 4: [15, 12, 10, 7],
  5: [16, 13, 12, 8], 6: [18, 15, 13, 9], 7: [20, 17, 15, 11], 8: [21, 18, 16, 12], 9: [23, 20, 18, 13],
  10: [25, 22, 19, 15], 11: [26, 23, 21, 16], 12: [28, 25, 22, 17], 13: [30, 27, 24, 19], 14: [31, 28, 25, 20],
  15: [33, 30, 27, 21], 16: [35, 32, 28, 23], 17: [36, 33, 30, 24], 18: [38, 35, 31, 25], 19: [40, 37, 33, 27],
  20: [41, 38, 34, 28], 21: [43, 40, 36, 29], 22: [45, 42, 37, 31], 23: [46, 43, 38, 32], 24: [48, 45, 40, 33],
};

/// Gera uma criatura pelo método "de cima para baixo": escolhe o nível e a
/// função e usa os valores de referência daquele nível. CA, PV, salvamentos,
/// ataque e dano vêm do compêndio (mediana e percentis das criaturas
/// publicadas do mesmo nível). Tudo fica editável depois.
Map<String, dynamic> buildCreature({
  required Bestiary bestiary,
  required String name,
  required num level,
  required String role,
  required bool npc,
}) {
  final paizo = bestiary.paizo;
  final peers = bestiary.creatures.where((c) => ((c['level'] as num?) ?? 0) == level).toList();
  final pool = peers.length >= 3
      ? peers
      : (bestiary.creatures.toList()
        ..sort((a, b) => (((a['level'] as num?) ?? 0) - level).abs().compareTo((((b['level'] as num?) ?? 0) - level).abs())))
          .take(12)
          .toList();

  int pct(Iterable<num> values, double p) {
    final l = values.toList()..sort();
    if (l.isEmpty) return 0;
    return l[((l.length - 1) * p).round()].round();
  }

  // Quanto cada estatística sobe ou desce na função: 0.9 extremo, 0.75 alto, 0.5 moderado, 0.25 baixo.
  double tier(String stat) {
    const hi = 0.75, mid = 0.5, lo = 0.25, ex = 0.9;
    return switch ((role, stat)) {
      ('brute', 'hp') => hi,
      ('brute', 'ac') => lo,
      ('brute', 'attack') => hi,
      ('brute', 'fortitude') => hi,
      ('brute', 'reflex' || 'will' || 'perception') => lo,
      ('soldier', 'ac') => ex,
      ('soldier', 'attack' || 'fortitude') => hi,
      ('sniper', 'perception' || 'attack' || 'reflex') => hi,
      ('sniper', 'fortitude' || 'hp') => lo,
      ('skirmisher', 'reflex') => hi,
      ('skirmisher', 'fortitude') => lo,
      ('spellcaster', 'will') => hi,
      ('spellcaster', 'fortitude' || 'hp' || 'attack') => lo,
      ('skill_paragon', 'reflex' || 'will') => hi,
      ('skill_paragon', 'fortitude') => lo,
      ('magical_striker', 'attack') => hi,
      _ => mid,
    };
  }

  final strikesPool = [for (final c in pool) ...((c['strikes'] as List?) ?? const []).whereType<Map>()];
  final attack = pct(strikesPool.map((s) => (s['bonus'] as num?) ?? 0), tier('attack'));
  final model = strikesPool.isEmpty
      ? null
      : (strikesPool.toList()
            ..sort((a, b) => (((a['bonus'] as num?) ?? 0) - attack).abs().compareTo((((b['bonus'] as num?) ?? 0) - attack).abs())))
          .first;

  final lvl = level.round().clamp(-1, 24);
  Map<String, int> attrs;
  if (paizo) {
    final t = _attrTable[lvl]!;
    final (str, dex, con, intl, wis, cha) = switch (role) {
      'brute' => (t[0], t[3], t[1], t[3], t[3], t[3]),
      'soldier' => (t[1], t[2], t[1], t[3], t[2], t[3]),
      'sniper' => (t[3], t[1], t[2], t[2], t[1], t[3]),
      'skirmisher' => (t[2], t[1], t[2], t[2], t[2], t[3]),
      'spellcaster' => (t[3], t[2], t[3], t[1], t[2], t[1]),
      'skill_paragon' => (t[2], t[1], t[3], t[1], t[2], t[1]),
      _ => (t[1], t[2], t[2], t[2], t[2], t[2]),
    };
    attrs = {'str': str, 'dex': dex, 'con': con, 'int': intl, 'wis': wis, 'cha': cha};
  } else {
    final base = pct(pool.map((c) => ((c['attrs'] as Map?)?['str'] as num?) ?? 0), 0.5);
    attrs = {for (final a in ['str', 'dex', 'con', 'int', 'wis', 'cha']) a: base};
  }

  int perception;
  Map<String, int> skills;
  if (paizo) {
    final p = _percTable[lvl]!;
    perception = role == 'sniper' ? p[1] : (role == 'brute' ? p[3] : p[2]);
    final sk = _skillTable[lvl]!;
    skills = switch (role) {
      'brute' || 'soldier' => {'athletics': sk[1]},
      'sniper' => {'stealth': sk[1], 'survival': sk[2]},
      'skirmisher' => {'acrobatics': sk[1], 'athletics': sk[2]},
      'spellcaster' => {'arcana': sk[1], 'occultism': sk[2]},
      'skill_paragon' => {'deception': sk[0], 'stealth': sk[1], 'thievery': sk[1]},
      _ => {'athletics': sk[2], 'arcana': sk[2]},
    };
  } else {
    perception = pct(pool.map((c) => (c['perception'] as num?) ?? 10), role == 'sniper' ? 0.75 : 0.5);
    skills = {};
  }

  int save(String id) => pct(pool.map((c) => ((c['saves'] as Map?)?[id] as num?) ?? 0), tier(id));
  return {
    'id': 'custom_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
    'name': {'en': name, 'pt': name},
    'level': level,
    if (!paizo) 'cr': level,
    'size': 'Medium',
    'traits': [if (npc) 'Humanoid'],
    'rarity': 'unique',
    'role': role,
    'npc': npc,
    'custom': true,
    'hp': max(1, pct(pool.map((c) => (c['hp'] as num?) ?? 1), tier('hp'))),
    'ac': pct(pool.map((c) => (c['ac'] as num?) ?? 10), tier('ac')),
    'perception': perception,
    'saves': paizo ? {'fortitude': save('fortitude'), 'reflex': save('reflex'), 'will': save('will')} : <String, int>{},
    'attrs': attrs,
    'speed': paizo ? '25 feet' : 'walk 30 ft.',
    'speedFt': paizo ? 25 : 30,
    'skills': skills,
    'senses': '',
    'languages': npc ? 'Common' : '',
    'immunities': <String>[],
    'resistances': <String, dynamic>{},
    'weaknesses': <String, dynamic>{},
    'strikes': [
      {
        'name': role == 'sniper' ? 'ranged attack' : 'strike',
        'kind': role == 'sniper' ? 'ranged' : 'melee',
        'bonus': attack,
        'damage': model == null ? '1d6' : '${model['damage']}',
      },
    ],
    'abilities': <Map<String, dynamic>>[],
    'source': npc ? 'NPC' : 'Custom',
  };
}

/// Editor de criatura/NPC: gera pelos valores de referência e permite ajustar tudo.
Future<Map<String, dynamic>?> showCreatureEditor(BuildContext context,
    {required Bestiary bestiary, required bool npc, Map<String, dynamic>? initial}) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CreatureEditor(bestiary: bestiary, npc: npc, initial: initial),
  );
}

class _CreatureEditor extends StatefulWidget {
  const _CreatureEditor({required this.bestiary, required this.npc, this.initial});
  final Bestiary bestiary;
  final bool npc;
  final Map<String, dynamic>? initial;

  @override
  State<_CreatureEditor> createState() => _CreatureEditorState();
}

class _CreatureEditorState extends State<_CreatureEditor> {
  late Map<String, dynamic> _c;
  late String _role = '${widget.initial?['role'] ?? (widget.npc ? 'skill_paragon' : 'brute')}';
  late num _level = (widget.initial?['level'] as num?) ?? 1;
  late final _name = TextEditingController(text: widget.initial == null ? '' : Bestiary.nameOf(widget.initial!));
  int _rev = 0;

  bool get paizo => widget.bestiary.paizo;

  @override
  void initState() {
    super.initState();
    _c = widget.initial == null ? _generate() : Map<String, dynamic>.from(widget.initial!);
  }

  Map<String, dynamic> _generate() => buildCreature(
        bestiary: widget.bestiary,
        name: _name.text.trim().isEmpty ? '?' : _name.text.trim(),
        level: _level,
        role: _role,
        npc: widget.npc,
      );

  void _regen() => setState(() {
        final keep = {'id': _c['id'], 'abilities': _c['abilities'], 'traits': _c['traits'], 'notes': _c['notes']};
        _c = {..._generate(), ...keep};
        _rev++;
      });

  Widget _num(String label, num? value, ValueChanged<int> on, {double width = 90}) => SizedBox(
        width: width,
        child: TextFormField(
          key: ValueKey('$label-$_rev'),
          initialValue: '${value ?? 0}',
          keyboardType: const TextInputType.numberWithOptions(signed: true),
          decoration: InputDecoration(labelText: label, isDense: true),
          onChanged: (v) => on(int.tryParse(v) ?? 0),
        ),
      );

  Widget _text(String label, String key, {int lines = 1}) => TextFormField(
        key: ValueKey('$key-$_rev'),
        initialValue: '${_c[key] ?? ''}',
        minLines: lines,
        maxLines: lines == 1 ? 1 : 6,
        decoration: InputDecoration(labelText: label, isDense: true),
        onChanged: (v) => _c[key] = v,
      );

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final saves = Map<String, dynamic>.from((_c['saves'] as Map?) ?? const {});
    final attrs = Map<String, dynamic>.from((_c['attrs'] as Map?) ?? const {});
    final strikes = ((_c['strikes'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    final abilities = ((_c['abilities'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    _c['strikes'] = strikes;
    _c['abilities'] = abilities;
    _c['saves'] = saves;
    _c['attrs'] = attrs;

    return AlertDialog(
      title: Text(s.t(widget.npc ? 'cc.npcTitle' : 'cc.title')),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: s.t('inv.name')),
              onChanged: (v) => _c['name'] = {'en': v, 'pt': v},
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 10, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.end, children: [
              _num(paizo ? s.t('bestiary.level') : s.t('bestiary.cr'), _level, (v) => _level = v),
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  initialValue: _role,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.t('cc.role'), isDense: true),
                  items: [for (final r in creatureRoles) DropdownMenuItem(value: r, child: Text(s.t('cc.role.$r')))],
                  onChanged: (v) => setState(() => _role = v!),
                ),
              ),
              FilledButton.tonalIcon(
                onPressed: _regen,
                icon: const Icon(Icons.auto_fix_high),
                label: Text(s.t('cc.generate')),
              ),
            ]),
            const SizedBox(height: 4),
            Text(s.t('cc.role.${_role}Hint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
            SectionTitle(s.t('cc.defenses')),
            Wrap(spacing: 10, runSpacing: 10, children: [
              _num(s.t('bestiary.hpShort'), _c['hp'] as num?, (v) => _c['hp'] = v),
              _num(s.t('bestiary.acShort'), _c['ac'] as num?, (v) => _c['ac'] = v),
              _num(s.t('bestiary.perception'), _c['perception'] as num?, (v) => _c['perception'] = v, width: 110),
              if (paizo)
                for (final k in ['fortitude', 'reflex', 'will'])
                  _num(s.t('bestiary.save.$k'), saves[k] as num?, (v) => saves[k] = v),
            ]),
            SectionTitle(s.t('cc.attributes')),
            Wrap(spacing: 10, runSpacing: 10, children: [
              for (final k in ['str', 'dex', 'con', 'int', 'wis', 'cha'])
                _num(k.toUpperCase(), attrs[k] as num?, (v) => attrs[k] = v, width: 70),
            ]),
            const SizedBox(height: 8),
            _text(s.t('bestiary.speed'), 'speed'),
            _text(s.t('bestiary.languages'), 'languages'),
            _text(s.t('bestiary.perception'), 'senses'),
            SectionTitle(s.t('cc.strikes')),
            for (final st in strikes)
              Row(children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('sn-${strikes.indexOf(st)}-$_rev'),
                    initialValue: '${st['name'] ?? ''}',
                    decoration: InputDecoration(labelText: s.t('inv.name'), isDense: true),
                    onChanged: (v) => st['name'] = v,
                  ),
                ),
                const SizedBox(width: 8),
                _num(s.t('cc.bonus'), st['bonus'] as num?, (v) => st['bonus'] = v, width: 70),
                const SizedBox(width: 8),
                SizedBox(
                  width: 150,
                  child: TextFormField(
                    key: ValueKey('sd-${strikes.indexOf(st)}-$_rev'),
                    initialValue: '${st['damage'] ?? ''}',
                    decoration: InputDecoration(labelText: s.t('itemc.damage'), isDense: true),
                    onChanged: (v) => st['damage'] = v,
                  ),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => strikes.remove(st))),
              ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => strikes.add({'name': '', 'kind': 'melee', 'bonus': _c['strikes'] is List && strikes.isNotEmpty ? strikes.first['bonus'] : 0, 'damage': '1d6'})),
                icon: const Icon(Icons.add),
                label: Text(s.t('cc.addStrike')),
              ),
            ),
            SectionTitle(s.t('bestiary.abilities')),
            for (final a in abilities)
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(
                  child: Column(children: [
                    TextFormField(
                      key: ValueKey('an-${abilities.indexOf(a)}-$_rev'),
                      initialValue: '${a['name'] ?? ''}',
                      decoration: InputDecoration(labelText: s.t('inv.name'), isDense: true),
                      onChanged: (v) => a['name'] = v,
                    ),
                    TextFormField(
                      key: ValueKey('at-${abilities.indexOf(a)}-$_rev'),
                      initialValue: '${a['text'] ?? ''}',
                      minLines: 1,
                      maxLines: 4,
                      decoration: InputDecoration(labelText: s.t('item.actionEffect'), isDense: true),
                      onChanged: (v) => a['text'] = v,
                    ),
                  ]),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => abilities.remove(a))),
              ]),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => abilities.add({'name': '', 'text': ''})),
                icon: const Icon(Icons.add),
                label: Text(s.t('cc.addAbility')),
              ),
            ),
            _text(s.t('inv.notes'), 'notes', lines: 3),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(
          onPressed: () {
            if (_name.text.trim().isEmpty) return;
            _c['name'] = {'en': _name.text.trim(), 'pt': _name.text.trim()};
            _c['level'] = _level;
            if (!paizo) _c['cr'] = _level;
            _c['role'] = _role;
            _c['npc'] = widget.npc;
            _c['custom'] = true;
            Navigator.pop(context, _c);
          },
          child: Text(s.t('common.save')),
        ),
      ],
    );
  }
}
