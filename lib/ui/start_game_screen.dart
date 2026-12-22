import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/menu_music.dart';
import '../games/game_repository.dart';
import '../saves/save_repository.dart';
import 'game_select_screen.dart';
import 'theme.dart';
import 'widgets/campaign_thumb.dart';
import 'widgets/confirm.dart';
import 'widgets/hub_widgets.dart';

/// "Iniciar jogo": criar mesa nova, carregar uma salva ou jogo rápido.
class StartGameScreen extends StatelessWidget {
  const StartGameScreen({super.key, this.music});

  final MenuMusic? music;

  void _quick(BuildContext context) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.tr('start.quick')),
          content: Text(ctx.tr('start.quickNone')),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.tr('common.close')))],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    Widget big(String key, IconData icon, String title, String hint, Widget page) => _BigOption(
          key: ValueKey(key),
          icon: icon,
          title: title,
          hint: hint,
          onTap: () => Navigator.push(context, fadeRoute(page)),
        );
    return HubScaffold(
      title: s.t('menu.start'),
      maxWidth: 980,
      child: LayoutBuilder(builder: (context, c) {
        final options = [
          big('start-new', Icons.add_box_outlined, s.t('start.new'), s.t('start.newHint'), GameSelectScreen(music: music)),
          big('start-load', Icons.history_edu, s.t('start.load'), s.t('start.loadHint'), LoadGameScreen(music: music)),
        ];
        final narrow = c.maxWidth < 640;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(children: [
            if (narrow)
              ...[for (final o in options) Padding(padding: const EdgeInsets.only(bottom: 14), child: SizedBox(height: 200, child: o))]
            else
              SizedBox(
                height: 300,
                child: Row(children: [
                  Expanded(child: options[0]),
                  const SizedBox(width: 20),
                  Expanded(child: options[1]),
                ]),
              ),
            const SizedBox(height: 22),
            SizedBox(
              width: 280,
              child: MenuButton(
                key: const ValueKey('start-quick'),
                icon: Icons.bolt,
                label: s.t('start.quick'),
                onPressed: () => _quick(context),
              ),
            ),
          ]),
        );
      }),
    );
  }
}

class _BigOption extends StatelessWidget {
  const _BigOption({super.key, required this.icon, required this.title, required this.hint, required this.onTap});

  final IconData icon;
  final String title;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
        clipBehavior: Clip.antiAlias,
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
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(icon, size: 64, color: HubColors.gold),
              const SizedBox(height: 14),
              Text(title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontFamily: headingFont, fontSize: 24, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text(hint, textAlign: TextAlign.center, style: const TextStyle(color: HubColors.textMuted)),
            ]),
          ),
        ),
      );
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
    final catalog = await GameRepository().loadAll();
    if (!mounted) return;
    var system = catalog.byId(save.systemId);
    if (system == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(str.t('saves.missingSystem', {'id': save.systemId}))));
      system = save.snapshotSystem();
    }
    await openCampaign(context, widget.music, _saves, save, system);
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
