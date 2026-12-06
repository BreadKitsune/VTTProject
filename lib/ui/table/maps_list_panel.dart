import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../table/table_map.dart';
import '../theme.dart';
import 'map_draw.dart';
import 'map_editor_panel.dart';
import 'table_controller.dart';

/// Painel do mestre: todos os mapas com miniatura e nome; o botão à
/// esquerda define o mapa ativo (só um por vez na mesa).
class MapsListPanel extends StatelessWidget {
  const MapsListPanel({super.key, required this.controller});
  final TableController controller;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final editor = MapEditorPanel(controller: controller);
        return Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(10), children: [
              for (final m in controller.maps)
                Card(
                  color: m.id == controller.activeId ? HubColors.panelLight : null,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Row(children: [
                      Tooltip(
                        message: s.t('maps.setActive'),
                        child: IconButton(
                          icon: Icon(
                            m.id == controller.activeId ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                            color: HubColors.gold,
                          ),
                          onPressed: () => controller.selectMap(m.id),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: InkWell(
                          onTap: () => controller.selectMap(m.id),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            AspectRatio(
                              aspectRatio: 16 / 9,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: RepaintBoundary(
                                  child: CustomPaint(painter: MapThumbnailPainter(m, controller.version)),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(m.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            Text(
                              '${m.width}×${m.height} · ${m.tokens.length} tokens'
                              '${m.mood != null ? ' · ${s.t('mood.${m.mood}')}' : ''}',
                              style: const TextStyle(fontSize: 11, color: HubColors.textMuted),
                            ),
                          ]),
                        ),
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => editor.mapSettings(context, create: true),
                  icon: const Icon(Icons.add),
                  label: Text(s.t('table.newMap')),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => editor.mapSettings(context),
                icon: const Icon(Icons.tune),
                label: Text(s.t('table.mapSettings')),
              ),
            ]),
          ),
        ]);
      },
    );
  }
}

/// Miniatura do mapa: só as cores dos tiles e os tokens como pontos.
class MapThumbnailPainter extends CustomPainter {
  MapThumbnailPainter(this.map, this.version);
  final TableMap map;
  final int version;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF14111A));
    final cell = (size.width / map.width) < (size.height / map.height)
        ? size.width / map.width
        : size.height / map.height;
    final off = Offset((size.width - cell * map.width) / 2, (size.height - cell * map.height) / 2);
    final paint = Paint();
    for (var y = 0; y < map.height; y++) {
      for (var x = 0; x < map.width; x++) {
        final t = map.tileAt(x, y);
        if (t == null) continue;
        paint.color = Color(t.color);
        canvas.drawRect(Rect.fromLTWH(off.dx + x * cell, off.dy + y * cell, cell + 0.5, cell + 0.5), paint);
      }
    }
    // Chão e muros desenhados (cores médias, sem texturas).
    if (map.floors.isNotEmpty || map.walls.isNotEmpty || map.liquids.isNotEmpty) {
      canvas.save();
      canvas.translate(off.dx, off.dy);
      canvas.scale(cell / TableMap.cell);
      for (final f in map.floors) {
        paintFloorShape(canvas, f,
            override: Paint()..color = f.tile.isEmpty ? const Color(0xFF14111A) : Color(tileDef(f.tile)?.color ?? 0xFF777777));
      }
      // Líquidos: cor média de cada corpo (borracha recorta).
      for (final b in map.liquids) {
        canvas.saveLayer(b.bounds.inflate(4), Paint());
        for (final part in b.parts) {
          paintFloorShape(canvas, part,
              override: part.tile.isEmpty
                  ? (Paint()..blendMode = BlendMode.clear)
                  : (Paint()..color = Color(tileDef(b.tile)?.color ?? 0xFF2B5C8A).withValues(alpha: tileDef(b.tile)?.opacity ?? 1)));
        }
        canvas.restore();
      }
      final wp = Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0xFF1A1718);
      for (final w in map.walls) {
        wp.strokeWidth = w.width * 1.5;
        final pts = w.path;
        for (var i = 0; i + 1 < pts.length; i++) {
          canvas.drawLine(pts[i], pts[i + 1], wp);
        }
      }
      canvas.restore();
    }
    // Relevo: mais claro em cima, mais escuro embaixo, abismo preto.
    if (map.hasRelief) {
      for (var y = 0; y < map.height; y++) {
        for (var x = 0; x < map.width; x++) {
          final e = map.topLevel(x, y);
          if (e == 0) continue;
          paint.color = e <= -4
              ? const Color(0xFF040305)
              : (e > 0 ? Colors.white.withValues(alpha: 0.07 * e) : Colors.black.withValues(alpha: 0.15 * -e));
          canvas.drawRect(Rect.fromLTWH(off.dx + x * cell, off.dy + y * cell, cell + 0.5, cell + 0.5), paint);
        }
      }
    }
    for (final t in map.tokens) {
      canvas.drawCircle(off + Offset((t.x + 0.5) * cell, (t.y + 0.5) * cell), (cell * 0.4).clamp(1.5, 8),
          Paint()..color = Color(t.color));
    }
  }

  @override
  bool shouldRepaint(covariant MapThumbnailPainter old) => old.version != version || !identical(old.map, map);
}
