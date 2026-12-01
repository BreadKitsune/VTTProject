import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../theme.dart';
import '../widgets/rule_term.dart';
import 'character_sheet.dart';

/// Barra de ações inferior central (estilo BG3) do personagem selecionado:
/// atributos (abrem o menu de perícias), iniciativa, salvaguardas e, fora da
/// exploração, a economia de ações do turno. No celular começa recolhida e
/// abre/fecha por um botão de seta.
class ActionBar extends StatefulWidget {
  const ActionBar({
    super.key,
    required this.engine,
    required this.character,
    required this.mode,
    required this.onRoll,
    required this.onChanged,
    required this.collapsible,
    required this.onAttack,
  });

  final RulesEngine engine;
  final Character character;
  final TableMode mode;
  final RollRequest onRoll;
  final VoidCallback onChanged;
  final bool collapsible;

  /// Rola um ataque com arma (acerto + dano + efeitos).
  final void Function(Attack attack, String label) onAttack;

  @override
  State<ActionBar> createState() => _ActionBarState();
}

class _ActionBarState extends State<ActionBar> {
  late bool _open = !widget.collapsible;

  @override
  void didUpdateWidget(covariant ActionBar old) {
    super.didUpdateWidget(old);
    if (old.collapsible != widget.collapsible) _open = !widget.collapsible;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final toggle = widget.collapsible
        ? IconButton.filledTonal(
            tooltip: s.t(_open ? 'bar.hide' : 'bar.show'),
            icon: Icon(_open ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up),
            onPressed: () => setState(() => _open = !_open),
          )
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?toggle,
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, anim) => SizeTransition(
            sizeFactor: anim,
            alignment: Alignment.bottomCenter,
            child: FadeTransition(opacity: anim, child: child),
          ),
          child: _open ? _bar(context) : const SizedBox(key: ValueKey('closed'), height: 0),
        ),
      ],
    );
  }

  Widget _bar(BuildContext context) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final derived = e.derived(c);
    final initiative = e.derivedDefs.where((d) => d['affectedAs'] == 'initiative').firstOrNull;
    final explicitSaves = e.system.listOf('saves');
    final actions = ((e.system.combat['actions'] as List?) ?? const [])
        .whereType<Map>()
        .where((a) => a['perTurn'] != null)
        .toList();

    final items = <Widget>[
      _Portrait(engine: e, character: c),
      const _Divider(),
      for (final a in e.system.attributes)
        Builder(builder: (context) {
          final id = a['id'] as String;
          final line = e.attributeCheck(c, id);
          return _SlotButton(
            top: s.pick(a['abbr']),
            main: signed(e.modifier(c, id)),
            hot: line.affectedByCondition,
            tooltip: s.pick(a['name']),
            onTap: () => showAttributeMenu(
              context,
              engine: e,
              character: c,
              attributeId: id,
              onRoll: widget.onRoll,
              onChanged: widget.onChanged,
            ),
          );
        }),
      const _Divider(),
      for (final w in e.equippedWeapons(c))
        Builder(builder: (context) {
          final first = e.attack(c, w);
          final name = '${w['name']}';
          return _SlotButton(
            icon: Icons.gavel,
            top: name.length > 8 ? '${name.substring(0, 7)}…' : name,
            main: signed(first.line.total),
            hot: first.line.affectedByCondition,
            tooltip: '$name · ${first.damage}',
            onTap: () async {
              if (!e.runeModel) {
                widget.onAttack(first, name);
                return;
              }
              // PF2e/SF2e: escolher 1º, 2º ou 3º ataque (penalidade de ataques múltiplos).
              final box = context.findRenderObject() as RenderBox;
              final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
              final pos = box.localToGlobal(Offset.zero, ancestor: overlay);
              final strike = await showMenu<int>(
                context: context,
                position: RelativeRect.fromRect(pos & box.size, Offset.zero & overlay.size),
                items: [
                  for (var i = 0; i < 3; i++)
                    PopupMenuItem(
                      value: i,
                      child: Text('${s.t('atk.strike', {'n': '${i + 1}'})}  ${signed(e.attack(c, w, strike: i).line.total)}'),
                    ),
                ],
              );
              if (strike != null) widget.onAttack(e.attack(c, w, strike: strike), name);
            },
          );
        }),
      if (e.equippedWeapons(c).isNotEmpty) const _Divider(),
      if (initiative != null)
        Builder(builder: (context) {
          final line = e.derivedLine(c, initiative, derived);
          return _SlotButton(
            icon: Icons.bolt,
            main: signed(line.total),
            hot: line.affectedByCondition,
            tooltip: s.pick(initiative['name']),
            onTap: () => widget.onRoll(s.pick(initiative['name']), line),
          );
        }),
      for (final sv in explicitSaves)
        Builder(builder: (context) {
          final line = e.save(c, sv);
          return _SlotButton(
            top: s.pick(sv['abbr']),
            main: signed(line.total),
            hot: line.affectedByCondition,
            tooltip: s.pick(sv['name']),
            onTap: () => widget.onRoll(s.pick(sv['name']), line),
          );
        }),
      if (widget.mode != TableMode.exploration && actions.isNotEmpty) ...[
        const _Divider(),
        for (final a in actions) _ActionPips(def: a, character: c, onChanged: widget.onChanged),
        TextButton.icon(
          onPressed: () {
            c.actionsUsed.clear();
            widget.onChanged();
          },
          icon: const Icon(Icons.skip_next),
          label: Text(s.t('bar.endTurn')),
        ),
      ],
    ];

    return Container(
      key: const ValueKey('open'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [HubColors.panelLight.withValues(alpha: 0.95), HubColors.panel.withValues(alpha: 0.98)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: HubColors.gold.withValues(alpha: 0.5), width: 1.4),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 18)],
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(mainAxisSize: MainAxisSize.min, children: items),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: 44,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: HubColors.gold.withValues(alpha: 0.3),
      );
}

