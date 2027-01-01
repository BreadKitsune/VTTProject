import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/menu_music.dart';
import '../core/platform.dart' show phoneLayout;
import '../saves/save_repository.dart';
import 'game_select_screen.dart';
import 'sheet_editor_screen.dart';
import 'theme.dart';
import 'widgets/campaign_thumb.dart';
import 'widgets/confirm.dart';
import 'widgets/hub_widgets.dart';

/// "Iniciar jogo": criar mesa nova, carregar uma salva ou jogo rápido.
class StartGameScreen extends StatelessWidget {
  const StartGameScreen({super.key, this.music});

  final MenuMusic? music;

  /// Jogo rápido (José, 30/12): módulos sem mesa (Editor de fichas).
  void _quick(BuildContext context) => Navigator.push(context, fadeRoute(const QuickPlayScreen()));

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    Widget big(String key, IconData icon, String title, String hint, Widget page, {Size? notch, bool notchLeft = false}) => _BigOption(
          key: ValueKey(key),
          icon: icon,
          title: title,
          hint: hint,
          onTap: () => Navigator.push(context, fadeRoute(page)),
          notch: notch,
          notchLeft: notchLeft,
        );
    return HubScaffold(
      title: s.t('menu.start'),
      maxWidth: 980,
      child: LayoutBuilder(builder: (context, c) {
        List<Widget> options({Size? notch}) => [
              big('start-new', Icons.add_box_outlined, s.t('start.new'), s.t('start.newHint'), GameSelectScreen(music: music), notch: notch),
              big('start-load', Icons.history_edu, s.t('start.load'), s.t('start.loadHint'), LoadGameScreen(music: music), notch: notch, notchLeft: true),
            ];
        final narrow = c.maxWidth < 640;
        final opts = options();
        final quick = MenuButton(
          key: const ValueKey('start-quick'),
          icon: Icons.bolt,
          label: s.t('start.quick'),
          onPressed: () => _quick(context),
        );
        // Celular deitado (José, 30/12): os dois cartões como teclas Enter
        // viradas uma para a outra e o Jogo rápido no vão de baixo, no meio.
        if (phoneLayout && !narrow) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: LayoutBuilder(builder: (context, box) {
              const gap = 16.0, qh = 56.0, margin = 10.0;
              final h = box.maxHeight.isFinite ? box.maxHeight.clamp(200.0, 320.0) : 300.0;
              final w = box.maxWidth;
              final qw = (w * 0.34).clamp(220.0, 300.0);
              final cardW = (w - gap) / 2;
              final notch = Size(qw / 2 - gap / 2 + margin, qh + margin);
              final cards = options(notch: notch);
              return Align(
                alignment: Alignment.topCenter,
                child: SizedBox(
                  height: h,
                  child: Stack(children: [
                    Positioned(left: 0, top: 0, width: cardW, height: h, child: cards[0]),
                    Positioned(right: 0, top: 0, width: cardW, height: h, child: cards[1]),
                    Positioned(left: (w - qw) / 2, width: qw, bottom: 0, height: qh, child: quick),
                  ]),
                ),
              );
            }),
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(children: [
            if (narrow)
              ...[for (final o in opts) Padding(padding: const EdgeInsets.only(bottom: 14), child: SizedBox(height: 200, child: o))]
            else
              SizedBox(
                height: 300,
                child: Row(children: [
                  Expanded(child: opts[0]),
                  const SizedBox(width: 20),
                  Expanded(child: opts[1]),
                ]),
              ),
            const SizedBox(height: 22),
            SizedBox(width: 280, child: quick),
          ]),
        );
      }),
    );
  }
}

class _BigOption extends StatelessWidget {
  const _BigOption({super.key, required this.icon, required this.title, required this.hint, required this.onTap, this.notch, this.notchLeft = false});

  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;

  /// Recorte no canto de baixo voltado para o meio (vão do Jogo rápido).
  final Size? notch;
  final bool notchLeft;

