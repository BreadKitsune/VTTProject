import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/translations.dart';
import '../../rules/ancestry_rules.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../widgets/creature_trait_chips.dart';
import '../../rules/creature_traits.dart';
import 'sheet_style.dart';

/// Nome de um sentido/modo/tamanho com tradução (cai no próprio ID).
String ancestryTerm(AppStrings s, String group, String id) {
  final key = 'anc.$group.$id';
  final v = s.t(key);
  return v == key ? id.replaceAll('_', ' ') : v;
}

/// Metros formatados (1.5 → "1,5 m" em PT).
String meters(AppStrings s, num m) {
  final txt = m == m.roundToDouble() ? '${m.toInt()}' : m.toStringAsFixed(1);
  return '${s.language == AppLanguage.pt ? txt.replaceAll('.', ',') : txt} m';
}

/// Escolhas da ancestralidade, herança e talentos (tamanho, variante,
/// ataque natural, sentidos, perícia substituta...) e os "sim" que algumas
/// concessões pedem. Cada mudança reaplica as concessões únicas.
class AncestryChoicesEditor extends StatelessWidget {
  const AncestryChoicesEditor(
      {super.key, required this.engine, required this.character, required this.onChanged, this.enabled = true, this.locked = false, this.kinds});
  final RulesEngine engine;
  final Character character;
  final VoidCallback onChanged;
  final bool enabled;

  /// Ficha de jogador: escolha já feita não muda (só as que faltam).
  final bool locked;

  /// Só as escolhas destas origens ('ancestry', 'heritage', 'ability',
  /// 'feat', 'fallback'); null = todas.
  final Set<String>? kinds;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = engine;
    final c = character;
    bool want(GrantSource src) =>
        kinds == null || kinds!.contains(src.stageKind);
    // As formas do Mudar de Forma não são escolha: a ação as oferece.
    final choices = [for (final ch in e.grantChoices(c)) if (want(ch.source) && ch.group != changeShapeGroup) ch];
    final confirms = [for (final x in e.confirmableGrants(c)) if (want(x.$1)) x];
    if (choices.isEmpty && confirms.isEmpty) return const SizedBox.shrink();

