import 'dart:math';
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../rules/character.dart';
import '../rules/house_rules.dart';
import '../rules/rules_engine.dart';
import 'theme.dart';

/// Telas das Regras de Casa (José, 24/12): a pergunta ao criar a mesa, a
/// aba lateral e a janela de configuração de cada regra.

IconData houseRuleIcon(String id) => switch (id) {
      'limbs' => Icons.accessibility_new,
      'armorHp' => Icons.shield_outlined,
      'freeMove' => Icons.directions_run,
      'soloRest' => Icons.local_fire_department_outlined,
      'scars' => Icons.healing,
      'infiniteAmmo' => Icons.all_inclusive,
      'cheats' => Icons.casino,
      'rareAncestries' => Icons.diamond_outlined,
      'banAncestries' => Icons.block,
      _ => Icons.gavel,
    };

bool _configurable(String id) => houseRuleDef(id)?.defaults.isNotEmpty ?? false;

/// Pergunta antes de criar a mesa. Devolve o mapa de `campaign['houseRules']`
/// (vazio = nenhuma regra agora) ou null se cancelou a criação.
/// [ancestries]: as do sistema (configuração do banimento).
Future<Map<String, dynamic>?> showHouseRulesSetup(BuildContext context, {List<Map<String, dynamic>> ancestries = const []}) {
  final chosen = <String, Map<String, dynamic>>{};
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (ctx) {
      final s = ctx.strings;
      return StatefulBuilder(builder: (ctx, setLocal) {
        Widget tile(HouseRuleDef d) {
          final on = chosen.containsKey(d.id);
          return CheckboxListTile(
            key: ValueKey('hr-setup-${d.id}'),
            value: on,
            dense: true,
            contentPadding: EdgeInsets.zero,
            secondary: Icon(houseRuleIcon(d.id), color: HubColors.gold),
            title: Row(children: [
              Expanded(child: Text(s.t('house.${d.id}'))),
              if (on && _configurable(d.id))
                TextButton(
                  onPressed: () async {
                    final cfg = await showHouseRuleConfig(ctx, d.id, chosen[d.id]!, ancestries: ancestries);
                    if (cfg != null) setLocal(() => chosen[d.id] = {...chosen[d.id]!, ...cfg});
                  },
                  child: Text(s.t('house.configure')),
                ),
            ]),
            subtitle: Text(s.t('house.${d.id}.hint'), style: const TextStyle(fontSize: 12)),
            onChanged: (v) => setLocal(() => v == true ? chosen[d.id] = {'on': true} : chosen.remove(d.id)),
          );
        }

        return AlertDialog(
          title: Row(children: [const Icon(Icons.gavel, color: HubColors.gold), const SizedBox(width: 10), Text(s.t('house.setupTitle'))]),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(s.t('house.setupHint'), style: const TextStyle(height: 1.35)),
                const SizedBox(height: 10),
                Text(s.t('house.startOnly'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
                Text(s.t('house.startOnlyHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                for (final d in houseRuleDefs.where((d) => d.startOnly)) tile(d),
                const Divider(),
                Text(s.t('house.toggles'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
                Text(s.t('house.togglesHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                for (final d in houseRuleDefs.where((d) => !d.startOnly)) tile(d),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
            OutlinedButton(
              key: const ValueKey('hr-setup-none'),
              onPressed: () => Navigator.pop(ctx, <String, dynamic>{}),
              child: Text(s.t('house.none')),
            ),
            FilledButton(
              key: const ValueKey('hr-setup-ok'),
              onPressed: chosen.isEmpty ? null : () => Navigator.pop(ctx, <String, dynamic>{...chosen}),
              child: Text(s.t('house.create')),
            ),
          ],
        );
      });
    },
  );
}

/// Janela de configuração de uma regra. Devolve só a configuração.
Future<Map<String, Object>?> showHouseRuleConfig(BuildContext context, String id, Map current, {List<Map<String, dynamic>> ancestries = const []}) {
  final def = houseRuleDef(id)!;
  final cfg = <String, Object>{
    for (final e in def.defaults.entries)
      e.key: switch ((current[e.key] as Object?) ?? e.value) {
        final List l => [for (final x in l) '$x'], // cópia que dá para mudar
        final v => v,
      },
  };
  List<String> strs(String key) => cfg[key] as List<String>;
  return showDialog<Map<String, Object>>(
    context: context,
    builder: (ctx) {
      final s = ctx.strings;
      return StatefulBuilder(builder: (ctx, setLocal) {
        Widget number(String key, {String? label, int min = 0, int max = 100, String suffix = ''}) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text(label ?? s.t('house.$id.$key'))),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.remove),
                  onPressed: (cfg[key] as num) <= min ? null : () => setLocal(() => cfg[key] = (cfg[key] as num).toInt() - 1),
                ),
                SizedBox(
                  width: 56,
                  child: Text('${cfg[key]}$suffix', key: ValueKey('hr-cfg-$key'), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.add),
                  onPressed: (cfg[key] as num) >= max ? null : () => setLocal(() => cfg[key] = (cfg[key] as num).toInt() + 1),
                ),
              ]),
            );

        final body = <Widget>[Text(s.t('house.$id.hint'), style: const TextStyle(height: 1.35, color: HubColors.textMuted))];
        var valid = true;
        switch (id) {
          case 'limbs':
            final sum = limbIds.fold<num>(0, (a, l) => a + (cfg[l] as num));
            valid = sum == 100;
            body.addAll([
              for (final l in limbIds) number(l, label: '${s.t('house.limb.$l')}${mortalLimbs.contains(l) ? ' ☠' : ''}', min: 1, max: 80, suffix: '%'),
              Text(s.t('house.limbs.sum', {'n': '$sum'}), style: TextStyle(color: valid ? HubColors.textMuted : HubColors.ember, fontWeight: FontWeight.w700)),
              const Divider(),
              number('threshold', min: 0, max: 50, suffix: '%'),
              number('fade', min: 2, max: 20),
              number('dodge', min: 0, max: 90, suffix: '%'),
              Text(s.t('house.limbs.critHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
            ]);
          case 'armorHp':
            body.addAll([for (final k in const ['light', 'medium', 'heavy']) number(k, min: 0, max: 30)]);
          case 'freeMove':
            body.addAll([
              number('pct', min: 10, max: 200, suffix: '%'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: cfg['creatures'] == true,
                title: Text(s.t('house.freeMove.creatures')),
                onChanged: (v) => setLocal(() => cfg['creatures'] = v),
              ),
            ]);
          case 'cheats':
            body.addAll([
              SwitchListTile(
                key: const ValueKey('hr-cfg-mask'),
                contentPadding: EdgeInsets.zero,
                value: cfg['mask'] == true,
                title: Text(s.t('house.cheats.mask')),
                subtitle: Text(s.t('house.cheats.maskHint'), style: const TextStyle(fontSize: 12)),
                onChanged: (v) => setLocal(() => cfg['mask'] = v),
              ),
              number('critNat', min: 2, max: 20),
            ]);
          case 'rareAncestries':
            body.addAll([
              const SizedBox(height: 8),
              Text(s.t('house.rareAncestries.max'), style: const TextStyle(fontWeight: FontWeight.w700)),
              Wrap(spacing: 6, children: [
                for (final r in const ['uncommon', 'rare', 'unique'])
                  ChoiceChip(
                    key: ValueKey('hr-rarity-$r'),
                    label: Text(s.t('bestiary.rar.$r')),
                    selected: cfg['max'] == r,
                    onSelected: (_) => setLocal(() => cfg['max'] = r),
                  ),
              ]),
            ]);
          case 'banAncestries':
            final presets = strs('presets'), banned = strs('banned'), allowed = strs('allowed');
            bool isBanned(Map a) {
              final aid = '${a['id']}';
              return !allowed.contains(aid) && (banned.contains(aid) || ancestryBannedByPresets(presets, a));
            }

            final sorted = [...ancestries]..sort((a, b) => s.pick(a['name']).compareTo(s.pick(b['name'])));
            final count = sorted.where(isBanned).length;
            body.addAll([
              const SizedBox(height: 8),
              Text(s.t('house.banAncestries.presets'), style: const TextStyle(fontWeight: FontWeight.w700)),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final p in ancestryBanPresets)
                  FilterChip(
                    key: ValueKey('hr-ban-$p'),
                    label: Text(s.t('house.ban.$p')),
                    tooltip: s.t('house.ban.$p.hint'),
                    selected: presets.contains(p),
                    onSelected: (v) => setLocal(() => v ? presets.add(p) : presets.remove(p)),
                  ),
              ]),
              if (sorted.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(s.t('house.banAncestries.list', {'n': '$count', 'total': '${sorted.length}'}), style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(s.t('house.banAncestries.listHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: ListView(shrinkWrap: true, children: [
                    for (final a in sorted)
                      CheckboxListTile(
                        key: ValueKey('hr-anc-${a['id']}'),
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: isBanned(a),
                        title: Text(s.pick(a['name'])),
                        subtitle: Text(
                          [s.t('bestiary.rar.${a['rarity'] ?? 'common'}'), ...((a['creatureTraits'] as List?) ?? const []).map((t) => '$t')].join(' · '),
                          style: const TextStyle(fontSize: 11),
                        ),
                        onChanged: (v) => setLocal(() {
                          final aid = '${a['id']}';
                          final byPreset = ancestryBannedByPresets(presets, a);
                          banned.remove(aid);
                          allowed.remove(aid);
                          // Só guarda o que difere dos filtros.
                          if (v == true && !byPreset) banned.add(aid);
                          if (v != true && byPreset) allowed.add(aid);
                        }),
                      ),
                  ]),
                ),
              ],
            ]);
        }
        return AlertDialog(
          title: Row(children: [Icon(houseRuleIcon(id), color: HubColors.gold), const SizedBox(width: 10), Expanded(child: Text(s.t('house.$id')))]),
          content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: body))),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
            FilledButton(
              key: const ValueKey('hr-cfg-ok'),
              onPressed: valid ? () => Navigator.pop(ctx, cfg) : null,
              child: Text(s.t('common.save')),
            ),
          ],
        );
      });
    },
  );
}

