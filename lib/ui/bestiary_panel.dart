import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../games/bestiary.dart';
import 'creature_creator.dart';
import 'theme.dart';
import 'widgets/creature_trait_chips.dart';
import 'widgets/hub_widgets.dart';

/// Dados arrastados do compêndio para o mapa (o mestre solta e vira token).
class CreatureDrag {
  const CreatureDrag(this.creature);
  final Map<String, dynamic> creature;
}

/// Compêndio de monstros na barra lateral. O mestre vê tudo, ajusta para
/// fraca/forte (Paizo) e arrasta a criatura para o mapa. Os jogadores só veem
/// as criaturas presentes no mapa atual.
class BestiaryPanel extends StatefulWidget {
  const BestiaryPanel({
    super.key,
    required this.systemId,
    required this.isDm,
    required this.present,
    required this.onRoll,
    this.custom,
    this.onCustomChanged,
  });

  /// NPCs e criaturas customizadas desta campanha (`campaign['customCreatures']`).
  final List<Map<String, dynamic>>? custom;
  final VoidCallback? onCustomChanged;

  final String systemId;
  final bool isDm;

  /// Criaturas dos tokens visíveis no mapa atual.
  final List<Map<String, dynamic>> present;

  /// Rola uma expressão de dados (ataque/dano) no histórico.
  final void Function(String label, String expr) onRoll;

  @override
  State<BestiaryPanel> createState() => _BestiaryPanelState();
}

class _BestiaryPanelState extends State<BestiaryPanel> {
  Bestiary? _b;
  String _query = '';
  String? _adjust; // null, "weak" ou "elite"
  RangeValues? _levels;

  /// Aba do mestre: "existing" (compêndio), "npc" ou "custom".
  String _tab = 'existing';

