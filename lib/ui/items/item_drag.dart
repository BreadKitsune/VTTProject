import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'item_aura.dart' show customItemIcon;
import 'item_editor.dart' show itemIcon;

/// Item arrastado do compêndio (ou dos itens da campanha) para o mapa:
/// [build] monta o item de inventário só quando solta.
class ItemDrag {
  const ItemDrag(this.build);
  final Map<String, dynamic> Function() build;
}

/// Deixa [child] arrastável para o mapa (só o mestre: [enabled]). No
/// celular, segurar e arrastar (o toque normal continua abrindo o item).
Widget itemDraggable({required bool enabled, required Map item, required Map<String, dynamic> Function() build, required Widget child}) {
  if (!enabled) return child;
  final feedback = Material(
    color: Colors.transparent,
    child: Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8), border: Border.all(color: Colors.white70)),
      alignment: Alignment.center,
      child: customItemIcon(item, 34) ?? Icon(itemIcon({'kind': item['kind'], 'tags': item['tags']}), color: Colors.white),
    ),
  );
  final data = ItemDrag(build);
  return Platform.isAndroid || Platform.isIOS
      ? LongPressDraggable<ItemDrag>(data: data, dragAnchorStrategy: pointerDragAnchorStrategy, feedback: feedback, child: child)
      : Draggable<ItemDrag>(data: data, dragAnchorStrategy: pointerDragAnchorStrategy, feedback: feedback, child: child);
}