/// Aba lateral das regras de casa. Mestre: liga/desliga as intermitentes,
/// configura todas; as de início ficam com cadeado. Jogador: vê as ligadas.
class HouseRulesPanel extends StatelessWidget {
  const HouseRulesPanel({super.key, required this.campaign, required this.isDm, required this.onChanged, this.ancestries = const []});
  final Map<String, dynamic> campaign;
  final bool isDm;
  final VoidCallback onChanged;
  final List<Map<String, dynamic>> ancestries;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final h = HouseRules.of(campaign);
    // De início só aparece se foi escolhida ao criar a mesa.
    final shown = [
      for (final d in houseRuleDefs)
        if (d.startOnly ? h.on(d.id) : (isDm || h.on(d.id))) d,
    ];
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Text(s.t(isDm ? 'house.panelHintDm' : 'house.panelHint'), style: const TextStyle(color: HubColors.textMuted, height: 1.35)),
        const SizedBox(height: 8),
        if (shown.isEmpty)
          Padding(padding: const EdgeInsets.all(12), child: Text(s.t('house.noneActive'), style: const TextStyle(color: HubColors.textMuted))),
        for (final d in shown)
          Card(
            child: ListTile(
              key: ValueKey('hr-${d.id}'),
              leading: Icon(houseRuleIcon(d.id), color: h.on(d.id) ? HubColors.gold : HubColors.textMuted),
              title: Text(s.t('house.${d.id}')),
              subtitle: Text(s.t('house.${d.id}.hint'), style: const TextStyle(fontSize: 12)),
              onTap: isDm && _configurable(d.id)
                  ? () async {
                      final cfg = await showHouseRuleConfig(context, d.id, h.rule(d.id) ?? const {}, ancestries: ancestries);
                      if (cfg == null) return;
                      setHouseRule(campaign, d.id, config: cfg);
                      onChanged();
                    }
                  : null,
              trailing: d.startOnly
                  ? Tooltip(message: s.t('house.locked'), child: const Icon(Icons.lock, color: HubColors.gold))
                  : isDm
                      ? Switch(
                          key: ValueKey('hr-switch-${d.id}'),
                          value: h.on(d.id),
                          onChanged: (v) {
                            setHouseRule(campaign, d.id, on: v);
                            onChanged();
                          },
                        )
                      : const Icon(Icons.check_circle, color: HubColors.gold),
            ),
          ),
      ],
    );
  }
}

