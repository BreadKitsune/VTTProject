import '../games/translations.dart';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/menu_music.dart';
import '../core/platform.dart';
import '../games/game_repository.dart';
import '../games/game_system.dart';
import '../saves/save_repository.dart';
import 'campaign_screen.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';

/// Lista os sistemas encontrados nas pastas "games" e os jogos salvos.
class GameSelectScreen extends StatefulWidget {
  const GameSelectScreen({super.key, required this.music});

  final MenuMusic music;

  @override
  State<GameSelectScreen> createState() => _GameSelectScreenState();
}

class _GameSelectScreenState extends State<GameSelectScreen> {
  final _games = GameRepository();
  final _saves = SaveRepository();
  late Future<GameCatalog> _catalog = _games.loadAll();

  /// Tradução com que o catálogo foi carregado (troca ⇒ recarrega).
  String? _loadedTranslation = GameTranslations.language;

  void _reload() => setState(() => _catalog = _games.loadAll(force: true));

  IconData _iconFor(GameType t) => switch (t) {
        GameType.rpg => Icons.auto_stories,
        GameType.vtt => Icons.grid_on,
        GameType.wargame => Icons.military_tech,
      };

  Color _colorOf(GameSystem s) {
    final hex = s.accentColor?.replaceFirst('#', '');
    final v = hex == null ? null : int.tryParse(hex, radix: 16);
    return v == null ? HubColors.arcane : Color(0xFF000000 | v);
  }

  Future<void> _startNew(GameSystem system) async {
    if (system.type != GameType.rpg) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('games.typeLater'))));
      return;
    }
    final controller =
        TextEditingController(text: context.tr('games.campaignDefault'));
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.tr('games.newCampaign')),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 60,
          decoration: InputDecoration(labelText: ctx.tr('games.campaignName')),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(ctx.tr('common.cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, controller.text),
              child: Text(ctx.tr('common.confirm'))),
        ],
      ),
    );
    if (name == null || !mounted) return;
    final save = SaveGame.create(
        system, name.trim().isEmpty ? context.tr('games.campaignDefault') : name.trim());
    await _saves.save(save);
    if (!mounted) return;
    await _openCampaign(save, system);
  }

  Future<void> _openCampaign(SaveGame save, GameSystem system) async {
    widget.music.pause();
    await Navigator.push(
      context,
      fadeRoute(CampaignScreen(save: save, system: system, saves: _saves)),
    );
  }

  Future<void> _showSaves(GameCatalog catalog) async {
    final saves = await _saves.list();
    if (!mounted) return;
    final picked = await showDialog<SaveGame>(
      context: context,
      builder: (ctx) => _SavesDialog(saves: saves, repository: _saves),
    );
    if (picked == null || !mounted) return;
    var system = catalog.byId(picked.systemId);
    if (system == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(context.tr('saves.missingSystem', {'id': picked.systemId}))));
      system = picked.snapshotSystem();
    }
    await _openCampaign(picked, system);
  }

  Future<void> _openFolder(String path) async {
    if (Platform.isWindows) {
      await Process.run('explorer', [path]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [path]);
    } else if (Platform.isMacOS) {
      await Process.run('open', [path]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loadedTranslation != GameTranslations.language) {
      _loadedTranslation = GameTranslations.language;
      _catalog = _games.loadAll();
    }
    final strings = context.strings;
    return FutureBuilder<GameCatalog>(
      future: _catalog,
      builder: (context, snap) {
        final catalog = snap.data;
        return HubScaffold(
          title: context.tr('games.title'),
          maxWidth: 1000,
          actions: [
            IconButton(
              tooltip: context.tr('games.reload'),
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
            ),
            if (isDesktop && catalog?.userFolder != null)
              IconButton(
                tooltip: context.tr('games.openFolder'),
                onPressed: () => _openFolder(catalog!.userFolder!),
                icon: const Icon(Icons.folder_open),
              ),
            const SizedBox(width: 8),
          ],
          child: snap.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : snap.hasError
                  ? Center(child: Text('${snap.error}'))
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: OutlinedButton.icon(
                            onPressed: () => _showSaves(catalog!),
                            icon: const Icon(Icons.history),
                            label: Text(context.tr('games.loadSaved')),
                          ),
                        ),
                        if (catalog!.systems.isEmpty)
                          Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(context.tr('games.none'),
                                textAlign: TextAlign.center),
                          ),
                        for (final type in GameType.values)
                          if (catalog.systems.any((s) => s.type == type)) ...[
                            SectionTitle(context.tr('games.type.${type.name}')),
                            Wrap(
                              spacing: 14,
                              runSpacing: 14,
                              children: [
                                for (final s in catalog.systems
                                    .where((s) => s.type == type))
                                  _SystemCard(
                                    system: s,
                                    title: strings.pick(s.name),
                                    description: strings.pick(s.description),
                                    color: _colorOf(s),
                                    icon: _iconFor(s.type),
                                    onTap: () => _startNew(s),
                                  ),
                              ],
                            ),
                          ],
                        if (catalog.errors.isNotEmpty) ...[
                          SectionTitle(context.tr('games.errors')),
                          for (final e in catalog.errors)
                            Card(
                              child: ListTile(
                                leading: const Icon(Icons.warning_amber,
                                    color: HubColors.ember),
                                title: Text(e.message),
                                subtitle: Text(e.origin,
                                    style: const TextStyle(fontSize: 12)),
                              ),
                            ),
                        ],
                        if (catalog.userFolder != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 24),
                            child: SelectableText(
                              '📁 ${catalog.userFolder}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                  color: HubColors.textMuted, fontSize: 12),
                            ),
                          ),
                      ],
                    ),
        );
      },
    );
  }
}

