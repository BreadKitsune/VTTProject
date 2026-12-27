import '../core/identity.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../rules/character.dart';
import '../rules/rest_rules.dart';
import 'theme.dart';

/// Ícone "Zzz" do descanso (barra lateral).
class ZzzIcon extends StatelessWidget {
  const ZzzIcon({super.key, this.color = HubColors.gold, this.size = 24});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(children: [
          for (final (i, f) in const [0.42, 0.34, 0.27].indexed)
            Positioned(
              left: size * (0.05 + i * 0.3),
              top: size * (0.48 - i * 0.24),
              child: Text('Z',
                  style: TextStyle(
                    fontSize: size * f,
                    height: 1,
                    fontWeight: FontWeight.w900,
                    color: color,
                  )),
            ),
        ]),
      );
}

/// Nomes de quem pediu (os pedidos guardam o ID do jogador).
String _names(AppStrings s, List<String> ids) {
  final names = ids.map(PlayerNames.of).toList();
  if (names.length <= 1) return names.join();
  return '${names.sublist(0, names.length - 1).join(', ')} ${s.t('rest.and')} ${names.last}';
}

/// Pedido de descanso na tela de todos: quem pediu e quantos são.
class RestBanner extends StatelessWidget {
  const RestBanner({
    super.key,
    required this.requests,
    required this.present,
    required this.isDm,
    required this.me,
    required this.onJoin,
    required this.onAccept,
    required this.onReject,
  });

  final List<String> requests;

