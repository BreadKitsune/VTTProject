import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../rules/ammo.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../items/item_aura.dart' show itemIconWidget;
import '../theme.dart';

/// Verificar munição de uma arma à distância: o que está carregado, a
/// reserva comum e as munições mágicas da família (usadas pela hotbar, em
/// Itens, como um disparo).
Future<void> showAmmoCheck(BuildContext context, {required RulesEngine engine, required Character character, required Map<String, dynamic> weapon}) =>
    showDialog<void>(context: context, builder: (_) => _AmmoCheck(engine: engine, character: character, weapon: weapon));

class _AmmoCheck extends StatefulWidget {
  const _AmmoCheck({required this.engine, required this.character, required this.weapon});
  final RulesEngine engine;
  final Character character;
  final Map<String, dynamic> weapon;

  @override
  State<_AmmoCheck> createState() => _AmmoCheckState();
}

class _AmmoCheckState extends State<_AmmoCheck> {
  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = widget.engine, c = widget.character, w = widget.weapon;
    final family = e.ammoFamilyOf(w);
    final hud = e.ammoHud(c, w);
    final magic = family == null ? const <Map<String, dynamic>>[] : e.ammoItems(c, family, magic: true);
    final free = e.selfAmmo(w) || !e.house.consumesAmmo({...w, 'ranged': true});
    return AlertDialog(
      key: const Key('ammo-check'),
      title: Row(children: [
        if (family != null) Image.asset(ammoIcon(family), width: 28, height: 28, errorBuilder: (_, _, _) => const SizedBox.shrink()),
        const SizedBox(width: 8),
        Expanded(child: Text(s.t('ammo.checkTitle', {'w': s.pick(w['name'])}))),
      ]),
      content: SizedBox(
        width: 380,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(family == null ? s.t('ammo.noAmmo') : s.t('ammo.familyOf', {'f': s.t('ammo.family.$family')}),
              style: const TextStyle(color: HubColors.textMuted)),
          const SizedBox(height: 8),
          if (hud != null)
            Row(children: [
              Text('${hud.loaded}', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: HubColors.gold)),
              Text(' / ${hud.max}', style: const TextStyle(fontSize: 18)),
              const Spacer(),
              Text(s.t('ammo.reserve', {'n': '${hud.reserve}'})),
            ])
          else
            Text(s.t(free ? 'ammo.freeNote' : 'ammo.untracked'), style: const TextStyle(fontSize: 12)),
          if (e.selfAmmo(w)) Text(s.t('ammo.selfNote'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          if (family != null) ...[
            const Divider(),
            Text(s.t('ammo.special'), style: const TextStyle(fontWeight: FontWeight.w600)),
            for (final m in magic)
              ListTile(
                key: Key('ammo-magic-${m['id']}'),
                dense: true,
                leading: itemIconWidget(m, size: 24),
                title: Text('${s.pick(m['name'])} ×${m['qty'] ?? 1}'),
              ),
            Text(s.t(magic.isEmpty ? 'ammo.noMagic' : 'ammo.magicHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ],
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.close')))],
    );
  }
}

/// Contador de munição ao lado do relógio do turno: carregado/máximo em
/// destaque e a reserva embaixo (∞ quando a arma não gasta munição comum).
class AmmoCounter extends StatelessWidget {
  const AmmoCounter({super.key, required this.family, required this.hud, required this.tip, this.onTap});
  final String family;
  final ({int loaded, int max, int reserve})? hud;
  final String tip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final h = hud;
    final empty = h != null && h.loaded <= 0;
    final color = empty ? const Color(0xFFFF5A4A) : HubColors.gold;
    return Tooltip(
      message: h == null ? tip : s.t('ammo.counter', {'w': tip, 'c': '${h.loaded}', 'max': '${h.max}', 'r': '${h.reserve}'}),
      child: InkWell(
        key: const Key('hotbar-ammo'),
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color.withValues(alpha: 0.7)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Image.asset(ammoIcon(family), width: 18, height: 18, errorBuilder: (_, _, _) => const SizedBox.shrink()),
              const SizedBox(width: 4),
              Text(h == null ? '∞' : '${h.loaded}',
                  style: TextStyle(fontSize: 22, height: 1, fontWeight: FontWeight.w900, color: color, fontFeatures: const [FontFeature.tabularFigures()])),
              if (h != null) Text('/${h.max}', style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
            ]),
            if (h != null)
              Text(s.t('ammo.reserve', {'n': '${h.reserve}'}), style: const TextStyle(fontSize: 10, color: HubColors.textMuted)),
          ]),
        ),
      ),
    );
  }
}
