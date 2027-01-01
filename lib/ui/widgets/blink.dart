import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';

/// Pisca o [child] (opacidade indo e voltando) enquanto [active]: mostra o
/// que está ligado na barra lateral (José, 31/12). Parado, fica normal.
class BlinkWhen extends StatefulWidget {
  const BlinkWhen({super.key, required this.active, required this.child});
  final bool active;
  final Widget child;

  @override
  State<BlinkWhen> createState() => _BlinkWhenState();
}

class _BlinkWhenState extends State<BlinkWhen> with SingleTickerProviderStateMixin {
  static final bool _testing = Platform.environment.containsKey('FLUTTER_TEST');
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late final Animation<double> _fade = Tween<double>(begin: 1, end: 0.3).animate(CurvedAnimation(parent: _c, curve: Curves.easeInOut));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(BlinkWhen old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) _sync();
  }

  void _sync() {
    // Nos testes não pisca (a animação sem fim não deixa a tela assentar).
    if (widget.active && !_testing) {
      _c.repeat(reverse: true);
    } else {
      _c
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _fade, child: widget.child);
}
