import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../combat/ability_logic.dart' show creatureTypes, creatureTypeOf;
import '../combat/movement_modes.dart' show moveModes, parseSpeeds;
import '../combat/npc_spells.dart';
import '../core/image_store.dart';
import '../core/json_util.dart';
import '../core/l10n.dart';
import '../games/bestiary.dart';
import '../games/translations.dart' show originalText;
import '../rules/creature_art.dart';
import '../rules/creature_traits.dart' show creatureTraits, creatureTraitsIn;
import '../rules/rules_engine.dart';
import 'bestiary_panel.dart' show creatureAbilityText;
import 'creature_creator.dart';
import 'items/item_compendium.dart' show pickCatalogItem;
import 'items/item_editor.dart' show CampaignItems, itemIcon;
import 'npc_abilities_ui.dart';
import 'theme.dart';
import 'widgets/damage_icons.dart';

/// Criação de NPC em etapas (José, 24/12): rápida (perguntas, com o nível)
/// ou completa; ações próprias (golpes e ações especiais em área ou com
/// salvaguarda); habilidades especiais com lógica (perguntas e "completar
/// automaticamente") e de roleplay; magias balanceadas pelo nível; itens; no
/// fim nome, grupo, token, imagem por extenso e roleplay (História,
/// Descrição Física e Função), só para o mestre.
/// [custom] = criaturas e NPCs da mesa (grupos e habilidades reaproveitadas).
Future<Map<String, dynamic>?> showNpcWizard(BuildContext context,
        {required Bestiary bestiary,
        required RulesEngine engine,
        required bool npc,
        int partyLevel = 1,
        Map<String, dynamic>? initial,
        List<Map<String, dynamic>> custom = const []}) =>
    showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => NpcWizardDialog(bestiary: bestiary, engine: engine, npc: npc, partyLevel: partyLevel, initial: initial, custom: custom),
    );

/// Tamanhos de criatura (PF2e e SF2e).
const creatureSizes = ['Tiny', 'Small', 'Medium', 'Large', 'Huge', 'Gargantuan'];

/// Modos de movimento da criatura customizada, na ordem da tela.
const creatureMoveKinds = ['walk', ...moveModes];

/// Deslocamentos (pés por modo) → texto do bestiário ("25 feet, fly 30
/// feet, swim 20 feet"), que o mapa e a hotbar já leem.
String speedText(Map<String, int> speeds) => [
      if (speeds['walk'] case final w?) '$w feet',
      for (final m in moveModes)
        if (speeds[m] case final ft?) '$m $ft feet',
    ].join(', ');

/// Deslocamentos de uma criatura em pés por modo (andar incluído).
Map<String, int> creatureSpeeds(Map? c) {
  final text = '${c?['speed'] ?? ''}';
  final out = {for (final e in parseSpeeds(text).entries) if (e.value > 0) e.key: e.value};
  final ft = c?['speedFt'];
  if (!out.containsKey('walk') && ft is num && ft > 0) out['walk'] = ft.toInt();
  if (out.isEmpty) out['walk'] = 25;
  return out;
}

/// Grupos de NPCs já usados na mesa (ex.: "Bandidos da Babilônia").
List<String> npcGroups(Iterable<Map> creatures) =>
    ({for (final c in creatures) if ('${c['group'] ?? ''}'.trim().isNotEmpty) '${c['group']}'.trim()}.toList()..sort());

/// Ameaça do NPC para o grupo pela diferença de nível.
String threatOf(int level, int partyLevel) => switch (level - partyLevel) {
      <= -3 => 'trivial',
      -2 || -1 => 'low',
      0 => 'moderate',
      1 || 2 => 'severe',
      _ => 'extreme',
    };

/// Respostas da criação rápida → criatura pronta (números pelas tabelas).
Map<String, dynamic> quickNpc({
  required Bestiary bestiary,
  required String name,
  required bool npc,
  required int partyLevel,
  required String role,
  int power = 0,
  int? level,
  required String toughness,
  required String move,
  required String size,
  Map<String, int>? speeds,
}) {
  // Nível escolhido na pergunta (ou o do grupo + a força, nas versões antigas).
  level = (level ?? partyLevel + power).clamp(-1, 24);
  final c = buildCreature(bestiary: bestiary, name: name, level: level, role: role, npc: npc);
  final hp = (c['hp'] as num).toInt();
  final saves = Map<String, dynamic>.from(c['saves'] as Map);
  switch (toughness) {
    case 'frail':
      c['hp'] = max(1, (hp * 0.75).round());
      c['ac'] = (c['ac'] as num) - 1;
      saves['fortitude'] = (saves['fortitude'] as num) - 2;
    case 'tough':
      c['hp'] = (hp * 1.25).round();
      c['ac'] = (c['ac'] as num) + 1;
      saves['fortitude'] = (saves['fortitude'] as num) + 2;
  }
  c['saves'] = saves;
  final ft = switch (move) { 'slow' => 15, 'fast' => 35, _ => 25 };
  c['speedFt'] = ft;
  c['speed'] = move == 'fly' ? '25 feet, fly 30 feet' : '$ft feet';
  if (speeds != null && speeds.isNotEmpty) {
    c['speed'] = speedText(speeds);
    c['speedFt'] = speeds['walk'] ?? 0;
  }
  c['size'] = size;
  c['quick'] = {'role': role, 'power': level - partyLevel, 'level': level, 'toughness': toughness, 'move': move};
  return c;
}

class NpcWizardDialog extends StatefulWidget {
  const NpcWizardDialog(
      {super.key, required this.bestiary, required this.engine, required this.npc, this.partyLevel = 1, this.initial, this.custom = const []});
  final Bestiary bestiary;
  final RulesEngine engine;
  final bool npc;
  final int partyLevel;
  final Map<String, dynamic>? initial;
  final List<Map<String, dynamic>> custom;

  @override
  State<NpcWizardDialog> createState() => _NpcWizardDialogState();
}

class _NpcWizardDialogState extends State<NpcWizardDialog> {
  late Map<String, dynamic> c = widget.initial == null ? <String, dynamic>{} : Map<String, dynamic>.from(widget.initial!);
  late bool quick = widget.initial == null;

  /// NPC (pessoa) ou criatura: os dois são "Customizado"; muda só o papel
  /// sugerido e o traço humanoide. Dá para trocar no primeiro passo.
  late bool npc = (widget.initial?['npc'] as bool?) ?? widget.npc;

  /// Tipo da criatura (José, 25/12: não há mais "NPC" e "criatura"
  /// separados; tudo é criatura, com o tipo escolhido no início). Humanoide
  /// segue as regras do antigo NPC (atitude neutra, papel de perito).
  late String ctype = creatureTypeOf(widget.initial) ?? (npc ? 'humanoid' : 'beast');

  /// Humanoide: ancestralidade jogável opcional (null = humanoide genérico).
  late String? ancestry = widget.initial?['ancestry'] as String?;

  Map<String, dynamic>? get _ancestryDef =>
      ancestry == null ? null : widget.engine.ancestries.where((a) => a['id'] == ancestry).firstOrNull;

