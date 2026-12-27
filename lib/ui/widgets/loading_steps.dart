import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Janela de carregamento com etapas: mostra o que está sendo carregado
/// (✓ feito, ⟳ agora, ○ depois) enquanto as etapas rodam.
class LoadingSteps {
  LoadingSteps._(this._nav, this._steps);

  final NavigatorState _nav;
  final ValueNotifier<List<(String, int)>> _steps;
  bool _closed = false;

  /// Abre a janela com o título, o subtítulo e as etapas (todas "depois").
  static Future<LoadingSteps> show(BuildContext context, {required String title, String? subtitle, required List<String> steps}) async {
    final notifier = ValueNotifier<List<(String, int)>>([for (final s in steps) (s, 0)]);
    final loader = LoadingSteps._(Navigator.of(context), notifier);
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PopScope(
        canPop: false,
        child: AlertDialog(
          key: const ValueKey('loading-steps'),
          title: Row(children: [
            const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4)),
            const SizedBox(width: 12),
            Expanded(child: Text(title, overflow: TextOverflow.ellipsis)),
          ]),
          content: SizedBox(
            width: 340,
            child: ValueListenableBuilder<List<(String, int)>>(
              valueListenable: notifier,
              builder: (_, list, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (subtitle != null) ...[
                    Text(subtitle, style: const TextStyle(color: HubColors.textMuted, fontSize: 13)),
                    const SizedBox(height: 10),
                  ],
                  for (final (label, state) in list)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Row(children: [
                        Icon(
                          switch (state) { 2 => Icons.check_circle, 1 => Icons.autorenew, _ => Icons.radio_button_unchecked },
                          size: 16,
                          color: switch (state) { 2 => HubColors.gold, 1 => Colors.white, _ => Colors.white38 },
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(label,
                              style: TextStyle(fontSize: 13, fontWeight: state == 1 ? FontWeight.w700 : FontWeight.normal, color: state == 0 ? Colors.white54 : null)),
                        ),
                      ]),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
    // Deixa a janela aparecer antes do trabalho pesado começar.
    await Future<void>.delayed(const Duration(milliseconds: 60));
    return loader;
  }

  /// Roda a etapa [i] marcando-a como atual e depois como feita. Um erro na
  /// etapa não trava o carregamento (cada etapa já tem o seu plano B).
  Future<T?> step<T>(int i, Future<T> Function() work) async {
    _set(i, 1);
    await Future<void>.delayed(const Duration(milliseconds: 16));
    T? out;
    try {
      out = await work();
    } catch (_) {}
    _set(i, 2);
    return out;
  }

  void _set(int i, int state) {
    final l = [..._steps.value];
    if (i < 0 || i >= l.length) return;
    l[i] = (l[i].$1, state);
    _steps.value = l;
  }

  /// Fecha a janela (uma vez só).
  void close() {
    if (_closed) return;
    _closed = true;
    if (_nav.mounted && _nav.canPop()) _nav.pop();
  }
}