  /// Jogadores com personagem no jogo (quem descansaria).
  final List<String> present;
  final bool isDm;
  final String me;
  final ValueChanged<bool> onJoin;
  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final mine = requests.contains(me);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Material(
        color: HubColors.panel.withValues(alpha: 0.95),
        borderRadius: BorderRadius.circular(12),
        elevation: 6,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFF9FB8FF).withValues(alpha: 0.8)),
          ),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const ZzzIcon(color: Color(0xFF9FB8FF), size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(s.t('rest.requestTitle'), style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF9FB8FF))),
              ),
            ]),
            const SizedBox(height: 4),
            Text(
              s.t(requests.length == 1 ? 'rest.wantsOne' : 'rest.wantsMany', {
                'names': _names(s, requests),
                'n': '${requests.length}',
                'total': '${present.length}',
              }),
              key: const ValueKey('rest-banner-text'),
            ),
            Text(s.t('rest.suppliesNote'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              if (isDm) ...[
                FilledButton.icon(
                  key: const ValueKey('rest-accept'),
                  onPressed: onAccept,
                  icon: const Icon(Icons.check, size: 18),
                  label: Text(s.t('rest.accept')),
                ),
                OutlinedButton(key: const ValueKey('rest-reject'), onPressed: onReject, child: Text(s.t('rest.reject'))),
              ] else
                mine
                    ? OutlinedButton(key: const ValueKey('rest-leave'), onPressed: () => onJoin(false), child: Text(s.t('rest.leave')))
                    : FilledButton(key: const ValueKey('rest-join'), onPressed: () => onJoin(true), child: Text(s.t('rest.join'))),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Janela do ícone Zzz. Jogador: pedir/cancelar o descanso. Mestre: aceitar
/// o pedido, forçar com suprimentos, sem suprimentos ou supremo.
Future<void> showRestDialog(
  BuildContext context, {
  required bool isDm,
  required bool exploration,
  required String me,
  required List<String> requests,
  required List<Character> participants,
  required List<Character> mine,
  required ValueChanged<bool> onRequest,
  required ValueChanged<RestKind> onRest,
  ValueChanged<Character>? onSolo,
  List<Character> shortRestFor = const [],
  ValueChanged<Character>? onShortRest,
}) {
  final s = context.strings;
  Widget who(Character c) {
    final n = suppliesOf(c);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.backpack_outlined, color: n > 0 ? HubColors.gold : HubColors.ember),
      title: Text(isDm ? '${c.name} (${PlayerNames.of(c.owner)})' : c.name),
      subtitle: Text(n > 0 ? s.t('rest.supplies', {'n': '$n'}) : s.t('rest.noSupplies'),
          style: TextStyle(color: n > 0 ? HubColors.textMuted : HubColors.ember)),
    );
  }

  return showDialog<void>(
    context: context,
    builder: (ctx) {
      void go(VoidCallback f) {
        Navigator.pop(ctx);
        f();
      }

      final asked = requests.contains(me);
      return AlertDialog(
        title: Row(children: [const ZzzIcon(), const SizedBox(width: 10), Text(s.t('side.rest'))]),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(s.t(isDm ? 'rest.dmHint' : 'rest.playerHint'), style: const TextStyle(height: 1.35)),
              if (!exploration)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(s.t('rest.explorationOnly'), style: const TextStyle(color: HubColors.ember)),
                ),
              const SizedBox(height: 8),
              Text(s.t(isDm ? 'rest.present' : 'rest.mine'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
              if ((isDm ? participants : mine).isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(s.t(isDm ? 'rest.nobody' : 'rest.noCharacter'), style: const TextStyle(color: HubColors.textMuted)),
                ),
              for (final c in isDm ? participants : mine) who(c),
              // Regra de casa "Descanso individual": cada um gasta o seu.
              if (onSolo != null && !isDm)
                for (final c in mine)
                  _option(
                    key: 'rest-solo-${c.id}',
                    icon: Icons.local_fire_department_outlined,
                    title: s.t('rest.solo', {'name': c.name}),
                    subtitle: s.t('rest.soloHint'),
                    onTap: exploration && suppliesOf(c) > 0 ? () => go(() => onSolo(c)) : null,
                  ),
              // Descanso curto (10 minutos): individual, sem o mestre aprovar.
              if (onShortRest != null && shortRestFor.isNotEmpty) ...[
                const Divider(),
                Text(s.t('rest.short'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
                Text(s.t('rest.shortHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted, height: 1.3)),
                for (final c in shortRestFor)
                  _option(
                    key: 'rest-short-${c.id}',
                    icon: Icons.coffee_outlined,
                    title: s.t('rest.shortOne', {'name': c.name}),
                    subtitle: s.t('rest.shortOneHint'),
                    onTap: exploration ? () => go(() => onShortRest(c)) : null,
                  ),
              ],
              if (isDm && requests.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(s.t('rest.pending', {'names': _names(s, requests)}), style: const TextStyle(color: Color(0xFF9FB8FF))),
                ),
              if (isDm) ...[
                const Divider(),
                if (requests.isNotEmpty)
                  _option(
                    key: 'rest-do-accept',
                    icon: Icons.check_circle_outline,
                    title: s.t('rest.accept'),
                    subtitle: s.t('rest.acceptHint'),
                    onTap: exploration && participants.isNotEmpty ? () => go(() => onRest(RestKind.supplies)) : null,
                  ),
                _option(
                  key: 'rest-do-supplies',
                  icon: Icons.backpack_outlined,
                  title: s.t('rest.forceSupplies'),
                  subtitle: s.t('rest.forceSuppliesHint'),
                  onTap: exploration && participants.isNotEmpty ? () => go(() => onRest(RestKind.supplies)) : null,
                ),
                _option(
                  key: 'rest-do-free',
                  icon: Icons.bedtime_outlined,
                  title: s.t('rest.free'),
                  subtitle: s.t('rest.freeHint'),
                  onTap: exploration && participants.isNotEmpty ? () => go(() => onRest(RestKind.free)) : null,
                ),
                _option(
                  key: 'rest-do-supreme',
                  icon: Icons.auto_awesome,
                  title: s.t('rest.supreme'),
                  subtitle: s.t('rest.supremeHint'),
                  onTap: () => go(() => onRest(RestKind.supreme)),
                ),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
          if (!isDm)
            FilledButton.icon(
              key: const ValueKey('rest-request'),
              onPressed: exploration && (asked || mine.isNotEmpty) ? () => go(() => onRequest(!asked)) : null,
              icon: asked ? const Icon(Icons.close) : const ZzzIcon(color: Colors.black, size: 18),
              label: Text(s.t(asked ? 'rest.leave' : 'rest.request')),
            ),
        ],
      );
    },
  );
}

Widget _option({required String key, required IconData icon, required String title, required String subtitle, VoidCallback? onTap}) =>
    ListTile(
      key: ValueKey(key),
      enabled: onTap != null,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: onTap == null ? HubColors.textMuted : HubColors.gold),
      title: Text(title),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      onTap: onTap,
    );