/// Ficha: membros e PV da armadura (regras de casa). O mestre devolve
/// membros e conserta a armadura.
class HouseSheetCard extends StatelessWidget {
  const HouseSheetCard({super.key, required this.engine, required this.character, required this.isDm, required this.onChanged, this.ink});
  final RulesEngine engine;
  final Character character;
  final bool isDm;
  final VoidCallback onChanged;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = engine, c = character, h = e.house;
    if (!h.limbs && !h.armorHp) return const SizedBox.shrink();
    final rows = <Widget>[];
    if (h.armorHp && e.armorItemOf(c) != null) {
      final item = e.armorItemOf(c)!;
      final broken = item['broken'] == true;
      final top = armorHpMax(e, c);
      final now = broken ? 0 : armorHpNow(e, c);
      rows.add(_bar(
        context,
        icon: Icons.shield_outlined,
        label: broken ? s.t('house.armorBroken') : s.t('house.armorHpLabel'),
        value: now,
        max: top,
        color: const Color(0xFF8FB3D9),
        action: isDm && (broken || now < top)
            ? TextButton(
                key: const ValueKey('hr-repair'),
                onPressed: () {
                  refillArmorHp(e, c, repair: true);
                  onChanged();
                },
                child: Text(s.t('house.repair')),
              )
            : null,
      ));
    }
    if (h.limbs) {
      rows.add(Center(child: BodyView(engine: e, character: c, isDm: isDm, onChanged: onChanged)));
      rows.add(Center(child: Text(s.t('house.body.hint'), style: TextStyle(fontSize: 11, color: ink ?? HubColors.textMuted))));
    }
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: HubColors.gold.withValues(alpha: 0.6))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.gavel, size: 18, color: HubColors.gold),
          const SizedBox(width: 6),
          Text(s.t('side.house'), style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 6),
        ...rows,
      ]),
    );
  }

  Widget _bar(BuildContext context, {required IconData icon, required String label, required int value, required int max, required Color color, Widget? action}) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          SizedBox(width: 150, child: Text(label, style: TextStyle(fontSize: 12, color: ink), overflow: TextOverflow.ellipsis)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: max <= 0 ? 0 : (value / max).clamp(0, 1), minHeight: 8, color: color, backgroundColor: color.withValues(alpha: 0.15)),
            ),
          ),
          SizedBox(width: 56, child: Text('$value/$max', textAlign: TextAlign.end, style: TextStyle(fontSize: 12, color: ink))),
          ?action,
        ]),
      );
}