    void changed() {
      e.syncGrants(c, itemName: (b) => s.pick(b['name']));
      onChanged();
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final ch in choices) _choice(context, s, ch, changed),
      for (final (src, g, on) in confirms)
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text('${s.pick(src.record['label'] ?? src.record['name'])}: ${_grantLabel(s, g)}', style: const TextStyle(fontSize: 13)),
          subtitle: Text(s.pick(g['confirm']), style: const TextStyle(fontSize: 11)),
          value: on,
          onChanged: !enabled || (locked && on)
              ? null
              : (v) {
                  final key = 'confirm:${g['_key']}';
                  if (v) {
                    c.choices[key] = ['yes'];
                  } else {
                    c.choices.remove(key);
                  }
                  changed();
                },
        ),
    ]);
  }

  /// Busca numa lista longa de opções; devolve o id escolhido.
  Future<String?> _searchOption(BuildContext context, AppStrings s, String title, GrantChoice ch) {
    var q = '';
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) {
          final shown = [
            for (final o in ch.options)
              if (!ch.chosen.contains(o['id']) &&
                  (q.isEmpty || '${s.pick(o['label'] ?? o['id'])} ${originalText(o['label'], '')}'.toLowerCase().contains(q)))
                o,
          ];
          return AlertDialog(
            title: Text(title),
            content: SizedBox(
              width: 420,
              height: 460,
              child: Column(children: [
                TextField(
                  autofocus: true,
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('common.search'), isDense: true),
                  onChanged: (v) => setState(() => q = v.trim().toLowerCase()),
                ),
                const SizedBox(height: 6),
                Expanded(
                  child: ListView.builder(
                    itemCount: shown.length,
                    itemBuilder: (_, i) {
                      final o = shown[i];
                      return ListTile(
                        dense: true,
                        title: Text(s.pick(o['label'] ?? o['id'])),
                        subtitle: o['detail'] == null ? null : Text(s.t('spell.rankN', {'n': '${o['detail']}'})),
                        onTap: () => Navigator.pop(ctx, '${o['id']}'),
                      );
                    },
                  ),
                ),
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel')))],
          );
        },
      ),
    );
  }

  String _grantLabel(AppStrings s, Map g) => switch (g['type']) {
        'speed' => '${ancestryTerm(s, 'speed', '${g['mode']}')} ${meters(s, g['value'] as num)}',
        'action' => s.t('grant.action', {'name': s.pick(g['name'])}),
        _ => '${g['type']}',
      };

  Widget _choice(BuildContext context, AppStrings s, GrantChoice ch, VoidCallback changed) {
    final e = engine;
    final c = character;
    final title = [
      s.pick(ch.def['label'] ?? ch.group),
      if (const {'feat', 'fallback', 'granted'}.contains(ch.source.kind)) s.pick(ch.source.record['name']),
      if (ch.count > 1) '${ch.chosen.length}/${ch.count}',
    ].join(' · ');
    void pick(String id, bool on) {
      // Só conta o que ainda é opção: uma escolha antiga que deixou de valer
      // não aparece e não pode travar a vaga.
      final valid = {for (final o in ch.options) '${o['id']}'};
      var next = [for (final x in ch.chosen) if (valid.contains(x)) x];
      if (on) {
        next = ch.count <= 1 ? [id] : (next.length < ch.count ? [...next, id] : next);
      } else {
        next.remove(id);
      }
      if (ch.source.kind == 'fallback') {
        e.chooseFallbackSkill(c, ch.source.id, next.firstOrNull);
      } else {
        e.setChoice(c, ch.source, ch.group, next);
      }
      changed();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          if (!ch.done) Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.error_outline, size: 16, color: context.palette.danger)),
          Flexible(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
        ]),
        if (ch.def['note'] != null) Text(s.pick(ch.def['note']), style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
        const SizedBox(height: 4),
        // Lista longa (ex.: todos os truques de uma tradição): só o que foi
        // escolhido e um botão que abre a busca.
        if (ch.options.length > 24)
          Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (final o in ch.options)
              if (ch.chosen.contains(o['id']))
                InputChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(s.pick(o['label'] ?? o['name'] ?? o['id']), style: const TextStyle(fontSize: 12)),
                  onDeleted: enabled && !locked ? () => pick('${o['id']}', false) : null,
                ),
            if (!ch.done || ch.count > 1)
              OutlinedButton.icon(
                key: ValueKey('choice-search-${ch.storeKey}'),
                icon: const Icon(Icons.search, size: 16),
                label: Text(s.t('anc.chooseSearch')),
                onPressed: !enabled
                    ? null
                    : () async {
                        final id = await _searchOption(context, s, title, ch);
                        if (id != null) pick(id, true);
                      },
              ),
          ])
        else
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final o in ch.options)
            FilterChip(
              visualDensity: VisualDensity.compact,
              showCheckmark: ch.count > 1,
              label: Text(
                [s.pick(o['label'] ?? o['name'] ?? o['id']), if (o['detail'] != null) '(${o['detail']})'].join(' '),
                style: const TextStyle(fontSize: 12),
              ),
              selected: ch.chosen.contains(o['id']),
              onSelected: enabled && !(locked && ch.done) ? (on) => pick('${o['id']}', on) : null,
            ),
        ]),
      ]),
    );
  }
}

