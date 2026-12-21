import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../table/table_map.dart';
import '../theme.dart';
import 'table_controller.dart';

/// Caixa inicial da seleção manual do grid: uma casa no meio da imagem.
Rect initialGridPick(TableMap m) {
  final b = m.background;
  final c = b == null ? m.pixelRect.center : b.rect.center;
  final cb = cellBox(m);
  return Rect.fromCenter(center: c, width: cb.width, height: cb.height);
}

/// Tamanho de uma casa do grid (quadrado ou hexágono) em px do mapa.
Rect cellBox(TableMap m) {
  final p = m.polygon(0, 0);
  var r = Rect.fromPoints(p.first, p.first);
  for (final q in p) {
    r = r.expandToInclude(Rect.fromPoints(q, q));
  }
  return r;
}

/// Seleção manual do grid de um mapa importado: o mestre arrasta uma casa
/// (quadrado ou hexágono) para cima de uma casa da imagem e ajusta os cantos.
/// As linhas fracas repetem a casa pela imagem inteira para conferir o
/// encaixe. Ao confirmar, o grid fica do mesmo tamanho e a imagem estica.
class GridPickOverlay extends StatelessWidget {
  const GridPickOverlay({super.key, required this.ctl, required this.transform});
  final TableController ctl;
  final TransformationController transform;

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: AnimatedBuilder(
          animation: Listenable.merge([transform, ctl]),
          builder: (context, _) {
            final box = ctl.gridPick;
            if (box == null) return const SizedBox.shrink();
            final k = 1 / transform.value.getMaxScaleOnAxis();
            final m = ctl.map;
            final s = context.strings;
            void set(Rect r) {
              ctl.gridPick = r;
              ctl.touch();
            }

            Widget handle(String id, Offset at, Rect Function(Rect r, Offset d) move) {
              final h = 22 * k;
              return Positioned(
                left: at.dx - h / 2,
                top: at.dy - h / 2,
                width: h,
                height: h,
                child: GestureDetector(
                  key: ValueKey('grid-pick-$id'),
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) {
                    final r = move(ctl.gridPick!, d.delta);
                    if (r.width >= 4 && r.height >= 4) set(r);
                  },
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                      border: Border.all(color: HubColors.gold, width: 2 * k),
                    ),
                  ),
                ),
              );
            }

            return Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(
                child: IgnorePointer(child: CustomPaint(painter: _GridPickPainter(map: m, box: box, k: k))),
              ),
              // Arrastar por dentro move a caixa.
              Positioned.fromRect(
                rect: box,
                child: GestureDetector(
                  key: const ValueKey('grid-pick-body'),
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) => set(ctl.gridPick!.shift(d.delta)),
                  child: const SizedBox.expand(),
                ),
              ),
              handle('tl', box.topLeft, (r, d) => Rect.fromLTRB(r.left + d.dx, r.top + d.dy, r.right, r.bottom)),
              handle('tr', box.topRight, (r, d) => Rect.fromLTRB(r.left, r.top + d.dy, r.right + d.dx, r.bottom)),
              handle('bl', box.bottomLeft, (r, d) => Rect.fromLTRB(r.left + d.dx, r.top, r.right, r.bottom + d.dy)),
              handle('br', box.bottomRight, (r, d) => Rect.fromLTRB(r.left, r.top, r.right + d.dx, r.bottom + d.dy)),
              // Confirmar / cancelar acima da caixa (tamanho fixo na tela).
              Positioned(
                left: box.center.dx,
                top: box.top - 44 * k,
                child: FractionalTranslation(
                  translation: const Offset(-0.5, 0),
                  child: Transform.scale(
                    scale: k,
                    alignment: Alignment.topCenter,
                    child: Material(
                      color: HubColors.panel.withValues(alpha: 0.95),
                      borderRadius: BorderRadius.circular(12),
                      elevation: 4,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        IconButton(
                          key: const ValueKey('grid-pick-cancel'),
                          tooltip: s.t('common.cancel'),
                          icon: const Icon(Icons.close, color: HubColors.ember),
                          onPressed: () {
                            ctl.gridPick = null;
                            ctl.touch();
                          },
                        ),
                        Text(s.t('bg.gridPickHint'), style: const TextStyle(fontSize: 12)),
                        IconButton(
                          key: const ValueKey('grid-pick-ok'),
                          tooltip: s.t('bg.gridPickApply'),
                          icon: const Icon(Icons.check, color: HubColors.gold),
                          onPressed: () {
                            m.calibrateBackground(ctl.gridPick!);
                            ctl.gridPick = null;
                            m.layersChanged();
                            ctl.save();
                          },
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ]);
          },
        ),
      );
}

class _GridPickPainter extends CustomPainter {
  _GridPickPainter({required this.map, required this.box, required this.k});
  final TableMap map;
  final Rect box;
  final double k;

  Path _shape(Rect r) {
    if (!map.hex) return Path()..addRect(r);
    // Hexágono de ponta para cima dentro da caixa.
    return Path()
      ..addPolygon([
        Offset(r.center.dx, r.top),
        Offset(r.right, r.top + r.height * 0.25),
        Offset(r.right, r.top + r.height * 0.75),
        Offset(r.center.dx, r.bottom),
        Offset(r.left, r.top + r.height * 0.75),
        Offset(r.left, r.top + r.height * 0.25),
      ], true);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final area = map.background?.rect ?? map.pixelRect;
    final ghost = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1 * k
      ..color = const Color(0xFF7FE0FF).withValues(alpha: 0.45);
    canvas.save();
    canvas.clipRect(area);
    // Repete a casa pela imagem (hex: colunas a cada largura, linhas a 3/4).
    final w = box.width, h = map.hex ? box.height * 0.75 : box.height;
    final n = ((area.width / w) * (area.height / h));
    if (n < 40000) {
      final i0 = ((area.left - box.left) / w).floor() - 1, i1 = ((area.right - box.left) / w).ceil() + 1;
      final j0 = ((area.top - box.top) / h).floor() - 1, j1 = ((area.bottom - box.top) / h).ceil() + 1;
      for (var j = j0; j <= j1; j++) {
        final odd = map.hex && j.isOdd;
        for (var i = i0; i <= i1; i++) {
          canvas.drawPath(_shape(box.shift(Offset(i * w + (odd ? w / 2 : 0), j * h))), ghost);
        }
      }
    }
    canvas.restore();
    canvas.drawPath(_shape(box), Paint()..color = HubColors.gold.withValues(alpha: 0.12));
    canvas.drawPath(
        _shape(box),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = max(1.5, 2.5 * k)
          ..color = HubColors.gold);
  }

  @override
  bool shouldRepaint(covariant _GridPickPainter old) => old.box != box || old.k != k || !identical(old.map, map);
}