  /// Nome em inglês da ancestralidade (vira traço, como nas criaturas do livro).
  String? _ancestryTrait(Map? a) => a == null ? null : (a['name'] is Map ? '${(a['name'] as Map)['en'] ?? ''}' : '${a['name']}');

  /// "Humanoide (Elfo)" / "Aberração".
  String _typeLabel(AppStrings s) =>
      '${s.t('ctype.$ctype')}${ctype == 'humanoid' && _ancestryDef != null ? ' (${s.pick(_ancestryDef!['name'])})' : ''}';
  late String name = widget.initial == null ? '' : Bestiary.nameOf(widget.initial!);
  int step = 0;

  // Criação rápida.
  late String role = '${(c['quick'] as Map?)?['role'] ?? c['role'] ?? (npc ? 'skill_paragon' : 'brute')}';
  late String toughness = '${(c['quick'] as Map?)?['toughness'] ?? 'normal'}';
  late String move = '${(c['quick'] as Map?)?['move'] ?? 'normal'}';
  late String size = creatureSizes.contains(c['size']) ? '${c['size']}' : 'Medium';

  /// Deslocamento por modo em pés (José, 27/12: uma criatura pode andar,
  /// voar, nadar, escalar e cavar ao mesmo tempo).
  late final Map<String, int> speeds = widget.initial == null ? {'walk': 25} : creatureSpeeds(widget.initial);
  late int level = (c['level'] as num?)?.toInt() ?? widget.partyLevel;

  /// Sentidos escolhidos (José, 28/12), pelo id do catálogo de traços.
  late final Set<String> senses = {
    for (final m in creatureTraitsIn('${widget.initial?['senses'] ?? ''}', kind: 'sense'))
      if (m.trait != null) m.trait!.id,
  };

  /// Defesas por tipo de dano ou condição: -1 fraqueza, 1 resistência,
  /// 2 imunidade (o "−" desce o grau, o "+" sobe). [defValue] = o número da
  /// fraqueza/resistência.
  late final Map<String, int> defGrade = {
    for (final k in _keysOf(widget.initial?['weaknesses'])) k: -1,
    for (final k in _keysOf(widget.initial?['resistances'])) k: 1,
    for (final k in _keysOf(widget.initial?['immunities'])) k: 2,
  };
  late final Map<String, int> defValue = {
    for (final key in const ['weaknesses', 'resistances'])
      if (widget.initial?[key] case final Map m)
        for (final e in m.entries)
          if (e.value is num) '${e.key}'.toLowerCase(): (e.value as num).toInt(),
  };

  static Iterable<String> _keysOf(Object? v) =>
      (v is Map ? v.keys : (v is List ? v : const [])).map((e) => '$e'.toLowerCase().replaceAll(' ', '_'));

  /// Fraqueza/resistência sugerida pelo nível (perto da tabela do PF2e).
  int get _defDefault => max(1, level ~/ 2 + 2);

  /// Sentidos, fraquezas, resistências e imunidades no bloco da criatura.
  void _applyDefenses(Map<String, dynamic> out) {
    final picked = [for (final t in creatureTraits) if (t.kind == 'sense' && senses.contains(t.id)) t];
    out['senses'] = [
      for (final t in picked) t.defaultFeet == null ? t.name['en']!.toLowerCase() : '${t.name['en']!.toLowerCase()} ${t.defaultFeet} feet',
    ].join(', ');
    final weak = <String, int>{}, res = <String, int>{}, imm = <String>[];
    defGrade.forEach((k, g) {
      if (g == -1) weak[k] = defValue[k] ?? _defDefault;
      if (g == 1) res[k] = defValue[k] ?? _defDefault;
      if (g == 2) imm.add(k);
    });
    out['weaknesses'] = weak;
    out['resistances'] = res;
    out['immunities'] = imm;
  }
  late String group = '${c['group'] ?? ''}';

  List<String> get steps => ['start', quick ? 'questions' : 'basics', 'actions', 'abilities', 'spells', 'items', 'identity', 'review'];

  Map<String, dynamic> get types => (widget.engine.system.raw['damageTypes'] as Map?)?.cast<String, dynamic>() ?? const {};

  List<Map<String, dynamic>> _list(String key) => liveMapList(c, key);

  /// Números da criatura pelas respostas (mantém imagens, ações, habilidades e itens).
  void _build() {
    final keep = {
      for (final k in const ['id', 'tokenImage', 'art', 'portrait', 'strikes', 'abilities', 'gear', 'notes', 'traits', 'spellcasting', 'roleplay', 'group'])
        if (c[k] != null) k: c[k],
    };
    final fresh = quick
        ? quickNpc(
            bestiary: widget.bestiary,
            name: name,
            npc: npc,
            partyLevel: widget.partyLevel,
            role: role,
            level: level,
            toughness: toughness,
            move: move,
            size: size,
            speeds: speeds)
        : buildCreature(bestiary: widget.bestiary, name: name, level: level, role: role, npc: npc);
    if (!quick) {
      fresh['size'] = size;
      fresh['speed'] = speedText(speeds);
      fresh['speedFt'] = speeds['walk'] ?? 0;
    }
    final hadStrikes = c['strikes'] != null;
    c = {...fresh, ...keep};
    if (!hadStrikes) c['strikes'] = fresh['strikes'];
    // Magias acompanham o nível: CD, ataque e espaços pelo plano novo.
    final sc = c['spellcasting'];
    if (sc is Map) c['spellcasting'] = _planned(Map<String, dynamic>.from(sc));
    _applyDefenses(c);
  }

  Map<String, dynamic> _planned(Map<String, dynamic> sc) {
    final plan = npcSpellPlan((c['level'] as num?) ?? level, role);
    final spells = [
      for (final sp in ((sc['spells'] as List?) ?? const []).whereType<Map>())
        if (((sp['rank'] as num?) ?? 0) <= plan.maxRank) Map<String, dynamic>.from(sp),
    ];
    return {
      ...sc,
      'dc': plan.dc,
      'attack': plan.attack,
      'slots': {for (final e in plan.slots.entries) '${e.key}': e.value},
      'spells': spells,
    };
  }

  void _next() {
    final id = steps[step];
    if (id == 'questions' || id == 'basics' || (id == 'start' && widget.initial != null && c['hp'] == null)) _build();
    setState(() => step++);
  }

