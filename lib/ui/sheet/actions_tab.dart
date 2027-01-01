import 'package:material_ui/material_ui.dart';

import '../../combat/capability.dart';
import '../../combat/reaction_triggers.dart';
import '../../core/l10n.dart';
import '../../rules/rules_engine.dart';
import '../widgets/cost_icons.dart';
import 'character_sheet.dart';
import 'sheet_icons.dart';
import 'sheet_style.dart';

/// Aba "Ações" (José, 27/12): tudo o que a ficha faz no tabuleiro. Reações
/// com o gatilho e a configuração (perguntar, sempre usar, nunca), passivas
/// que se ligam e desligam, passivas com gatilho e as ações e ataques.
class ActionsTab extends StatefulWidget {
  const ActionsTab({super.key, required this.sheet});
  final CharacterSheet sheet;

  @override
  State<ActionsTab> createState() => _ActionsTabState();
}

class _ActionsTabState extends State<ActionsTab> {
  CharacterSheet get sheet => widget.sheet;

  void _changed() {
    sheet.onChanged();
    setState(() {});
  }

  String _name(AppStrings s, Capability cap) => switch (cap.id) {
        'basic:reveal' => s.t('hide.reveal'),
        'toggle:nonlethal' => s.t('cap.toggle.nonlethal'),
        _ => cap.name == null ? cap.id : s.pick(cap.name),
      };

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final state = c.hotbarState;
    final caps = ActionManager(e).forCharacter(c, const HotbarContext(mode: TableMode.combat));
    final reactions = reactionsOf(e.abilitiesOf(c).map((x) => x.$1));
    final toggles = [for (final cap in caps) if (cap.kind == 'toggle') cap];
    final triggered = [
      for (final (f, _) in e.abilitiesOf(c))
        if (!isReactionAbility(f) && classifyAbility(f).activation == CapActivation.triggered) f,
    ];
    final own = [
      for (final cap in caps)
        if (cap.kind != 'toggle' && cap.kind != 'reaction' && cap.kind != 'basic' && cap.region != HotbarRegion.passives) cap,
    ];
    final basic = [for (final cap in caps) if (cap.kind == 'basic') cap];
    final muted = TextStyle(fontSize: 12, color: context.palette.inkMuted);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        SheetTitle(s.t('acts.reactions')),
        Text(s.t('acts.reactionsHint'), style: muted),
        const SizedBox(height: 6),
        if (reactions.isEmpty) Text(s.t('acts.none'), style: muted),
        for (final r in reactions)
          Card(
            key: ValueKey('acts-react-${r.id}'),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const CostIcons('reaction', size: 16),
                  const SizedBox(width: 6),
                  Expanded(child: Text(s.pick(r.ability['name']), style: const TextStyle(fontWeight: FontWeight.w700))),
                ]),
                const SizedBox(height: 4),
                Text(
                  r.event == 'manual'
                      ? '${s.t('acts.trigger')}: ${r.trigger.isEmpty ? s.t('acts.noTrigger') : r.trigger} · ${s.t('acts.manualTrigger')}'
                      : '${s.t('acts.trigger')}: ${s.t('react.ev.${r.event}', {'name': s.t('acts.someone')})}',
                  style: muted,
                ),
                // Automática: usa sozinha quando o gatilho acontece. Desligada
                // (padrão de toda reação nova): a mesa pergunta.
                SwitchListTile(
                  key: ValueKey('acts-auto-${r.id}'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.t('acts.auto'), style: const TextStyle(fontSize: 13)),
                  subtitle: Text(s.t(reactionMode(state, r.key) == 'auto' ? 'acts.autoOn' : 'acts.autoOff'), style: muted),
                  value: reactionMode(state, r.key) == 'auto',
                  onChanged: (v) {
                    setReactionMode(state, r.key, v ? 'auto' : 'ask');
                    _changed();
                  },
                ),
              ]),
            ),
          ),
        SheetTitle(s.t('acts.toggles')),
        Text(s.t('acts.togglesHint'), style: muted),
        for (final cap in toggles)
          SwitchListTile(
            key: ValueKey('acts-toggle-${cap.id}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(_name(s, cap)),
            subtitle: cap.description == null
                ? null
                : Text(s.pick(cap.description), maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
            value: toggleOn(state, cap.id),
            onChanged: (v) {
              setToggle(state, cap.id, v);
              _changed();
            },
          ),
        if (triggered.isNotEmpty) ...[
          SheetTitle(s.t('acts.triggered')),
          for (final f in triggered)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.bolt, size: 18, color: context.palette.accent),
              title: Text(s.pick(f['name'])),
              subtitle: Text(s.pick(f['trigger'] ?? f['description'] ?? f['summary'] ?? ''),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
            ),
        ],
        SheetTitle(s.t('acts.actions')),
        if (own.isEmpty) Text(s.t('acts.none'), style: muted),
        for (final cap in own) _capTile(s, cap, muted),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(s.t('acts.basic')),
          children: [for (final cap in basic) _capTile(s, cap, muted)],
        ),
      ],
    );
  }

  static IconData? _kindIcon(String kind) => switch (kind) {
        'spell' => Icons.auto_fix_high,
        'ability' || 'grant' || 'shape' || 'creatureAbility' || 'vitality' || 'reaction' => Icons.auto_awesome,
        _ => null,
      };

  Widget _capTile(AppStrings s, Capability cap, TextStyle muted) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        leading: SizedBox(width: 40, child: Align(alignment: Alignment.centerLeft, child: CostIcons(cap.cost, size: 14))),
        // Ícone na frente do nome (José, 31/12): varinha nas magias e
        // estrela nas habilidades (de classe, ancestralidade, talento...).
        title: switch (_kindIcon(cap.kind)) {
          final icon? => Row(children: [
              Icon(icon, key: ValueKey('acts-${cap.kind}-${cap.id}'), size: 16, color: context.palette.accent),
              const SizedBox(width: 6),
              Flexible(child: Text(_name(s, cap))),
            ]),
          null => Text(_name(s, cap)),
        },
        subtitle: cap.description == null
            ? null
            : Text(s.pick(cap.description), maxLines: 2, overflow: TextOverflow.ellipsis, style: muted),
      );
}