/// Texto de uma cicatriz, como fica na aba de Roleplay.
String scarText(AppStrings s, Map scar) {
  final base = s.t('house.scarLine', {'style': s.t('house.scar.${scar['style']}'), 'limb': s.t('house.limb.${scar['limb']}')});
  final by = scar['by'] as String?;
  final source = scar['source'] as String?;
  final cause = by == null
      ? ''
      : ' - ${s.t('house.scarCause', {'source': (source == null || source.isEmpty) ? s.t('house.anAttack') : source, 'by': by, 'n': '${scar['damage']}'})}';
  return '$base$cause${scar['permanent'] == true ? ' (${s.t('house.permanent')})' : ''}';
}

/// Lista das cicatrizes (aba de Roleplay). O mestre pode apagar.
class ScarList extends StatelessWidget {
  const ScarList({super.key, required this.character, required this.isDm, required this.onChanged, this.ink});
  final Character character;
  final bool isDm;
  final VoidCallback onChanged;
  final Color? ink;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final scars = ((character.house['scars'] as List?) ?? const []).whereType<Map>().toList();
    if (scars.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final sc in scars)
        Row(children: [
          Icon(Icons.healing, size: 16, color: sc['permanent'] == true ? HubColors.ember : HubColors.gold),
          const SizedBox(width: 6),
          Expanded(child: Text(scarText(s, sc), style: TextStyle(fontSize: 13, color: ink))),
          if (isDm)
            IconButton(
              key: ValueKey('scar-del-${sc['id']}'),
              tooltip: s.t('house.scarRemove'),
              icon: const Icon(Icons.delete_outline, size: 18),
              onPressed: () {
                (character.house['scars'] as List).remove(sc);
                onChanged();
              },
            ),
        ]),
    ]);
  }
}