  Map<String, dynamic> _result() {
    if (c['hp'] == null) _build();
    final out = Map<String, dynamic>.from(c);
    _applyDefenses(out);
    out['name'] = {'en': name.trim(), 'pt': name.trim()};
    out['npc'] = npc;
    out['custom'] = true;
    out['creatureType'] = ctype;
    // Traço do tipo (e da ancestralidade, se humanoide) na lista de traços,
    // trocando os anteriores.
    final oldAnc = '${widget.initial?['ancestryTrait'] ?? ''}'.toLowerCase();
    final anc = ctype == 'humanoid' ? _ancestryDef : null;
    final ancTrait = _ancestryTrait(anc);
    final traits = [
      for (final t in (out['traits'] as List?) ?? const [])
        if (!creatureTypes.contains('$t'.toLowerCase().trim()) && (oldAnc.isEmpty || '$t'.toLowerCase().trim() != oldAnc)) t,
    ];
    out['traits'] = [ctype[0].toUpperCase() + ctype.substring(1), if (ancTrait != null && ancTrait.isNotEmpty) ancTrait, ...traits];
    if (anc == null) {
      out..remove('ancestry')..remove('ancestryTrait');
    } else {
      out['ancestry'] = anc['id'];
      out['ancestryTrait'] = ancTrait;
    }
    out['role'] = role;
    if (group.trim().isEmpty) {
      out.remove('group');
    } else {
      out['group'] = group.trim();
    }
    for (final k in const ['gear', 'abilities']) {
      if ((out[k] as List?)?.isEmpty ?? false) out.remove(k);
    }
    final rp = (out['roleplay'] as Map?)?.cast<String, dynamic>() ?? const {};
    if (rp.values.every((v) => '$v'.trim().isEmpty)) out.remove('roleplay');
    return out;
  }

