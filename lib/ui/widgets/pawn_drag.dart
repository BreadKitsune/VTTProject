import 'package:material_ui/material_ui.dart';

import '../table/table_view.dart' show PawnIcon;
import '../theme.dart';

/// Celular (José, 30/12): peão ao lado dos três pontos das fichas e dos
/// monstros para o mestre arrastar o token até o mapa. Enquanto arrasta, a
/// mesa aparece por baixo dos painéis ([dragging]).
class PawnDragHandle<T extends Object> extends StatelessWidget {
  const PawnDragHandle({super.key, required this.data, required this.feedback, required this.tooltip});
  final T data;
  final Widget feedback;
  final String tooltip;

  /// Algum peão sendo arrastado (a tela da campanha esconde o painel).
  static final dragging = ValueNotifier<bool>(false);

  /// Toque no peão (celular): escolhe o token e o próximo toque no mapa o
  /// põe lá (a tela da campanha liga isto à mesa).
  static void Function(Object data)? pick;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Draggable<T>(
          data: data,
          dragAnchorStrategy: pointerDragAnchorStrategy,
          feedback: feedback,
          onDragStarted: () => dragging.value = true,
          onDragEnd: (_) => dragging.value = false,
          child: GestureDetector(
            onTap: () => pick?.call(data),
            child: const SizedBox(width: 36, height: 36, child: Center(child: PawnIcon(size: 22, color: HubColors.gold))),
          ),
        ),
      );
}