  @override
  void initState() {
    super.initState();
    Bestiary.load(widget.systemId).then((b) {
      if (!mounted) return;
      setState(() {
        _b = b;
        if (b.creatures.isNotEmpty) {
          final ls = b.creatures.map((c) => ((c['level'] as num?) ?? 0).toDouble());
          _levels = RangeValues(ls.reduce((a, b) => a < b ? a : b), ls.reduce((a, b) => a > b ? a : b));
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final b = _b;
    if (b == null) return const Center(child: CircularProgressIndicator());

    if (!widget.isDm) {
      return ListView(padding: const EdgeInsets.all(12), children: [
        Text(s.t('bestiary.playersHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        const SizedBox(height: 8),
        if (widget.present.isEmpty)
          Text(s.t('bestiary.nonePresent'), style: const TextStyle(color: HubColors.textMuted)),
        for (final c in widget.present) _tile(context, c, draggable: false),
      ]);
    }

    final tabs = Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: SegmentedButton<String>(
        segments: [
          ButtonSegment(value: 'existing', label: Text(s.t('bestiary.tab.existing')), icon: const Icon(Icons.menu_book, size: 16)),
          ButtonSegment(value: 'npc', label: Text(s.t('bestiary.tab.npc')), icon: const Icon(Icons.person, size: 16)),
          ButtonSegment(value: 'custom', label: Text(s.t('bestiary.tab.custom')), icon: const Icon(Icons.build, size: 16)),
        ],
        selected: {_tab},
        onSelectionChanged: (v) => setState(() => _tab = v.first),
      ),
    );
    if (_tab != 'existing') return Column(children: [tabs, Expanded(child: _customList(context, b))]);

    final q = _query.toLowerCase();
    final lv = _levels;
    final list = b.creatures.where((c) {
      if (q.isNotEmpty &&
          !Bestiary.nameOf(c).toLowerCase().contains(q) &&
          !((c['traits'] as List?) ?? const []).any((t) => '$t'.toLowerCase().contains(q))) {
        return false;
      }
      final l = ((c['level'] as num?) ?? 0).toDouble();
      return lv == null || (l >= lv.start && l <= lv.end);
    }).toList();
    final all = b.creatures.map((c) => ((c['level'] as num?) ?? 0).toDouble());
    final minL = all.isEmpty ? 0.0 : all.reduce((a, b) => a < b ? a : b);
    final maxL = all.isEmpty ? 1.0 : all.reduce((a, b) => a > b ? a : b);

    return Column(children: [
      tabs,
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: TextField(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: s.t('bestiary.search'),
            isDense: true,
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
      ),
      if (lv != null && maxL > minL)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            Text(s.t('bestiary.level'), style: const TextStyle(fontSize: 12)),
            Expanded(
              child: RangeSlider(
                values: lv,
                min: minL,
                max: maxL,
                divisions: (maxL - minL).round().clamp(1, 60),
                labels: RangeLabels('${lv.start.round()}', '${lv.end.round()}'),
                onChanged: (v) => setState(() => _levels = v),
              ),
            ),
          ]),
        ),
      Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: SegmentedButton<String?>(
            segments: [
              ButtonSegment(value: 'weak', label: Text(s.t('bestiary.weak')), icon: const Icon(Icons.south, size: 16)),
              ButtonSegment(value: null, label: Text(s.t('bestiary.normal'))),
              ButtonSegment(value: 'elite', label: Text(s.t('bestiary.elite')), icon: const Icon(Icons.north, size: 16)),
            ],
            selected: {_adjust},
            onSelectionChanged: (v) => setState(() => _adjust = v.first),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        child: Text(s.t('bestiary.dragHint', {'n': '${list.length}'}),
            style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      ),
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.all(8),
          itemCount: list.length,
          itemBuilder: (context, i) =>
              _tile(context, adjustCreature(list[i], _adjust), draggable: true),
        ),
      ),
    ]);
  }

  /// NPCs ou criaturas customizadas da campanha, com criar/editar/apagar.
  Widget _customList(BuildContext context, Bestiary b) {
    final s = context.strings;
    final npc = _tab == 'npc';
    final all = widget.custom ?? const [];
    final list = all.where((c) => (c['npc'] == true) == npc).toList();
    return ListView(padding: const EdgeInsets.all(8), children: [
      Text(s.t(npc ? 'bestiary.npcHint' : 'bestiary.customHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
      const SizedBox(height: 6),
      FilledButton.tonalIcon(
        onPressed: widget.custom == null
            ? null
            : () async {
                final c = await showCreatureEditor(context, bestiary: b, npc: npc);
                if (c == null) return;
                widget.custom!.add(c);
                widget.onCustomChanged?.call();
                setState(() {});
              },
        icon: const Icon(Icons.add),
        label: Text(s.t(npc ? 'bestiary.newNpc' : 'bestiary.newCustom')),
      ),
      const SizedBox(height: 6),
      for (final c in list)
        Row(children: [
          Expanded(child: _tile(context, c, draggable: true)),
          IconButton(
            tooltip: s.t('item.edit'),
            icon: const Icon(Icons.edit, size: 18),
            onPressed: () async {
              final edited = await showCreatureEditor(context, bestiary: b, npc: npc, initial: c);
              if (edited == null) return;
              final i = widget.custom!.indexOf(c);
              if (i >= 0) widget.custom![i] = edited;
              widget.onCustomChanged?.call();
              setState(() {});
            },
          ),
          IconButton(
            tooltip: s.t('saves.delete'),
            icon: const Icon(Icons.delete_outline, size: 18, color: HubColors.ember),
            onPressed: () {
              widget.custom!.remove(c);
              widget.onCustomChanged?.call();
              setState(() {});
            },
          ),
        ]),
    ]);
  }

  Widget _tile(BuildContext context, Map<String, dynamic> c, {required bool draggable}) {
    final s = context.strings;
    final adj = c['adjust'] as String?;
    final tile = Card(
      margin: const EdgeInsets.only(bottom: 4),
      child: ListTile(
        dense: true,
        leading: CircleAvatar(
          backgroundColor: adj == 'elite'
              ? HubColors.ember
              : (adj == 'weak' ? const Color(0xFF4A6FA5) : const Color(0xFF8B1E1E)),
          child: Text(Bestiary.levelLabel(c),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
        ),
        title: Text(
          '${adj == null ? '' : '${s.t('bestiary.$adj')} '}${Bestiary.nameOf(c)}',
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${s.t('bestiary.hpShort')} ${c['hpNow'] ?? c['hp']} · ${s.t('bestiary.acShort')} ${c['ac']} · ${c['size'] ?? ''} ${((c['traits'] as List?) ?? const []).take(2).join(', ')}',
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11),
        ),
        trailing: draggable ? const Icon(Icons.drag_indicator, color: HubColors.textMuted) : null,
        onTap: () => showCreatureSheet(context, c, onRoll: widget.onRoll),
      ),
    );
    if (!draggable) return tile;
    return Draggable<CreatureDrag>(
      data: CreatureDrag(c),
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: Material(
        color: Colors.transparent,
        child: Transform.translate(
          offset: const Offset(-22, -22),
          child: CircleAvatar(
            radius: 22,
            backgroundColor: const Color(0xFF8B1E1E),
            child: Text(_initials(Bestiary.nameOf(c)),
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.4, child: tile),
      child: tile,
    );
  }
}

String _initials(String name) =>
    name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join().toUpperCase();

String _signed(num n) => n >= 0 ? '+$n' : '$n';

/// Ficha completa da criatura: defesas, atributos, perícias, ataques (com
/// rolagem) e habilidades.
Future<void> showCreatureSheet(BuildContext context, Map<String, dynamic> c,
    {required void Function(String label, String expr) onRoll}) {
  final s = context.strings;
  final name = Bestiary.nameOf(c);
  final adj = c['adjust'] as String?;
  Map<String, dynamic> m(Object? v) => v is Map ? Map<String, dynamic>.from(v) : const {};
  String join(Map<String, dynamic> map) =>
      map.entries.map((e) => e.value == true ? e.key : '${e.key} ${e.value}').join(', ');

  Widget kv(String k, String v) => v.isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Text.rich(TextSpan(children: [
            TextSpan(text: '$k  ', style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
            TextSpan(text: v),
          ])),
        );

  // Sentidos e deslocamentos: os conhecidos abrem a descrição com um toque.
  Widget traits(String k, String text, String kind) => text.trim().isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 8),
              child: Text(k, style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
            ),
            Expanded(child: CreatureTraitChips(text: text, kind: kind)),
          ]),
        );

  final saves = m(c['saves']);
  final attrs = m(c['attrs']);
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(children: [
        Expanded(child: Text('${adj == null ? '' : '${s.t('bestiary.$adj')} '}$name')),
        Text(s.t('bestiary.creatureN', {'n': '${c['level']}'}),
            style: const TextStyle(fontSize: 14, color: HubColors.textMuted)),
      ]),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Wrap(spacing: 4, runSpacing: 4, children: [
              for (final t in [c['size'], ...((c['traits'] as List?) ?? const [])])
                if (t != null && '$t'.isNotEmpty)
                  Chip(label: Text('$t', style: const TextStyle(fontSize: 11)), visualDensity: VisualDensity.compact),
            ]),
            const SizedBox(height: 8),
            kv(s.t('bestiary.perception'), _signed((c['perception'] as num?) ?? 0)),
            traits(s.t('bestiary.senses'), '${c['senses'] ?? ''}', 'sense'),
            kv(s.t('bestiary.languages'), '${c['languages'] ?? ''}'),
            kv(s.t('bestiary.skills'), m(c['skills']).entries.map((e) => '${e.key} ${_signed(e.value as num)}').join(', ')),
            Wrap(spacing: 12, children: [
              for (final e in attrs.entries)
                Text('${e.key.toUpperCase()} ${_signed(e.value as num)}', style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
            const Divider(),
            Wrap(spacing: 16, children: [
              Text('${s.t('bestiary.acShort')} ${c['ac']}', style: const TextStyle(fontWeight: FontWeight.w800)),
              Text('${s.t('bestiary.hpShort')} ${c['hpNow'] != null ? '${c['hpNow']}/' : ''}${c['hp']}${c['hitDice'] != null ? ' (${c['hitDice']})' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              for (final e in saves.entries) Text('${s.t('bestiary.save.${e.key}')} ${_signed(e.value as num)}'),
            ]),
            const SizedBox(height: 6),
            kv(s.t('bestiary.immunities'), ((c['immunities'] as List?) ?? const []).join(', ')),
            kv(s.t('bestiary.resistances'), join(m(c['resistances']))),
            kv(s.t('bestiary.weaknesses'), join(m(c['weaknesses']))),
            traits(s.t('bestiary.speed'), '${c['speed'] ?? ''}', 'move'),
            const Divider(),
            for (final st in creatureStrikes(c, unarmedName: s.t('bar.unarmed')))
              Row(children: [
                Icon(st['kind'] == 'ranged' ? Icons.my_location : Icons.gavel, size: 16, color: HubColors.gold),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                      '${st['name']} ${_signed((st['bonus'] as num?) ?? 0)}${'${st['traits'] ?? ''}'.isEmpty ? '' : ' (${st['traits']})'} · ${st['damage']}',
                      style: const TextStyle(fontSize: 13)),
                ),
                IconButton(
                  tooltip: s.t('bestiary.rollAttack'),
                  icon: const Icon(Icons.casino, size: 18, color: HubColors.gold),
                  onPressed: () => onRoll('$name · ${st['name']}', '1d20${_signed((st['bonus'] as num?) ?? 0)}'),
                ),
                IconButton(
                  tooltip: s.t('bestiary.rollDamage'),
                  icon: const Icon(Icons.local_fire_department, size: 18, color: HubColors.ember),
                  onPressed: () {
                    final dm = RegExp(r'\d+d\d+(?:\s*[+-]\s*\d+)?').firstMatch('${st['damage']}');
                    if (dm != null) onRoll('$name · ${st['name']} (${s.t('bestiary.damage')})', dm[0]!.replaceAll(' ', ''));
                  },
                ),
              ]),
            if (((c['abilities'] as List?) ?? const []).isNotEmpty) ...[
              SectionTitle(s.t('bestiary.abilities')),
              for (final a in ((c['abilities'] as List?) ?? const []).whereType<Map>())
                kv('${a['name']}', creatureAbilityText(a, s).isEmpty ? '—' : creatureAbilityText(a, s)),
            ],
            const SizedBox(height: 6),
            Text('${c['source'] ?? ''}', style: const TextStyle(fontSize: 10, color: HubColors.textMuted)),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
    ),
  );
}

/// Texto de uma habilidade de criatura: o da ficha, ou o resumo em português
/// do glossário (`creatureAbilityGlossary` no JSON do sistema).
String creatureAbilityText(Map a, AppStrings s, {Map<String, dynamic>? glossary}) {
  final own = '${a['text'] ?? ''}';
  if (own.isNotEmpty) return own;
  final g = glossary ?? creatureGlossary;
  final hit = g['${a['name']}'.toLowerCase()];
  return hit == null ? '' : s.pick(hit);
}

/// Glossário carregado com o sistema (preenchido pela tela da campanha).
Map<String, dynamic> creatureGlossary = const {};