  /// Nome só é pedido no fim (José, 24/12).
  bool get _named => name.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final id = steps[step];
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.pets, color: HubColors.gold),
        const SizedBox(width: 10),
        Expanded(child: Text(s.t('nw.titleCustom', {'t': _typeLabel(s)}))),
      ]),
      content: SizedBox(
        width: 640,
        height: 540,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < steps.length; i++) ...[
                if (i > 0) const Icon(Icons.chevron_right, size: 16, color: HubColors.textMuted),
                ChoiceChip(
                  key: ValueKey('nw-step-${steps[i]}'),
                  label: Text(s.t('nw.step.${steps[i]}'), style: const TextStyle(fontSize: 12)),
                  selected: i == step,
                  onSelected: i < step ? (_) => setState(() => step = i) : null,
                ),
              ],
            ]),
          ),
          const Divider(),
          Expanded(child: SingleChildScrollView(child: _body(context, id))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        if (step > 0) OutlinedButton(onPressed: () => setState(() => step--), child: Text(s.t('iw.back'))),
        if (step < steps.length - 1)
          FilledButton(key: const ValueKey('nw-next'), onPressed: id == 'identity' && !_named ? null : _next, child: Text(s.t('iw.next')))
        else
          FilledButton(
            key: const ValueKey('nw-done'),
            onPressed: !_named ? null : () => Navigator.pop(context, _result()),
            child: Text(s.t('common.save')),
          ),
      ],
    );
  }

  Widget _body(BuildContext context, String id) => switch (id) {
        'start' => _start(context),
        'questions' => _questions(context),
        'basics' => _basics(context),
        'actions' => _actions(context),
        'abilities' => _abilities(context),
        'spells' => _spells(context),
        'items' => _items(context),
        'identity' => _identity(context),
        _ => _review(context),
      };

  // ------------------------------------------------------------ Início

  Widget _start(BuildContext context) {
    final s = context.strings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('nw.ctype'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
      const SizedBox(height: 6),
      Wrap(key: const ValueKey('nw-kind'), spacing: 6, runSpacing: 6, children: [
        for (final t in creatureTypes)
          ChoiceChip(
            key: ValueKey('nw-ctype-$t'),
            label: Text(s.t('ctype.$t')),
            selected: ctype == t,
            onSelected: (_) => setState(() {
              ctype = t;
              npc = t == 'humanoid';
              if (!npc) ancestry = null;
              // Papel ainda no sugerido: acompanha o tipo.
              if (c['role'] == null && (c['quick'] as Map?)?['role'] == null) role = npc ? 'skill_paragon' : 'brute';
            }),
          ),
      ]),
      // Humanoide: ancestralidade jogável (opcional) ou humanoide genérico.
      if (ctype == 'humanoid' && widget.engine.ancestries.isNotEmpty) ...[
        const SizedBox(height: 10),
        SizedBox(
          width: 340,
          child: DropdownButtonFormField<String?>(
            key: const ValueKey('nw-ancestry'),
            initialValue: _ancestryDef == null ? null : ancestry,
            isExpanded: true,
            decoration: InputDecoration(labelText: s.t('nw.ancestry'), isDense: true),
            items: [
              DropdownMenuItem(value: null, child: Text(s.t('nw.genericHumanoid'))),
              for (final a in [...widget.engine.ancestries]..sort((x, y) => s.pick(x['name']).compareTo(s.pick(y['name']))))
                DropdownMenuItem(value: '${a['id']}', child: Text(s.pick(a['name']), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() => ancestry = v),
          ),
        ),
      ],
      const SizedBox(height: 12),
      Text(s.t('nw.howCreate'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
      RadioGroup<bool>(
        groupValue: quick,
        onChanged: (v) => setState(() => quick = v ?? true),
        child: Column(children: [
          RadioListTile<bool>(
            key: const ValueKey('nw-quick'),
            value: true,
            title: Text(s.t('nw.quick')),
            subtitle: Text(s.t('nw.quickHint'), style: const TextStyle(fontSize: 12)),
          ),
          RadioListTile<bool>(
            key: const ValueKey('nw-full'),
            value: false,
            title: Text(s.t('nw.full')),
            subtitle: Text(s.t('nw.fullHint'), style: const TextStyle(fontSize: 12)),
          ),
        ]),
      ),
    ]);
  }

  // ------------------------------------------------- Rápida: perguntas

  Widget _question<T>(BuildContext context, String q, T value, Map<T, String> options, ValueChanged<T> on) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(q, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final e in options.entries)
            ChoiceChip(label: Text(e.value), selected: value == e.key, onSelected: (_) => setState(() => on(e.key))),
        ]),
      ]),
    );
  }

  Widget _questions(BuildContext context) {
    final s = context.strings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _question<String>(context, s.t('nw.q.role'), role, {for (final r in creatureRoles) r: s.t('nw.q.role.$r')}, (v) => role = v),
      // Nível do NPC (José, 24/12): os números seguem a dificuldade.
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.t('nw.q.level'), style: const TextStyle(fontWeight: FontWeight.w700)),
          Row(children: [
            IconButton(key: const ValueKey('nw-level-down'), icon: const Icon(Icons.remove), onPressed: level <= -1 ? null : () => setState(() => level--)),
            Text('$level', key: const ValueKey('nw-level'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            IconButton(key: const ValueKey('nw-level-up'), icon: const Icon(Icons.add), onPressed: level >= 24 ? null : () => setState(() => level++)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(s.t('nw.threat', {'n': '${widget.partyLevel}', 't': s.t('nw.threat.${threatOf(level, widget.partyLevel)}')}),
                  style: const TextStyle(color: HubColors.textMuted)),
            ),
          ]),
        ]),
      ),
      _question<String>(context, s.t('nw.q.tough'), toughness,
          {for (final k in const ['frail', 'normal', 'tough']) k: s.t('nw.q.tough.$k')}, (v) => toughness = v),
      _sizeAndMovement(context),
      _sensesAndDefenses(context),
    ]);
  }

  /// Tipos que aceitam fraqueza/resistência/imunidade além dos do sistema.
  static const _extraDamage = ['physical', 'mental', 'electricity', 'sonic', 'spirit', 'vitality', 'void', 'holy', 'unholy', 'precision'];

  /// Imunidades que não são dano (efeitos).
  static const _extraEffects = ['critical_hits', 'death_effects', 'disease', 'sleep', 'magic'];

  /// Sentidos e defesas (criação rápida e completa).
  Widget _sensesAndDefenses(BuildContext context) {
    final s = context.strings;
    final pt = s.language == AppLanguage.pt;
    final damage = [...types.keys, for (final x in _extraDamage) if (!types.containsKey(x)) x];
    final conds = [
      for (final d in widget.engine.system.listOf('conditions'))
        if (!const {'dying', 'wounded', 'doomed', 'disguised', 'concealed', 'quickened'}.contains(d['id'])) d,
    ];
    String gradeLabel(String k) => switch (defGrade[k] ?? 0) {
          -1 => s.t('nw.def.weak', {'n': '${defValue[k] ?? _defDefault}'}),
          1 => s.t('nw.def.res', {'n': '${defValue[k] ?? _defDefault}'}),
          2 => s.t('nw.def.imm'),
          _ => '—',
        };
    Widget row(String k, String label, {bool onlyImmune = false}) {
      final g = defGrade[k] ?? 0;
      final lo = onlyImmune ? 0 : -1;
      void set(int v) => setState(() => v == 0 ? defGrade.remove(k) : defGrade[k] = v);
      final color = switch (g) { -1 => HubColors.ember, 1 => const Color(0xFF7FC8FF), 2 => HubColors.gold, _ => HubColors.textMuted };
      return Row(children: [
        Expanded(child: Text(label, overflow: TextOverflow.ellipsis)),
        IconButton(
          key: ValueKey('nw-def-$k-down'),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.remove, size: 18),
          onPressed: g <= lo ? null : () => set(onlyImmune ? 0 : (g == 2 ? 1 : g - 1)),
        ),
        SizedBox(
          width: 118,
          child: GestureDetector(
            // Toque no número: muda o valor da fraqueza/resistência.
            onTap: g == -1 || g == 1 ? () => setState(() => defValue[k] = ((defValue[k] ?? _defDefault) % 30) + 1) : null,
            onLongPress: g == -1 || g == 1 ? () => setState(() => defValue[k] = max(1, (defValue[k] ?? _defDefault) - 1)) : null,
            child: Text(gradeLabel(k),
                key: ValueKey('nw-def-$k'), textAlign: TextAlign.center, style: TextStyle(color: color, fontWeight: FontWeight.w700)),
          ),
        ),
        IconButton(
          key: ValueKey('nw-def-$k-up'),
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.add, size: 18),
          onPressed: g >= 2 ? null : () => set(onlyImmune ? 2 : g + 1),
        ),
      ]);
    }

    final senseTraits = [for (final t in creatureTraits) if (t.kind == 'sense' && t.id != 'special_sense') t];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SizedBox(height: 8),
      Text(s.t('nw.senses'), style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 4),
      Wrap(spacing: 6, runSpacing: 6, children: [
        for (final t in senseTraits)
          FilterChip(
            key: ValueKey('nw-sense-${t.id}'),
            label: Text(t.name[pt ? 'pt' : 'en'] ?? t.name['en']!),
            tooltip: t.description[pt ? 'pt' : 'en'],
            selected: senses.contains(t.id),
            onSelected: (on) => setState(() => on ? senses.add(t.id) : senses.remove(t.id)),
          ),
      ]),
      const SizedBox(height: 8),
      ExpansionTile(
        key: const ValueKey('nw-defenses'),
        tilePadding: EdgeInsets.zero,
        title: Text(s.t('nw.defenses'), style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(
          defGrade.isEmpty ? s.t('nw.defensesHint') : [for (final k in defGrade.keys) '${_defName(s, k)}: ${gradeLabel(k)}'].join(' · '),
          style: const TextStyle(fontSize: 11, color: HubColors.textMuted),
        ),
        children: [
          Text(s.t('nw.def.damage'), style: const TextStyle(fontWeight: FontWeight.w600, color: HubColors.gold)),
          for (final k in damage) row(k, _defName(s, k)),
          const SizedBox(height: 6),
          Text(s.t('nw.def.effects'), style: const TextStyle(fontWeight: FontWeight.w600, color: HubColors.gold)),
          for (final k in _extraEffects) row(k, _defName(s, k), onlyImmune: true),
          for (final d in conds) row('${d['id']}', s.pick(d['name']), onlyImmune: true),
        ],
      ),
    ]);
  }

  String _defName(AppStrings s, String k) {
    final named = types[k];
    if (named != null) return s.pick(named);
    final cond = widget.engine.conditionDef(k);
    if (cond != null) return s.pick(cond['name']);
    return s.has('nw.def.x.$k') ? s.t('nw.def.x.$k') : k;
  }

  /// Tamanho e deslocamentos (criação rápida e completa).
  Widget _sizeAndMovement(BuildContext context) {
    final s = context.strings;
    Widget stepper(String mode) {
      final ft = speeds[mode]!;
      void set(int v) => setState(() => speeds[mode] = v.clamp(5, 200));
      return Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            key: ValueKey('nw-speed-$mode-down'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.remove, size: 18),
            onPressed: ft <= 5 ? null : () => set(ft - 5)),
        Text(s.t('nw.move.ft', {'ft': '$ft', 'm': (ft * 0.3).toStringAsFixed(1).replaceAll('.0', '')}),
            key: ValueKey('nw-speed-$mode'), style: const TextStyle(fontWeight: FontWeight.w700)),
        IconButton(
            key: ValueKey('nw-speed-$mode-up'),
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.add, size: 18),
            onPressed: () => set(ft + 5)),
      ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _question<String>(context, s.t('nw.q.size'), size, {for (final k in creatureSizes) k: s.t('nw.q.size.$k')}, (v) => size = v),
      Text(s.t('nw.move.title'), style: const TextStyle(fontWeight: FontWeight.w700)),
      Text(s.t('nw.move.hint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      const SizedBox(height: 4),
      for (final m in creatureMoveKinds)
        Row(children: [
          SizedBox(
            width: 150,
            child: FilterChip(
              key: ValueKey('nw-move-$m'),
              avatar: Icon(_moveIcon(m), size: 16),
              label: Text(s.t('nw.move.$m')),
              selected: speeds.containsKey(m),
              // Precisa de pelo menos um modo.
              onSelected: (on) => setState(() {
                if (on) {
                  speeds[m] = m == 'walk' ? 25 : (speeds['walk'] ?? 25);
                } else if (speeds.length > 1) {
                  speeds.remove(m);
                }
              }),
            ),
          ),
          if (speeds.containsKey(m)) stepper(m),
        ]),
    ]);
  }

  static IconData _moveIcon(String m) => switch (m) {
        'fly' => Icons.flight,
        'swim' => Icons.pool,
        'climb' => Icons.terrain,
        'burrow' => Icons.landslide_outlined,
        _ => Icons.directions_walk,
      };

  // -------------------------------------------------- Completa: básico

  Widget _basics(BuildContext context) {
    final s = context.strings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text(s.t('bestiary.level')),
        IconButton(icon: const Icon(Icons.remove), onPressed: level <= -1 ? null : () => setState(() => level--)),
        Text('$level', style: const TextStyle(fontWeight: FontWeight.w800)),
        IconButton(icon: const Icon(Icons.add), onPressed: level >= 24 ? null : () => setState(() => level++)),
      ]),
      DropdownButtonFormField<String>(
        initialValue: role,
        isExpanded: true,
        decoration: InputDecoration(labelText: s.t('cc.role')),
        items: [for (final r in creatureRoles) DropdownMenuItem(value: r, child: Text(s.t('cc.role.$r')))],
        onChanged: (v) => setState(() => role = v!),
      ),
      const SizedBox(height: 4),
      Text(s.t('cc.role.${role}Hint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      const SizedBox(height: 10),
      Text(s.t('nw.basicsHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      const SizedBox(height: 12),
      _sizeAndMovement(context),
      _sensesAndDefenses(context),
    ]);
  }

  // ------------------------------------------------- Nome e aparência

  Widget _identity(BuildContext context) {
    final s = context.strings;
    final groups = npcGroups(widget.custom);
    final rp = (c['roleplay'] as Map?)?.cast<String, dynamic>() ?? <String, dynamic>{};
    c['roleplay'] = rp;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextFormField(
        key: const ValueKey('nw-name'),
        initialValue: name,
        autofocus: true,
        decoration: InputDecoration(labelText: s.t('inv.name')),
        onChanged: (v) => setState(() => name = v),
      ),
      const SizedBox(height: 8),
      // Grupo: escolher um existente ou digitar um novo.
      Autocomplete<String>(
        initialValue: TextEditingValue(text: group),
        optionsBuilder: (v) => groups.where((g) => g.toLowerCase().contains(v.text.toLowerCase())),
        onSelected: (v) => setState(() => group = v),
        fieldViewBuilder: (context, ctl, focus, onSubmit) => TextField(
          key: const ValueKey('nw-group'),
          controller: ctl,
          focusNode: focus,
          decoration: InputDecoration(
            labelText: s.t('nw.group'),
            helperText: groups.isEmpty ? s.t('nw.groupHint') : s.t('nw.groupHintN', {'list': groups.take(4).join(', ')}),
            prefixIcon: const Icon(Icons.groups_2_outlined),
          ),
          onChanged: (v) => group = v,
        ),
      ),
      const SizedBox(height: 12),
      _images(context),
      const SizedBox(height: 12),
      Text(s.t('nw.roleplay'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
      Text(s.t('nw.roleplayHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      for (final k in const ['history', 'appearance', 'function'])
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: TextFormField(
            key: ValueKey('nw-rp-$k'),
            initialValue: '${rp[k] ?? ''}',
            minLines: k == 'function' ? 1 : 2,
            maxLines: 6,
            decoration: InputDecoration(labelText: s.t('nw.rp.$k'), alignLabelWithHint: true),
            onChanged: (v) => rp[k] = v,
          ),
        ),
    ]);
  }

  // ------------------------------------------------------------ Imagens

  Widget _images(BuildContext context) {
    final s = context.strings;
    Widget pick(String key, String label, String folder, {required bool round}) {
      final path = c[key] as String?;
      final has = path != null && File(path).existsSync();
      // Token sem arquivo próprio: a imagem do bestiário escolhida.
      final art = key == 'tokenImage' && !has ? creatureArtFor(widget.engine.system.id, {'art': c['art']}) : null;
      return Column(children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        InkWell(
          key: ValueKey('nw-img-$key'),
          onTap: () async {
            final dest = await ImageStore.pickAndImport(folder);
            if (dest != null) setState(() => c[key] = dest);
          },
          child: Container(
            width: round ? 120 : 180,
            height: round ? 120 : 240,
            decoration: BoxDecoration(
              color: Colors.black26,
              shape: round ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: round ? null : BorderRadius.circular(8),
              border: Border.all(color: HubColors.gold.withValues(alpha: 0.6)),
              image: has
                  ? DecorationImage(image: FileImage(File(path)), fit: BoxFit.cover)
                  : (art == null ? null : DecorationImage(image: AssetImage(art), fit: BoxFit.cover)),
            ),
            alignment: Alignment.center,
            child: has || art != null ? null : const Icon(Icons.add_photo_alternate_outlined, size: 36, color: HubColors.textMuted),
          ),
        ),
        if (key == 'tokenImage' && creatureArtsOf(widget.engine.system.id).isNotEmpty)
          TextButton.icon(
            key: const ValueKey('nw-art'),
            icon: const Icon(Icons.collections_outlined, size: 18),
            label: Text(s.t('nw.artGallery')),
            onPressed: () async {
              final a = await pickCreatureArt(context, widget.engine.system.id, c['art'] as String?);
              if (a != null) setState(() => c..remove('tokenImage')..['art'] = a);
            },
          ),
        if (has || art != null)
          TextButton(onPressed: () => setState(() => c..remove(key)..remove(key == 'tokenImage' ? 'art' : '-')), child: Text(s.t('nw.removeImage'))),
      ]);
    }

    return Column(children: [
      Text(s.t('nw.imagesHint'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(height: 12),
      Wrap(spacing: 40, runSpacing: 16, alignment: WrapAlignment.center, children: [
        pick('tokenImage', s.t('nw.token'), 'tokens', round: true),
        pick('portrait', s.t('nw.portrait'), 'characters', round: false),
      ]),
    ]);
  }

  // ------------------------------------------------------------- Ações

  /// "2d6+4 cortante" → partes editáveis.
  static (int, int, int, String?) _parse(Object? damage) {
    final m = RegExp(r'(\d+)d(\d+)\s*(?:([+\-–])\s*(\d+))?\s*([a-zA-Z]+)?').firstMatch('${damage ?? ''}');
    if (m == null) return (1, 6, 0, null);
    final mod = int.tryParse(m[4] ?? '') ?? 0;
    return (int.parse(m[1]!), int.parse(m[2]!), m[3] == null || m[3] == '+' ? mod : -mod, m[5]?.toLowerCase());
  }

  static String _damage(int n, int die, int mod, String? type) =>
      '${n}d$die${mod == 0 ? '' : (mod > 0 ? '+$mod' : '$mod')}${type == null ? '' : ' $type'}';

  num get _level => (c['level'] as num?) ?? level;

  Widget _actions(BuildContext context) {
    final s = context.strings;
    final strikes = _list('strikes');
    final abilities = _list('abilities');
    final special = [for (final a in abilities) if (a['npcAction'] == true) a];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('nw.actionsHint'), style: const TextStyle(color: HubColors.textMuted)),
      for (final st in strikes) _strikeCard(context, st, strikes),
      for (final a in special) _abilityCard(context, a, abilities),
      Wrap(spacing: 8, runSpacing: 8, children: [
        TextButton.icon(
          key: const ValueKey('nw-add-action'),
          icon: const Icon(Icons.add),
          label: Text(s.t('cc.addStrike')),
          onPressed: () => setState(() => _list('strikes').add({
                'name': '',
                'kind': 'melee',
                'bonus': strikes.isEmpty ? 0 : strikes.first['bonus'],
                'damage': _damage(1, 6, 0, 'slashing'),
              })),
        ),
        // Ação especial: área, salvaguarda e efeitos (sopro, grito, raio...).
        TextButton.icon(
          key: const ValueKey('nw-add-special-action'),
          icon: const Icon(Icons.blur_on),
          label: Text(s.t('nw.addSpecialAction')),
          onPressed: () async {
            final a = await showAbilityLogicEditor(context, engine: widget.engine, level: _level, ability: {
              'name': '',
              'npcAction': true,
              'logic': {'mode': 'active', 'cost': 2, 'target': 'area', 'shape': 'cone', 'size': 6, 'range': 0, 'check': 'save', 'save': 'reflex', 'basic': true},
            });
            if (a != null) setState(() => abilities.add(a));
          },
        ),
      ]),
    ]);
  }

  /// Cartão de habilidade especial (ou ação especial) com o resumo da lógica.
  Widget _abilityCard(BuildContext context, Map<String, dynamic> a, List<Map<String, dynamic>> list) {
    final s = context.strings;
    final summary = logicSummary(s, a['logic'] as Map?, damageTypes: types);
    return Card(
      child: ListTile(
        leading: Icon(a['npcAction'] == true ? Icons.blur_on : Icons.auto_awesome, color: HubColors.gold),
        title: Text('${a['name'] ?? ''}'.isEmpty ? '—' : '${a['name']}', style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (summary.isNotEmpty) DamageText(summary, style: const TextStyle(fontSize: 12)),
          if (summary.isEmpty) Text(s.t('nw.noLogic'), style: const TextStyle(fontSize: 12, color: HubColors.ember)),
          if (creatureAbilityText(a, s).isNotEmpty) Text(creatureAbilityText(a, s), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11)),
        ]),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            tooltip: s.t('logic.configure'),
            icon: const Icon(Icons.tune),
            onPressed: () async {
              final edited = await showAbilityLogicEditor(context, engine: widget.engine, ability: a, level: _level);
              if (edited == null) return;
              final i = list.indexOf(a);
              if (i >= 0) setState(() => list[i] = edited);
            },
          ),
          IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => list.remove(a))),
        ]),
      ),
    );
  }

  Widget _strikeCard(BuildContext context, Map<String, dynamic> st, List<Map<String, dynamic>> strikes) {
    final s = context.strings;
    final (n, die, mod, type) = _parse(st['damage']);
    void setDmg({int? n2, int? die2, int? mod2, String? type2}) =>
        setState(() => st['damage'] = _damage(n2 ?? n, die2 ?? die, mod2 ?? mod, type2 ?? type));
    final ranged = st['kind'] == 'ranged';
    final onHit = ((st['onHit'] as List?) ?? const []).whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList();
    st['onHit'] = onHit;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: TextFormField(
                initialValue: '${st['name'] ?? ''}',
                decoration: InputDecoration(labelText: s.t('inv.name'), isDense: true),
                onChanged: (v) => st['name'] = v,
              ),
            ),
            const SizedBox(width: 8),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: false, icon: const Icon(Icons.gavel, size: 16), tooltip: s.t('iw.melee')),
                ButtonSegment(value: true, icon: const Icon(Icons.my_location, size: 16), tooltip: s.t('iw.ranged')),
              ],
              selected: {ranged},
              onSelectionChanged: (v) => setState(() {
                st['kind'] = v.first ? 'ranged' : 'melee';
                if (v.first) st['range'] ??= 18;
              }),
            ),
            IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => strikes.remove(st))),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            _stepper(s.t('cc.bonus'), (st['bonus'] as num?)?.toInt() ?? 0, (v) => setState(() => st['bonus'] = v), signed: true),
            _drop<int>(s.t('iw.diceCount'), n, [for (var i = 1; i <= 8; i++) i], (v) => '$v', (v) => setDmg(n2: v)),
            _drop<int>(s.t('iw.die'), die, const [4, 6, 8, 10, 12], (v) => 'd$v', (v) => setDmg(die2: v)),
            _stepper(s.t('nw.mod'), mod, (v) => setDmg(mod2: v), signed: true),
            SizedBox(
              width: 180,
              child: DropdownButtonFormField<String>(
                initialValue: types.containsKey(type) ? type : null,
                isExpanded: true,
                decoration: InputDecoration(labelText: s.t('item.damageType'), isDense: true),
                items: [
                  for (final t in types.keys)
                    DropdownMenuItem(value: t, child: Row(children: [Expanded(child: Text(s.pick(types[t]), overflow: TextOverflow.ellipsis)), DamageTypeIcon(t)])),
                ],
                onChanged: (v) => setDmg(type2: v),
              ),
            ),
            if (ranged) _stepper(s.t('iw.rangeM'), ((st['range'] as num?) ?? 18).toInt(), (v) => setState(() => st['range'] = max(3, v)), step: 3),
          ]),
          const SizedBox(height: 4),
          DamageText('${s.t('iw.damage')}: ${_damage(n, die, mod, null)} ${damageLabel(s, types, type)}',
              style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
          // Efeitos ao acertar (aparecem no registro para aplicar).
          for (final h in onHit)
            Row(children: [
              const Icon(Icons.subdirectory_arrow_right, size: 16, color: HubColors.textMuted),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: h['condition'] as String?,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.t('item.onHit'), isDense: true),
                  items: [
                    for (final cd in widget.engine.system.conditions) DropdownMenuItem(value: cd['id'] as String, child: Text(s.pick(cd['name']))),
                  ],
                  onChanged: (v) => setState(() => h['condition'] = v),
                ),
              ),
              const SizedBox(width: 6),
              _stepper(s.t('item.value'), (h['value'] as num?)?.toInt() ?? 1, (v) => setState(() => h['value'] = max(1, v))),
              IconButton(icon: const Icon(Icons.close, size: 18), onPressed: () => setState(() => onHit.remove(h))),
            ]),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.add, size: 16),
              label: Text(s.t('item.addEffect')),
              onPressed: () => setState(() => onHit.add({'condition': widget.engine.system.conditions.firstOrNull?['id'], 'value': 1})),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _stepper(String label, int v, ValueChanged<int> on, {bool signed = false, int step = 1}) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove, size: 16), onPressed: () => on(v - step)),
        Text(signed && v >= 0 ? '+$v' : '$v', style: const TextStyle(fontWeight: FontWeight.w800)),
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.add, size: 16), onPressed: () => on(v + step)),
      ]);

  Widget _drop<T>(String label, T value, List<T> options, String Function(T) text, ValueChanged<T> on) => SizedBox(
        width: 84,
        child: DropdownButtonFormField<T>(
          initialValue: value,
          isExpanded: true,
          decoration: InputDecoration(labelText: label, isDense: true),
          items: [for (final o in options) DropdownMenuItem(value: o, child: Text(text(o)))],
          onChanged: (v) => v == null ? null : on(v),
        ),
      );

  // ------------------------------------------------------- Habilidades

  Widget _abilities(BuildContext context) {
    final s = context.strings;
    final list = _list('abilities');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('nw.abilitiesHint'), style: const TextStyle(color: HubColors.textMuted)),
      for (final a in list.where((a) => a['rp'] != true && a['npcAction'] != true)) _abilityCard(context, a, list),
      // Roleplay: só nome e descrição.
      for (final a in list.where((a) => a['rp'] == true))
        Card(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(
                padding: const EdgeInsets.only(top: 12, right: 8),
                child: Icon(a['rp'] == true ? Icons.theater_comedy : Icons.auto_awesome, color: HubColors.gold, size: 20),
              ),
              Expanded(
                child: Column(children: [
                  TextFormField(
                    initialValue: '${a['name'] ?? ''}',
                    decoration: InputDecoration(labelText: s.t(a['rp'] == true ? 'nw.rpAbility' : 'nw.specialAbility'), isDense: true),
                    onChanged: (v) => a['name'] = v,
                  ),
                  TextFormField(
                    initialValue: creatureAbilityText(a, s),
                    minLines: 1,
                    maxLines: 5,
                    decoration: InputDecoration(labelText: s.t('item.actionEffect'), isDense: true),
                    onChanged: (v) => a['text'] = v,
                  ),
                ]),
              ),
              IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => list.remove(a))),
            ]),
          ),
        ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          key: const ValueKey('nw-ab-compendium'),
          icon: const Icon(Icons.menu_book),
          label: Text(s.t('nw.fromCompendium')),
          onPressed: () async {
            final a = await showCreatureAbilityPicker(context, bestiary: widget.bestiary, tableCreatures: widget.custom, level: _level);
            if (a != null) setState(() => list.add(jsonCopy(a)));
          },
        ),
        OutlinedButton.icon(
          key: const ValueKey('nw-ab-new'),
          icon: const Icon(Icons.auto_awesome),
          label: Text(s.t('nw.newSpecial')),
          onPressed: () async {
            final a = await showAbilityLogicEditor(context, engine: widget.engine, ability: {'name': '', 'text': ''}, level: _level);
            if (a != null) setState(() => list.add(a));
          },
        ),
        OutlinedButton.icon(
          key: const ValueKey('nw-ab-rp'),
          icon: const Icon(Icons.theater_comedy),
          label: Text(s.t('nw.newRp')),
          onPressed: () => setState(() => list.add({'name': '', 'text': '', 'rp': true})),
        ),
      ]),
    ]);
  }

  // ------------------------------------------------------------ Magias

  /// Conjuração balanceada (José, 24/12): o plano pelo nível e função dá o
  /// grau máximo, os espaços, a CD e o ataque; o mestre só escolhe as magias.
  Widget _spells(BuildContext context) {
    final s = context.strings;
    final sc = c['spellcasting'] is Map ? Map<String, dynamic>.from(c['spellcasting'] as Map) : null;
    final on = sc != null;
    final plan = npcSpellPlan(_level, role);
    final spells = [for (final sp in ((sc?['spells'] as List?) ?? const []).whereType<Map>()) Map<String, dynamic>.from(sp)];
    final tradition = '${sc?['tradition'] ?? (role == 'spellcaster' ? 'arcane' : 'occult')}';
    void save(Map<String, dynamic> next) => setState(() => c['spellcasting'] = next);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SwitchListTile(
        key: const ValueKey('nw-spells-on'),
        contentPadding: EdgeInsets.zero,
        value: on,
        title: Text(s.t('npcSpell.casts')),
        subtitle: Text(s.t('npcSpell.hint'), style: const TextStyle(fontSize: 12)),
        onChanged: (v) => setState(() {
          if (v) {
            c['spellcasting'] = _planned({'tradition': tradition, 'spells': <dynamic>[]});
          } else {
            c.remove('spellcasting');
          }
        }),
      ),
      if (on) ...[
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final t in npcTraditions)
            ChoiceChip(
              label: Text(s.t('npcSpell.trad.$t')),
              selected: tradition == t,
              onSelected: (_) => save({...sc, 'tradition': t}),
            ),
        ]),
        const SizedBox(height: 6),
        Text(s.t('npcSpell.plan', {'rank': '${plan.maxRank}', 'dc': '${plan.dc}', 'atk': '${plan.attack}', 'role': s.t('cc.role.$role')}),
            style: const TextStyle(fontWeight: FontWeight.w700)),
        for (final e in plan.slots.entries) _rankRow(context, e.key, e.value, tradition, spells, sc),
      ],
    ]);
  }

  Widget _rankRow(BuildContext context, int rank, int slots, String tradition, List<Map<String, dynamic>> spells, Map<String, dynamic> sc) {
    final s = context.strings;
    final here = [for (final sp in spells) if (((sp['rank'] as num?) ?? 0).toInt() == rank) sp];
    // Truques: até o número de truques; graus: tantas magias quanto espaços.
    final full = here.length >= slots;
    final byId = {for (final sp in widget.engine.allSpells) '${sp['id']}': sp};
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(rank == 0 ? s.t('npcSpell.cantrips', {'n': '$slots'}) : s.t('npcSpell.rankN', {'r': '$rank', 'n': '$slots'}),
            style: const TextStyle(color: HubColors.gold, fontWeight: FontWeight.w700)),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final sp in here)
            InputChip(
              label: Text(originalText(byId['${sp['id']}']?['name'], '${sp['id']}')),
              onDeleted: () => setState(() => c['spellcasting'] = {...sc, 'spells': [...spells]..remove(sp)}),
            ),
          if (!full)
            ActionChip(
              key: ValueKey('nw-spell-add-$rank'),
              avatar: const Icon(Icons.add, size: 16),
              label: Text(s.t('npcSpell.add')),
              onPressed: () async {
                final id = await _pickSpell(context, rank, tradition, {for (final sp in here) '${sp['id']}'});
                if (id != null) setState(() => c['spellcasting'] = {...sc, 'spells': [...spells, {'id': id, 'rank': rank}]});
              },
            ),
        ]),
      ]),
    );
  }

  /// Magias do grau (truques no grau 0) e da tradição; magias de grau menor
  /// podem ser preparadas num espaço maior.
  Future<String?> _pickSpell(BuildContext context, int rank, String tradition, Set<String> taken) {
    final all = [
      for (final sp in widget.engine.allSpells)
        if (sp['focus'] != true &&
            !taken.contains('${sp['id']}') &&
            (rank == 0 ? ((sp['level'] as num?) ?? 0) == 0 : ((sp['level'] as num?) ?? 0) >= 1 && ((sp['level'] as num?) ?? 0) <= rank) &&
            (((sp['traditions'] as List?) ?? const []).isEmpty || ((sp['traditions'] as List?) ?? const []).contains(tradition)))
          sp,
    ]..sort((a, b) => (((b['level'] as num?) ?? 0).compareTo((a['level'] as num?) ?? 0)) != 0
        ? ((b['level'] as num?) ?? 0).compareTo((a['level'] as num?) ?? 0)
        : originalText(a['name']).compareTo(originalText(b['name'])));
    var q = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        final s = ctx.strings;
        final shown = all.where((sp) => q.isEmpty || '${originalText(sp['name'])} ${s.pick(sp['name'])}'.toLowerCase().contains(q)).take(250).toList();
        return AlertDialog(
          title: Text(rank == 0 ? s.t('npcSpell.cantrips', {'n': ''}) : s.t('npcSpell.rankN', {'r': '$rank', 'n': ''})),
          content: SizedBox(
            width: 560,
            height: 500,
            child: Column(children: [
              TextField(
                autofocus: true,
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('iw.iconSearch'), isDense: true),
                onChanged: (v) => setLocal(() => q = v.trim().toLowerCase()),
              ),
              Expanded(
                child: ListView(children: [
                  for (final sp in shown)
                    ListTile(
                      dense: true,
                      title: Text('${s.pick(sp['name'])} · ${s.t('npcSpell.rankShort', {'r': '${sp['level'] ?? 0}'})}'),
                      subtitle: Text(s.pick(sp['description'] ?? ''), maxLines: 2, overflow: TextOverflow.ellipsis),
                      onTap: () => Navigator.pop(ctx, '${sp['id']}'),
                    ),
                ]),
              ),
            ]),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel')))],
        );
      }),
    );
  }

  // ------------------------------------------------------------- Itens

  Widget _items(BuildContext context) {
    final s = context.strings;
    final gear = _list('gear');
    final library = CampaignItems.library;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(s.t('nw.itemsHint'), style: const TextStyle(color: HubColors.textMuted)),
      for (final it in gear)
        ListTile(
          dense: true,
          leading: Icon(itemIcon(it), color: HubColors.gold),
          title: Text('${it['name']}${((it['qty'] as num?) ?? 1) > 1 ? ' ×${it['qty']}' : ''}'),
          trailing: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => gear.remove(it))),
        ),
      Wrap(spacing: 8, runSpacing: 8, children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.menu_book),
          label: Text(s.t('nw.itemCompendium')),
          onPressed: () async {
            final it = await pickCatalogItem(context, engine: widget.engine);
            if (it != null) setState(() => gear.add(it));
          },
        ),
        if (library.isNotEmpty)
          PopupMenuButton<Map<String, dynamic>>(
            tooltip: s.t('nw.itemLibrary'),
            onSelected: (it) => setState(() => gear.add(jsonCopy(it))),
            itemBuilder: (_) => [for (final it in library) PopupMenuItem(value: it, child: Text('${it['name']}'))],
            child: Chip(avatar: const Icon(Icons.inventory_2_outlined, size: 18), label: Text(s.t('nw.itemLibrary'))),
          ),
      ]),
    ]);
  }

  // ------------------------------------------------------------ Resumo

  Widget _review(BuildContext context) {
    final s = context.strings;
    if (c['hp'] == null) _build();
    final saves = (c['saves'] as Map?) ?? const {};
    final abil = _list('abilities');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        if (c['tokenImage'] is String && File('${c['tokenImage']}').existsSync())
          CircleAvatar(radius: 26, backgroundImage: FileImage(File('${c['tokenImage']}')))
        else
          const CircleAvatar(radius: 26, child: Icon(Icons.person)),
        const SizedBox(width: 10),
        Expanded(
          child: Text('${name.trim()} · ${s.t('bestiary.creatureN', {'n': '${c['level']}'})}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: HubColors.gold)),
        ),
      ]),
      Text(_typeLabel(s), key: const ValueKey('nw-review-type'), style: const TextStyle(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Text('${s.t('bestiary.hpShort')} ${c['hp']} · ${s.t('bestiary.acShort')} ${c['ac']} · ${s.t('bestiary.perception')} ${c['perception']} · '
          '${saves.entries.map((e) => '${s.t('bestiary.save.${e.key}')} ${e.value}').join(' · ')}'),
      Text('${s.t('bestiary.speed')}: ${c['speed']} · ${c['size']}'),
      const Divider(),
      for (final st in _list('strikes'))
        DamageText('${st['kind'] == 'ranged' ? '🎯' : '⚔'} ${st['name']} +${st['bonus']} · ${st['damage']}'),
      if (abil.isNotEmpty) const Divider(),
      for (final a in abil) ...[
        Text('${a['rp'] == true ? '🎭' : (a['npcAction'] == true ? '◎' : '✦')} ${a['name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
        if (a['logic'] is Map) DamageText(logicSummary(s, a['logic'] as Map, damageTypes: types), style: const TextStyle(fontSize: 12)),
      ],
      if (c['spellcasting'] is Map) ...[
        const Divider(),
        Text(s.t('npcSpell.summary', {
          'n': '${((c['spellcasting'] as Map)['spells'] as List?)?.length ?? 0}',
          'dc': '${(c['spellcasting'] as Map)['dc']}',
          'atk': '${(c['spellcasting'] as Map)['attack']}',
        })),
      ],
      if (group.trim().isNotEmpty) Text('${s.t('nw.group')}: ${group.trim()}'),
      if (_list('gear').isNotEmpty) ...[
        const Divider(),
        Text(_list('gear').map((i) => '${i['name']}').join(', ')),
      ],
      const Divider(),
      Text(s.t('nw.fullEditorHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          icon: const Icon(Icons.tune),
          label: Text(s.t('iw.fullEditor')),
          onPressed: () async {
            final r = await showCreatureEditor(context, bestiary: widget.bestiary, npc: npc, initial: _result());
            if (r == null) return;
            setState(() {
              c = r;
              name = Bestiary.nameOf(r);
            });
          },
        ),
      ),
    ]);
  }
}

