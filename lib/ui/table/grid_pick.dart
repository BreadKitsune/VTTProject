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
                            m.calibrateBackground(ctl.gridPick!, centered: ctl.gridCenter);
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

/// Pergunta antes de desenhar a casa do grid (José, 27/12): true = o grid
/// se centraliza na casa desenhada; false = parte do canto superior esquerdo
/// da imagem; null = cancelou. Nos dois casos as casas que a imagem corta
/// na borda ficam bloqueadas para os tokens.
Future<bool?> askGridCenter(BuildContext context) {
  final s = context.strings;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('bg.centerAsk')),
      content: Text(s.t('bg.centerAskHint')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
        TextButton(key: const ValueKey('grid-center-no'), onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.no'))),
        FilledButton(key: const ValueKey('grid-center-yes'), onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.yes'))),
      ],
    ),
  );
}

/// Ao importar um mapa: grid comum (quadrados) ou grid invisível (movimento
/// sem grid, com escala em pixels por distância). true = sem grid.
Future<bool?> askGridMode(BuildContext context) {
  final s = context.strings;
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.t('bg.gridModeAsk')),
      content: Text(s.t('bg.gridModeHint')),
      actions: [
        TextButton(
          key: const ValueKey('grid-mode-grid'),
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(s.t('bg.gridModeGrid')),
        ),
        FilledButton(
          key: const ValueKey('grid-mode-free'),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(s.t('bg.gridModeFree')),
        ),
      ],
    ),
  );
}

/// Escala do modo sem grid: "N pixels da imagem = D metros (ou pés)".
/// Aplica no mapa e devolve se o mestre confirmou.
Future<bool> askFreeScale(BuildContext context, TableMap m) async {
  final s = context.strings;
  final px = TextEditingController(text: _num(m.freePx));
  final dist = TextEditingController(text: _num(m.freeDist));
  var unit = m.freeUnit;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(scrollable: true,
        title: Text(s.t('bg.freeScale')),
        content: SizedBox(
          width: 360,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.t('bg.freeScaleHint'), style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 10),
            FreeScaleFields(px: px, dist: dist, unit: unit, onUnit: (u) => set(() => unit = u)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
          FilledButton(key: const ValueKey('free-scale-ok'), onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.confirm'))),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  return setFreeScale(m, px.text, dist.text, unit);
}

/// Lê os campos da escala sem grid e aplica (falso se algum número é inválido).
bool setFreeScale(TableMap m, String px, String dist, String unit) {
  final p = double.tryParse(px.replaceAll(',', '.')), d = double.tryParse(dist.replaceAll(',', '.'));
  if (p == null || d == null || p <= 0 || d <= 0) return false;
  m
    ..gridless = true
    ..freePx = p
    ..freeDist = d
    ..freeUnit = unit;
  if (m.background != null) m.applyFreeScale();
  m.layersChanged();
  return true;
}

String _num(double v) => v == v.roundToDouble() ? '${v.round()}' : '$v';

/// "[px] pixels = [dist] [m|pés]": campos da escala sem grid.
class FreeScaleFields extends StatelessWidget {
  const FreeScaleFields({super.key, required this.px, required this.dist, required this.unit, required this.onUnit, this.onSubmit});
  final TextEditingController px, dist;
  final String unit;
  final ValueChanged<String> onUnit;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    const kb = TextInputType.numberWithOptions(decimal: true);
    return Row(children: [
      Expanded(
        child: TextField(
          key: const ValueKey('free-px'),
          controller: px,
          keyboardType: kb,
          decoration: InputDecoration(labelText: s.t('bg.freePx'), isDense: true),
          onSubmitted: (_) => onSubmit?.call(),
        ),
      ),
      const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Text('=')),
      Expanded(
        child: TextField(
          key: const ValueKey('free-dist'),
          controller: dist,
          keyboardType: kb,
          decoration: InputDecoration(labelText: s.t('bg.freeDist'), isDense: true),
          onSubmitted: (_) => onSubmit?.call(),
        ),
      ),
      const SizedBox(width: 6),
      DropdownButton<String>(
        key: const ValueKey('free-unit'),
        value: unit,
        items: [
          DropdownMenuItem(value: 'm', child: Text(s.t('bg.unitM'))),
          DropdownMenuItem(value: 'ft', child: Text(s.t('bg.unitFt'))),
        ],
        onChanged: (v) => onUnit(v ?? 'm'),
      ),
    ]);
  }
}