/// Resumo do que a ancestralidade dá à ficha: tamanho, deslocamentos,
/// sentidos, resistências, traços, Saberes, magias inatas, talentos
/// concedidos e notas que o VTT não automatiza.
class AncestrySummary extends StatelessWidget {
  const AncestrySummary({super.key, required this.engine, required this.character});
  final RulesEngine engine;
  final Character character;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = engine;
    final c = character;
    Widget chip(String text, {IconData? icon}) => Chip(
          visualDensity: VisualDensity.compact,
          avatar: icon == null ? null : Icon(icon, size: 14, color: context.palette.accent),
          label: Text(text, style: const TextStyle(fontSize: 11)),
        );
    // Sentido/deslocamento conhecido: toque abre o que é e o que faz no VTT.
    Widget traitChip(String text, String id, String kind, IconData icon) {
      final tr = creatureTraitOf(id, kind: kind);
      if (tr == null) return chip(text, icon: icon);
      return ActionChip(
        key: ValueKey('trait-$id'),
        visualDensity: VisualDensity.compact,
        tooltip: s.t('trait.tapInfo'),
        avatar: Icon(creatureTraitIcon(tr), size: 14, color: context.palette.accent),
        label: Text(text, style: const TextStyle(fontSize: 11)),
        onPressed: () => showCreatureTraitInfo(context, tr, detail: text),
      );
    }
    final size = e.sizeOf(c);
    final speeds = e.speedsOf(c);
    final notes = e.grantNotes(c);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 4, children: [
        if (size != null) chip('${s.t('anc.size')}: ${ancestryTerm(s, 'size', size)}', icon: Icons.straighten),
        for (final m in speeds.entries) traitChip('${ancestryTerm(s, 'speed', m.key)} ${meters(s, m.value)}', m.key, 'move', Icons.directions_run),
        for (final sn in e.sensesOf(c))
          traitChip(
            [
              ancestryTerm(s, 'sense', '${sn['sense']}'),
              if (sn['precision'] != 'precise') s.t('anc.imprecise'),
              if (sn['range'] != null) meters(s, sn['range'] as num),
            ].join(' '),
            '${sn['sense']}',
            'sense',
            Icons.visibility,
          ),
        for (final r in e.resistancesOf(c).entries) chip('${s.t('anc.resist')} ${ancestryTerm(s, 'dmg', r.key)} ${r.value}', icon: Icons.shield),
        for (final t in e.creatureTraitsOf(c)) chip(t, icon: Icons.label_outline),
        for (final l in e.loresOf(c)) chip('${s.pick(l['name'])} ${l['bonus'] >= 0 ? '+' : ''}${l['bonus']}', icon: Icons.menu_book),
        for (final sp in e.innateSpellsOf(c))
          chip('${s.pick(sp['name'])} (${s.t('anc.innate')}${sp['uses'] != null && sp['atWill'] != true ? ' ${e.innateUsesLeft(c, sp)}/${sp['uses']}' : ''})',
              icon: Icons.auto_awesome),
        for (final (id, _, from) in e.grantedFeats(c))
          chip('${s.featName(e.featDef(id) ?? {'name': id})} · ${s.pick(from)}', icon: Icons.stars),
      ]),
      for (final (src, g) in notes)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            '• ${s.pick(src.record['label'] ?? src.record['name'])}: ${g['type'] == 'breath' ? _breath(s, g) : s.pick(g['text'] ?? g['note'])}',
            style: TextStyle(fontSize: 12, color: context.palette.inkMuted),
          ),
        ),
    ]);
  }

  String _breath(AppStrings s, Map g) => [
        if (g['water'] == true) s.t('anc.breathWater'),
        if (g['air'] == false) s.t('anc.noAir'),
        if (g['holdWater'] != null) s.t('anc.holdBreath', {'n': '${g['holdWater']}'}),
        if (g['holdAir'] != null) s.t('anc.holdAir', {'n': '${g['holdAir']}'}),
      ].join(' · ');
}

/// Frequência legível ("1/rodada").
String frequencyText(AppStrings s, Object? f) =>
    f is Map ? '${f['times'] ?? 1}/${ancestryTerm(s, 'per', '${f['per']}')}' : s.pick(f);

/// Pré-requisito, requisitos, gatilho e frequência de um talento ou
/// habilidade (o que se precisa para pegar × para usar).
class AncestryRecordInfo extends StatelessWidget {
  const AncestryRecordInfo({super.key, required this.record, this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 6)});
  final Map<String, dynamic> record;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final r = record;
    final rows = [
      if ('${r['prereq'] ?? ''}'.isNotEmpty) (s.t('lvl.prereq'), s.pick(r['prereq'])),
      if ('${r['requirements'] ?? ''}'.isNotEmpty) (s.t('anc.requirements'), s.pick(r['requirements'])),
      if ('${r['trigger'] ?? ''}'.isNotEmpty) (s.t('anc.trigger'), s.pick(r['trigger'])),
      if (r['frequency'] != null) (s.t('anc.frequency'), frequencyText(s, r['frequency'])),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (k, v) in rows)
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '$k: ', style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: v),
            ]),
            style: const TextStyle(fontSize: 12),
          ),
      ]),
    );
  }
}