Map<String, dynamic> jsonCopy(Map m) => {
      for (final e in m.entries)
        '${e.key}': e.value is Map
            ? jsonCopy(e.value as Map)
            : e.value is List
                ? [for (final v in e.value as List) v is Map ? jsonCopy(v) : v]
                : e.value,
    };

/// Galeria das imagens de token do bestiário do sistema, por grupo
/// (criaturas, humanoides, peões). Devolve o asset escolhido.
Future<String?> pickCreatureArt(BuildContext context, String system, [String? current]) {
  final s = context.strings;
  final pt = s.language == AppLanguage.pt;
  final arts = creatureArtsOf(system);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('nw.artGallery')),
      content: SizedBox(
        width: 560,
        height: 480,
        child: ListView(children: [
          for (final g in creatureArtGroups)
            if (arts.any((a) => a.group == g)) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(s.t('nw.artGroup.$g'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
              ),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final a in arts.where((a) => a.group == g))
                  InkWell(
                    key: ValueKey('art-${a.file}'),
                    onTap: () => Navigator.pop(ctx, a.asset),
                    child: SizedBox(
                      width: 96,
                      child: Column(children: [
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: a.asset == current ? HubColors.gold : Colors.black45, width: a.asset == current ? 3 : 1),
                            image: DecorationImage(image: AssetImage(a.asset), fit: BoxFit.cover),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(a.name(pt), textAlign: TextAlign.center, style: const TextStyle(fontSize: 11), maxLines: 2),
                      ]),
                    ),
                  ),
              ]),
            ],
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel')))],
    ),
  );
}