/// Os membros como um corpo (José, 31/12): cada ícone vai do verde ao
/// vermelho com os PV do membro e fica preto quando quebrado ou decepado.
/// Tocar abre os detalhes: PV, chance de ser acertado e dano mínimo.
class BodyView extends StatelessWidget {
  const BodyView({super.key, required this.engine, required this.character, required this.isDm, required this.onChanged});
  final RulesEngine engine;
  final Character character;
  final bool isDm;
  final VoidCallback onChanged;
  /// Posição de cada membro (x, y, largura, altura) num quadro de 160x240,
  /// visto de frente: o braço e a perna direitos ficam à esquerda de quem
  /// olha. Braços e pernas são esticados na altura para ficarem esguios.
  /// A ordem é a de desenho: o que vem depois fica por cima.
  static const _layout = <String, (double, double, double, double)>{
    'legR': (38, 120, 56, 116),
    'legL': (66, 120, 56, 116),
    'armR': (17, 50, 48, 86),
    'armL': (95, 50, 48, 86),
    'torso': (46, 46, 68, 70),
    'head': (60, 6, 40, 42),
  };

  /// Cor dos PV: matiz de 120° (verde) a 0° (vermelho).
  static Color hpColor(double ratio) => HSVColor.fromAHSV(1, 120 * ratio.clamp(0.0, 1.0), 0.8, 0.85).toColor();

  @override
  Widget build(BuildContext context) {
    final e = engine, c = character;
    return SizedBox(
      width: 160,
      height: 240,
      child: Stack(children: [
        for (final MapEntry(key: l, value: (x, y, w, hgt)) in _layout.entries)
          if (limbIds.contains(l))
            Positioned(
              left: x,
              top: y,
              width: w,
              height: hgt,
              child: Tooltip(
                message: context.strings.t('house.limb.$l'),
                child: GestureDetector(
                  key: ValueKey('hr-limb-$l'),
                  onTap: () => _details(context, l),
                  child: _icon(l, limbDisabled(c, l) ? null : hpColor(limbHp(e, c, l) / limbMax(e, c, l))),
                ),
              ),
            ),
      ]),
    );
  }

  /// [color] nulo: membro fora de uso, preto com um contorno claro para
  /// aparecer em fundo escuro.
  Widget _icon(String l, Color? color) {
    Widget img(Color c) => Image.asset('assets/icons/limbs/$l.png', color: c, colorBlendMode: BlendMode.srcIn, fit: BoxFit.fill, filterQuality: FilterQuality.medium);
    if (color != null) return img(color);
    return Stack(fit: StackFit.expand, children: [
      ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 1.6, sigmaY: 1.6), child: img(Colors.white70)),
      img(Colors.black),
    ]);
  }

  void _details(BuildContext context, String l) {
    final s = context.strings;
    final e = engine, c = character, h = e.house;
    final st = limbStatus(c, l);
    final hp = limbHp(e, c, l), top = limbMax(e, c, l);
    // Chance: o peso do membro entre os que ainda podem ser atingidos.
    final alive = [for (final x in limbIds) if (limbStatus(c, x) != 'severed') x];
    final total = alive.fold<num>(0, (a, x) => a + max(1, h.n('limbs', x)));
    final chance = st == 'severed' || total <= 0 ? 0 : (max(1, h.n('limbs', l)) / total * 100).round();
    final threshold = limbThreshold(e, c);
    final dodge = h.n('limbs', 'dodge').toInt();
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(children: [
          SizedBox(width: 36, height: 36, child: _icon(l, st == null ? hpColor(hp / top) : null)),
          const SizedBox(width: 10),
          Expanded(child: Text('${s.t('house.limb.$l')}${st == null ? '' : ' · ${s.t('house.status.$st')}'}')),
        ]),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.t('house.body.hp', {'n': '$hp', 'max': '$top'}), style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: top <= 0 ? 0 : (hp / top).clamp(0, 1), minHeight: 8, color: st == null ? hpColor(hp / top) : Colors.black, backgroundColor: HubColors.textMuted.withValues(alpha: 0.2)),
          ),
          const SizedBox(height: 10),
          Text(s.t('house.body.chance', {'n': '$chance'})),
          Text(threshold > 0 ? s.t('house.body.minDmg', {'n': '${threshold + 1}'}) : s.t('house.body.minDmgAny')),
          const SizedBox(height: 6),
          Text(s.t('house.body.notes', {'n': '$dodge'}), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
        ]),
        actions: [
          if (isDm && st != null)
            TextButton(
              key: ValueKey('hr-restore-$l'),
              onPressed: () {
                restoreLimb(e, c, l);
                onChanged();
                Navigator.pop(ctx);
              },
              child: Text(s.t('house.restore')),
            ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
        ],
      ),
    );
  }
}