  Widget _content(double iconSize, double titleSize) => Column(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: iconSize, color: HubColors.gold),
        SizedBox(height: iconSize * 0.22),
        Text(title, textAlign: TextAlign.center, style: TextStyle(fontFamily: headingFont, fontSize: titleSize, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Text(hint, textAlign: TextAlign.center, style: const TextStyle(color: HubColors.textMuted)),
      ]);

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
        shape: notch == null ? null : _NotchedBorder(notch!, left: notchLeft, side: BorderSide(color: HubColors.gold.withValues(alpha: 0.25))),
        child: InkWell(
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [HubColors.arcane.withValues(alpha: 0.35), Colors.transparent],
              ),
            ),
            padding: notch == null ? const EdgeInsets.all(20) : EdgeInsets.fromLTRB(14, 10, 14, 6 + notch!.height),
            child: notch == null
                ? _content(64, 24)
                // Celular: encolhe o conteúdo para caber acima do vão.
                : LayoutBuilder(
                    builder: (context, box) => FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(width: box.maxWidth, child: _content(44, 20)),
                    ),
                  ),
          ),
        ),
      );
}

/// Retângulo arredondado com um recorte no canto de baixo (esquerdo ou
/// direito): o formato de tecla Enter dos cartões no celular.
class _NotchedBorder extends ShapeBorder {
  const _NotchedBorder(this.notch, {required this.left, this.side = BorderSide.none, this.radius = 14});

  final Size notch;
  final bool left;
  final BorderSide side;
  final double radius;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.width);

  Path _path(Rect r) {
    final rr = radius, nr = radius * 0.6;
    final nw = notch.width.clamp(0.0, r.width - 2 * rr), nh = notch.height.clamp(0.0, r.height - 2 * rr);
    final p = Path();
    if (!left) {
      // Recorte no canto de baixo à direita.
      p
        ..moveTo(r.left + rr, r.top)
        ..lineTo(r.right - rr, r.top)
        ..arcToPoint(Offset(r.right, r.top + rr), radius: Radius.circular(rr))
        ..lineTo(r.right, r.bottom - nh - nr)
        ..arcToPoint(Offset(r.right - nr, r.bottom - nh), radius: Radius.circular(nr))
        ..lineTo(r.right - nw + nr, r.bottom - nh)
        ..arcToPoint(Offset(r.right - nw, r.bottom - nh + nr), radius: Radius.circular(nr), clockwise: false)
        ..lineTo(r.right - nw, r.bottom - nr)
        ..arcToPoint(Offset(r.right - nw - nr, r.bottom), radius: Radius.circular(nr))
        ..lineTo(r.left + rr, r.bottom)
        ..arcToPoint(Offset(r.left, r.bottom - rr), radius: Radius.circular(rr))
        ..lineTo(r.left, r.top + rr)
        ..arcToPoint(Offset(r.left + rr, r.top), radius: Radius.circular(rr));
    } else {
      // Espelho: recorte no canto de baixo à esquerda.
      p
        ..moveTo(r.right - rr, r.top)
        ..lineTo(r.left + rr, r.top)
        ..arcToPoint(Offset(r.left, r.top + rr), radius: Radius.circular(rr), clockwise: false)
        ..lineTo(r.left, r.bottom - nh - nr)
        ..arcToPoint(Offset(r.left + nr, r.bottom - nh), radius: Radius.circular(nr), clockwise: false)
        ..lineTo(r.left + nw - nr, r.bottom - nh)
        ..arcToPoint(Offset(r.left + nw, r.bottom - nh + nr), radius: Radius.circular(nr))
        ..lineTo(r.left + nw, r.bottom - nr)
        ..arcToPoint(Offset(r.left + nw + nr, r.bottom), radius: Radius.circular(nr), clockwise: false)
        ..lineTo(r.right - rr, r.bottom)
        ..arcToPoint(Offset(r.right, r.bottom - rr), radius: Radius.circular(rr), clockwise: false)
        ..lineTo(r.right, r.top + rr)
        ..arcToPoint(Offset(r.right - rr, r.top), radius: Radius.circular(rr), clockwise: false);
    }
    return p..close();
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect.deflate(side.width));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(_path(rect.deflate(side.width / 2)), side.toPaint());
  }

  @override
  ShapeBorder scale(double t) => _NotchedBorder(notch * t, left: left, side: side.scale(t), radius: radius * t);
}

