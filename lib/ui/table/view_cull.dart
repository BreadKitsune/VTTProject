import 'package:material_ui/material_ui.dart';

import '../widgets/turn_clock.dart' show ClockTick;

/// O que está na tela: retângulo da mesa (coordenadas do mapa) visível pela
/// vista atual. Camadas animadas usam isto para não desenhar (nem animar) o
/// que está fora da tela.
class TableViewport {
  TableViewport(this.transform);
  final TransformationController transform;

  /// Tamanho da área da mesa na tela (atualizado no layout).
  Size size = Size.zero;

  /// Retângulo visível em coordenadas do mapa, com uma folga de [margin].
  /// Antes do primeiro layout, `null` (desenha tudo).
  Rect? scene({double margin = 48}) {
    if (size.isEmpty) return null;
    return MatrixUtils.inverseTransformRect(transform.value, Offset.zero & size).inflate(margin);
  }
}

/// Batida de animação (~30 por segundo) que só corre enquanto [wanted] diz
/// que há algo animado na tela. É reavaliada quando a vista muda (arrastar,
/// ampliar) e em [recheck].
class GatedTick extends ChangeNotifier {
  GatedTick(this.view, this.wanted) {
    view.addListener(_check);
  }
  final Listenable view;
  bool Function() wanted;
  bool _on = false;
  int _n = 0;
  bool _disposed = false;

  bool get running => _on;

  void _tick() => notifyListeners();

  void _check() {
    if (_disposed) return;
    final w = _n > 0 && wanted();
    if (w == _on) return;
    _on = w;
    if (w) {
      ClockTick.instance.addListener(_tick);
      notifyListeners(); // um quadro já com a animação no ponto certo
    } else {
      ClockTick.instance.removeListener(_tick);
    }
  }

  void recheck() => _check();

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _n++;
    _check();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (_n > 0) _n--;
    _check();
  }

  @override
  void dispose() {
    _disposed = true;
    view.removeListener(_check);
    if (_on) ClockTick.instance.removeListener(_tick);
    _on = false;
    super.dispose();
  }
}
