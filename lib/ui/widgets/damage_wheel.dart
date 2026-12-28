import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../theme.dart';
import 'damage_icons.dart';

/// Seletor radial do tipo de dano (José, 28/12), como o anel do token: os
/// tipos em círculo em volta de [at] (posição global) e o "Dano Genérico"
/// no meio. Devolve o tipo, '' para genérico, ou null se cancelar (toque
/// fora ou botão direito).
Future<String?> showDamageTypeWheel(BuildContext context, {required Offset at, required Map types}) {
  return showGeneralDialog<String>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.tr('common.cancel'),
    barrierColor: Colors.black38,
    transitionDuration: const Duration(milliseconds: 160),
    pageBuilder: (ctx, _, _) => _DamageWheel(at: at, types: types),
    transitionBuilder: (ctx, anim, _, child) => ScaleTransition(
      scale: CurvedAnimation(parent: anim, curve: Curves.easeOutBack),
      alignment: Alignment.topLeft,
      child: child,
    ),
  );
}

class _DamageWheel extends StatelessWidget {
  const _DamageWheel({required this.at, required this.types});
  final Offset at;
  final Map types;

  static const _button = 44.0;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final keys = [for (final k in types.keys) '$k'];
    final radius = max(70.0, keys.length * (_button + 8) / (2 * pi));
    final size = MediaQuery.sizeOf(context);
    // Mantém o círculo inteiro na tela.
    final c = Offset(
      at.dx.clamp(radius + _button, max(radius + _button, size.width - radius - _button)),
      at.dy.clamp(radius + _button, max(radius + _button, size.height - radius - _button)),
    );
    Widget button(String? type, Offset pos, {bool center = false}) {
      final label = type == null ? s.t('dmgw.generic') : damageLabel(s, types, type);
      final d = center ? _button + 18 : _button;
      return Positioned(
        left: pos.dx - d / 2,
        top: pos.dy - d / 2,
        child: Tooltip(
          message: label,
          child: Material(
            key: ValueKey('dmg-wheel-${type ?? 'generic'}'),
            color: center ? HubColors.ember : const Color(0xEE1A1A24),
            shape: const CircleBorder(side: BorderSide(color: HubColors.gold, width: 1.5)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => Navigator.pop(context, type ?? ''),
              child: SizedBox(
                width: d,
                height: d,
                child: Center(
                  child: center
                      ? Text(s.t('dmgw.genericShort'),
                          textAlign: TextAlign.center, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: Colors.white))
                      : damageIconAsset(type) != null
                          ? DamageTypeIcon(type, size: d * 0.62)
                          : Text(label.substring(0, min(3, label.length)),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: HubColors.gold)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Listener(
      // Botão direito em qualquer lugar cancela.
      onPointerDown: (e) {
        if (e.kind == PointerDeviceKind.mouse && (e.buttons & kSecondaryMouseButton) != 0) Navigator.pop(context);
      },
      child: Stack(children: [
        Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: () => Navigator.pop(context))),
        Positioned(
          left: c.dx - 120,
          top: c.dy - radius - _button - 28,
          width: 240,
          child: Text(s.t('dmgw.title'),
              textAlign: TextAlign.center,
              style: const TextStyle(color: HubColors.gold, fontWeight: FontWeight.w800, shadows: [Shadow(blurRadius: 4)])),
        ),
        for (var i = 0; i < keys.length; i++)
          button(keys[i], c + Offset(sin(2 * pi * i / keys.length), -cos(2 * pi * i / keys.length)) * radius),
        button(null, c, center: true),
      ]),
    );
  }
}
