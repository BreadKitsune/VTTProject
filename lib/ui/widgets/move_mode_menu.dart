import 'package:material_ui/material_ui.dart';

import '../../combat/movement_modes.dart';
import '../../core/l10n.dart';
import '../theme.dart';
import 'action_icon.dart';

/// Menu do botão "Movimentação" da hotbar: lista os modos (andar, voar,
/// nadar, escalar, cavar) com o deslocamento e, em turnos, o que resta de
/// cada um. Trocar de modo é uma ação livre. Devolve o modo escolhido.
///
/// [squares]: deslocamento de cada modo em casas (inclui 'walk').
/// [left]: o que resta de cada modo neste turno (null na exploração).
Future<String?> pickMoveMode(
  BuildContext context, {
  required Map<String, int> squares,
  required String current,
  Map<String, int>? left,
}) {
  final s = context.strings;
  final box = context.findRenderObject() as RenderBox?;
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final origin = box?.localToGlobal(Offset.zero, ancestor: overlay) ?? Offset.zero;
  return showMenu<String>(
    context: context,
    position: RelativeRect.fromRect(origin & (box?.size ?? Size.zero), Offset.zero & overlay.size),
    items: [
      PopupMenuItem<String>(
        enabled: false,
        height: 32,
        child: Row(children: [
          const TurnResourceIcon(kind: 'free', available: true, size: 18),
          const SizedBox(width: 6),
          Text(s.t('move.switchFree'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
        ]),
      ),
      for (final MapEntry(key: mode, value: sq) in squares.entries)
        PopupMenuItem<String>(
          value: mode,
          child: Row(children: [
            ActionIcon(spec: ActionIconSpec(moveModeIcons[mode]!), kind: ActionKind.basic, size: 30),
            const SizedBox(width: 8),
            Expanded(
              child: Text(s.t('move.mode.$mode'),
                  style: TextStyle(fontWeight: mode == current ? FontWeight.w900 : FontWeight.normal)),
            ),
            Text(
              left == null ? s.t('move.squares', {'n': '$sq'}) : '${left[mode] ?? 0}/$sq',
              style: const TextStyle(fontSize: 11, color: HubColors.textMuted),
            ),
            if (mode == current) const Padding(padding: EdgeInsets.only(left: 6), child: Icon(Icons.check, size: 16)),
          ]),
        ),
    ],
  );
}