class _Portrait extends StatelessWidget {
  const _Portrait({required this.engine, required this.character});
  final RulesEngine engine;
  final Character character;

  @override
  Widget build(BuildContext context) {
    final c = character;
    final max = engine.maxHp(c);
    final ratio = (c.hp / max).clamp(0.0, 1.0);
    final initials = c.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join();
    return Tooltip(
      message: '${c.name}\n${c.hp}/$max',
      child: SizedBox(
        width: 52,
        height: 52,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: ratio,
              strokeWidth: 4,
              color: Color.lerp(HubColors.ember, const Color(0xFF4CAF50), ratio),
              backgroundColor: Colors.black26,
            ),
          ),
          CircleAvatar(
            radius: 20,
            backgroundColor: HubColors.goldDeep,
            child: Text(initials.toUpperCase(),
                style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
    );
  }
}

class _SlotButton extends StatelessWidget {
  const _SlotButton({
    this.top,
    this.icon,
    required this.main,
    required this.tooltip,
    required this.onTap,
    this.hot = false,
  });

  final String? top;
  final IconData? icon;
  final String main;
  final String tooltip;
  final VoidCallback onTap;
  final bool hot;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: hot ? HubColors.ember : HubColors.gold.withValues(alpha: 0.35),
              ),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (top != null)
                Text(top!,
                    style: const TextStyle(
                        fontSize: 10, letterSpacing: 1.2, color: HubColors.gold, fontWeight: FontWeight.w700)),
              if (icon != null) Icon(icon, size: 16, color: HubColors.gold),
              Text(main,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: hot ? HubColors.ember : HubColors.text)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ActionPips extends StatelessWidget {
  const _ActionPips({required this.def, required this.character, required this.onChanged});
  final Map def;
  final Character character;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final id = def['id'] as String;
    final total = (def['perTurn'] as num).toInt();
    final used = character.actionsUsed[id] ?? 0;
    return RuleTooltip(
      title: s.pick(def['name']),
      explanation: s.pick(def['description']),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(s.pick(def['name']), style: const TextStyle(fontSize: 10, color: HubColors.textMuted)),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < total; i++)
              GestureDetector(
                onTap: () {
                  // Clicar num marcador disponível gasta; num gasto, devolve.
                  character.actionsUsed[id] = i < used ? i : i + 1;
                  onChanged();
                },
                child: Container(
                  width: 18,
                  height: 18,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    shape: id == 'reaction' ? BoxShape.rectangle : BoxShape.circle,
                    borderRadius: id == 'reaction' ? BorderRadius.circular(4) : null,
                    color: i < used ? Colors.transparent : HubColors.gold,
                    border: Border.all(color: HubColors.gold),
                  ),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Menu contextual de um atributo: rolar o atributo, as salvaguardas e
/// perícias ligadas a ele, ver o bônus de cada uma (com penalidades) e
/// trocar o grau de proficiência ali mesmo.
Future<void> showAttributeMenu(
  BuildContext context, {
  required RulesEngine engine,
  required Character character,
  required String attributeId,
  required RollRequest onRoll,
  required VoidCallback onChanged,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
      final s = ctx.strings;
      final e = engine;
      final c = character;
      final attr = e.system.attributes.firstWhere((a) => a['id'] == attributeId);
      final saves = [...e.saves, ...e.otherChecks].where((d) => d['attribute'] == attributeId);
      final skills = e.system.skills.where((d) => d['attribute'] == attributeId).toList()
        ..sort((a, b) => s.pick(a['name']).compareTo(s.pick(b['name'])));
      final check = e.attributeCheck(c, attributeId);
      final sheet = CharacterSheet(
        engine: e,
        character: c,
        mode: TableMode.exploration,
        onChanged: () {},
        onRoll: onRoll,
        onLevelUp: () {},
        onDelete: () {},
      );

      void changed() {
        onChanged();
        setLocal(() {});
      }

      Widget row(String label, StatLine line, {Map<String, int>? ranks, String? id, String? help}) {
        final hot = line.affectedByCondition;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            if (ranks != null && id != null)
              _RankSelector(
                engine: e,
                rank: ranks[id] ?? 0,
                onChanged: (r) {
                  ranks[id] = r;
                  changed();
                },
              )
            else
              const SizedBox(width: 4),
            const SizedBox(width: 10),
            Expanded(
              child: RuleTooltip(
                title: label,
                explanation: help ?? '',
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: TextStyle(color: hot ? HubColors.ember : HubColors.text)),
                  Text(sheet.breakdown(s, line),
                      style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                ]),
              ),
            ),
            Text(line.autoFail != null ? '✕' : signed(line.total),
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: hot ? HubColors.ember : HubColors.text)),
            IconButton(
              tooltip: s.t('campaign.roll'),
              icon: const Icon(Icons.casino, color: HubColors.gold),
              onPressed: () => onRoll(label, line),
            ),
          ]),
        );
      }

      return AlertDialog(
        title: Row(children: [
          Expanded(child: Text(s.pick(attr['name']))),
          Text(signed(e.modifier(c, attributeId)),
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: HubColors.gold)),
        ]),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              row(s.t('bar.attributeCheck', {'attr': s.pick(attr['abbr'])}), check, help: s.pick(attr['description'])),
              if (saves.isNotEmpty) ...[
                const Divider(),
                for (final sv in saves)
                  row(s.pick(sv['name']), e.save(c, sv),
                      ranks: c.saveRanks, id: sv['id'] as String, help: s.pick(sv['description'])),
              ],
              if (skills.isNotEmpty) ...[
                const Divider(),
                for (final sk in skills)
                  row(s.pick(sk['name']), e.skill(c, sk),
                      ranks: c.skillRanks, id: sk['id'] as String, help: s.pick(sk['description'])),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
        ],
      );
    }),
  );
}

/// Escolha do grau de proficiência com letras (ex.: D T E M L), com o nome
/// completo no tooltip.
class _RankSelector extends StatelessWidget {
  const _RankSelector({required this.engine, required this.rank, required this.onChanged});
  final RulesEngine engine;
  final int rank;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final ranks = engine.ranks;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < ranks.length; i++)
        Tooltip(
          message: s.pick(ranks[i].name),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => onChanged(i),
            child: Container(
              width: 24,
              height: 24,
              margin: const EdgeInsets.only(right: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: i == rank ? HubColors.gold : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: HubColors.gold.withValues(alpha: 0.6)),
              ),
              child: Text(
                s.pick(ranks[i].name).characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: i == rank ? Colors.black : HubColors.text,
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}