class _SystemCard extends StatelessWidget {
  const _SystemCard({
    required this.system,
    required this.title,
    required this.description,
    required this.color,
    required this.icon,
    required this.onTap,
  });

  final GameSystem system;
  final String title;
  final String description;
  final Color color;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final available = system.type == GameType.rpg;
    return SizedBox(
      width: 300,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            height: 190,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [color.withValues(alpha: 0.35), Colors.transparent],
              ),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(icon, color: color, size: 28),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        system.shortName,
                        style: const TextStyle(
                          fontFamily: headingFont,
                          fontWeight: FontWeight.w700,
                          fontSize: 20,
                        ),
                      ),
                    ),
                    if (system.source == GameSource.userFolder)
                      Chip(
                        visualDensity: VisualDensity.compact,
                        label: Text(context.tr('games.custom'),
                            style: const TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(title,
                    style: const TextStyle(color: HubColors.textMuted, fontSize: 13)),
                const SizedBox(height: 8),
                Expanded(
                  child: Text(
                    description,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, height: 1.35),
                  ),
                ),
                if (!available)
                  Text(context.tr('common.comingSoon'),
                      style: const TextStyle(
                          color: HubColors.ember, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SavesDialog extends StatefulWidget {
  const _SavesDialog({required this.saves, required this.repository});

  final List<SaveGame> saves;
  final SaveRepository repository;

  @override
  State<_SavesDialog> createState() => _SavesDialogState();
}

class _SavesDialogState extends State<_SavesDialog> {
  late final List<SaveGame> _saves = List.of(widget.saves);

  String _fmt(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  Future<void> _delete(SaveGame s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(ctx.tr('saves.deleteConfirm', {'name': s.campaignName})),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(ctx.tr('common.cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(ctx.tr('saves.delete'))),
        ],
      ),
    );
    if (ok != true) return;
    await widget.repository.delete(s);
    setState(() => _saves.remove(s));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('saves.title')),
      content: SizedBox(
        width: 480,
        child: _saves.isEmpty
            ? Text(context.tr('saves.none'))
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final s in _saves)
                    ListTile(
                      leading: const Icon(Icons.bookmark, color: HubColors.gold),
                      title: Text(s.campaignName),
                      subtitle: Text(
                          '${s.systemSnapshot['shortName'] ?? s.systemId} · ${context.tr('saves.lastSaved', {'date': _fmt(s.updatedAt)})}'),
                      onTap: () => Navigator.pop(context, s),
                      trailing: IconButton(
                        tooltip: context.tr('saves.delete'),
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _delete(s),
                      ),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('common.close'))),
      ],
    );
  }
}