/// Mesas salvas: imagem, nome, última abertura e jogadores que já entraram.
class LoadGameScreen extends StatefulWidget {
  const LoadGameScreen({super.key, this.music, this.saves});

  final MenuMusic? music;

  /// Pasta dos saves (testes usam uma temporária).
  final SaveRepository? saves;

  @override
  State<LoadGameScreen> createState() => _LoadGameScreenState();
}

class _LoadGameScreenState extends State<LoadGameScreen> {
  late final SaveRepository _saves = widget.saves ?? SaveRepository();
  late Future<List<(SaveGame, File?)>> _list = _load();

  Future<List<(SaveGame, File?)>> _load() async => [
        for (final s in await _saves.list()) (s, await _saves.thumbFile(s)),
      ];

  void _refresh() => setState(() => _list = _load());

  static String _fmt(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _delete(SaveGame s) async {
    final str = context.strings;
    final ok = await confirmDialog(
      context,
      title: str.t('saves.delete'),
      message: str.t('saves.deleteConfirm', {'name': s.campaignName}),
      confirm: str.t('saves.delete'),
      danger: true,
      confirmKey: const ValueKey('save-delete-ok'),
    );
    if (!ok) return;
    await _saves.delete(s);
    if (mounted) _refresh();
  }

  Future<void> _open(SaveGame save) async {
    final str = context.strings;
    final ok = await confirmDialog(
      context,
      title: str.t('load.confirmTitle'),
      message: str.t('load.confirm', {'name': save.campaignName}),
      confirm: str.t('load.open'),
      confirmKey: const ValueKey('save-load-ok'),
    );
    if (!ok || !mounted) return;
    await openCampaign(context, widget.music, _saves, save);
    if (mounted) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return HubScaffold(
      title: s.t('start.load'),
      maxWidth: 1000,
      child: FutureBuilder<List<(SaveGame, File?)>>(
        future: _list,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final list = snap.data ?? const [];
          if (list.isEmpty) {
            return Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.inventory_2_outlined, size: 56, color: HubColors.textMuted),
                const SizedBox(height: 12),
                Text(s.t('saves.none')),
                const SizedBox(height: 18),
                FilledButton.icon(
                  key: const ValueKey('load-back'),
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(Icons.arrow_back),
                  label: Text(s.t('load.back')),
                ),
              ]),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Wrap(spacing: 14, runSpacing: 14, children: [
                for (final (save, thumb) in list)
                  SizedBox(
                    width: 300,
                    child: Card(
                      key: ValueKey('save-${save.id}'),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _open(save),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            CampaignThumb(systemId: save.systemId, file: thumb, size: 92),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(save.campaignName,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                Text('${save.systemSnapshot['shortName'] ?? save.systemId}',
                                    style: const TextStyle(color: HubColors.textMuted, fontSize: 12)),
                                const SizedBox(height: 6),
                                Text(s.t('load.lastOpened', {'date': _fmt(save.lastOpenedAt ?? save.updatedAt)}),
                                    style: const TextStyle(fontSize: 12)),
                                Text(s.t('load.players', {'n': '${save.knownPlayers}'}), style: const TextStyle(fontSize: 12)),
                              ]),
                            ),
                            IconButton(
                              key: ValueKey('save-delete-${save.id}'),
                              tooltip: s.t('saves.delete'),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => _delete(save),
                            ),
                          ]),
                        ),
                      ),
                    ),
                  ),
              ]),
            ],
          );
        },
      ),
    );
  }
}
