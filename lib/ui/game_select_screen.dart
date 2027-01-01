import '../games/translations.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../core/menu_music.dart';
import '../core/platform.dart';
import '../games/game_repository.dart';
import '../games/game_system.dart';
import '../core/app_version.dart';
import '../saves/save_migration.dart';
import '../saves/save_repository.dart';
import '../rules/house_rules.dart';
import 'campaign_screen.dart';
import 'house_rules_ui.dart';
import 'theme.dart';
import 'widgets/campaign_thumb.dart';
import 'widgets/confirm.dart';
import 'widgets/hub_widgets.dart';
import 'widgets/loading_steps.dart';
import '../games/bestiary.dart';
import 'items/item_compendium.dart';
import 'sheet/level_up_dialog.dart' show FeatCatalog;

/// Lista os sistemas encontrados nas pastas "games" e os jogos salvos.
class GameSelectScreen extends StatefulWidget {
  const GameSelectScreen({super.key, this.music});

  /// Música do Hub (pausa ao abrir a mesa); null nos testes.
  final MenuMusic? music;

  @override
  State<GameSelectScreen> createState() => _GameSelectScreenState();
}

class _GameSelectScreenState extends State<GameSelectScreen> {
  final _games = GameRepository();
  final _saves = SaveRepository();
  late Future<GameCatalog> _catalog = _games.loadAll();

  /// Tradução com que o catálogo foi carregado (troca ⇒ recarrega).
  String? _loadedTranslation = GameTranslations.dataLanguage;

  void _reload() => setState(() => _catalog = _games.loadAll(force: true));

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
    final res = await showDialog<(String, Uint8List?)>(
      context: context,
      builder: (ctx) => _NewCampaignDialog(system: system),
    );
    if (res == null || !mounted) return;
    final (name, png) = res;
    // Regras de casa: pergunta antes de criar (as de início só valem agora).
    Map<String, dynamic>? house;
    if (HouseRules.supports(system.id)) {
      house = await showHouseRulesSetup(context, ancestries: system.listOf('ancestries'));
      if (house == null || !mounted) return;
    }
    final save = SaveGame.create(system, name.trim().isEmpty ? context.tr('games.campaignDefault') : name.trim());
    if (house != null && house.isNotEmpty) save.campaign['houseRules'] = house;
    if (png != null) await _saves.setThumbnail(save, png);
    await _saves.save(save);
    if (!mounted) return;
    await openCampaign(context, widget.music, _saves, save, system);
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
    if (_loadedTranslation != GameTranslations.dataLanguage) {
      _loadedTranslation = GameTranslations.dataLanguage;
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
    required this.onTap,
  });

  final GameSystem system;
  final String title;
  final String description;
  final Color color;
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
                    GameIcon(systemId: system.id, system: system, size: 40),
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

/// Abre a mesa do mestre (marca a última abertura no save). Uma janela
/// mostra o que está carregando (sistema, versão do save, compêndios e a
/// mesa) antes de a mesa abrir. Sem [system], ele é procurado pelo id do save.
Future<void> openCampaign(BuildContext context, MenuMusic? music, SaveRepository saves, SaveGame save, [GameSystem? system]) async {
  final s = context.strings;
  final chars = ((save.campaign['characters'] as List?) ?? const []).length;
  final maps = ((save.campaign['maps'] as List?) ?? const []).length;
  final loader = await LoadingSteps.show(context,
      title: s.t('load.loadingTitle', {'name': save.campaignName}),
      subtitle: s.t('load.loadingInfo', {'chars': '$chars', 'maps': '$maps'}),
      steps: [
        s.t('load.step.system'),
        s.t('load.step.save'),
        s.t('load.step.bestiary'),
        s.t('load.step.items'),
        s.t('load.step.feats'),
        s.t('load.step.table'),
      ]);
  var sys = system;
  var ok = false;
  try {
    sys ??= await loader.step(0, () async {
      final found = (await GameRepository().loadAll()).byId(save.systemId);
      if (found == null && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('saves.missingSystem', {'id': save.systemId}))));
      }
      return found ?? save.snapshotSystem();
    });
    if (system != null) await loader.step(0, () async {});
    sys ??= save.snapshotSystem();
    if (!context.mounted) return;
    final game = sys;
    ok = await loader.step(1, () => prepareSave(context, saves, save, game)) ?? false;
    if (!ok || !context.mounted) return;
    // Compêndios em memória: a mesa abre sem esperar por eles.
    await loader.step(2, () => Bestiary.load(game.id));
    await loader.step(3, () => ItemCatalog.load(game.id));
    await loader.step(4, () => FeatCatalog.load(game.id));
    await loader.step(5, () async {});
  } finally {
    loader.close();
  }
  if (!ok || !context.mounted) return;
  save.lastOpenedAt = DateTime.now();
  music?.pause();
  await Navigator.push(context, fadeRoute(CampaignScreen(save: save, system: sys, saves: saves)));
}

/// Jogo salvo noutra versão (José, 23/12): avisa e atualiza antes de abrir.
/// Antiga: aviso, cópia do arquivo em `saves/backups/` e [SaveMigration]
/// (preserva o máximo: o que não converte fica como estava). Mais nova:
/// avisa que pode perder o que a versão nova guardou. false = não abrir.
Future<bool> prepareSave(BuildContext context, SaveRepository saves, SaveGame save, GameSystem system) async {
  final s = context.strings;
  if (SaveMigration.isNewer(save)) {
    return confirmDialog(
      context,
      title: s.t('save.newerTitle'),
      message: s.t('save.newer', {'name': save.campaignName, 'saved': save.appVersion!, 'mine': appVersion}),
      confirm: s.t('save.openAnyway'),
      danger: true,
      confirmKey: const ValueKey('save-newer-ok'),
    );
  }
  if (!SaveMigration.needsUpdate(save)) return true;
  final ok = await confirmDialog(
    context,
    title: s.t('save.updateTitle'),
    message: s.t('save.update', {'name': save.campaignName, 'saved': save.appVersion ?? s.t('save.oldVersion'), 'mine': appVersion}),
    confirm: s.t('save.updateOk'),
    confirmKey: const ValueKey('save-update-ok'),
  );
  if (!ok || !context.mounted) return false;
  String? backup;
  try {
    backup = await saves.backup(save);
  } catch (_) {
    // Sem cópia (disco cheio, permissão): atualiza mesmo assim, o jogo em
    // memória continua igual ao arquivo até o primeiro salvamento.
  }
  final problems = SaveMigration.migrate(save, system.origin.startsWith('save:') ? null : system);
  await saves.save(save);
  if (context.mounted) {
    final msg = problems.isEmpty ? s.t('save.updated') : s.t('save.updatedPartial', {'n': '${problems.length}'});
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Text(backup == null ? msg : '$msg\n${s.t('save.backupAt', {'path': backup})}'),
    ));
  }
  return true;
}

/// Nome e imagem da campanha nova (sem imagem: ícone do jogo).
class _NewCampaignDialog extends StatefulWidget {
  const _NewCampaignDialog({required this.system});
  final GameSystem system;

  @override
  State<_NewCampaignDialog> createState() => _NewCampaignDialogState();
}

class _NewCampaignDialogState extends State<_NewCampaignDialog> {
  late final _name = TextEditingController(text: context.tr('games.campaignDefault'));
  Uint8List? _png;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _ok() => Navigator.pop(context, (_name.text, _png));

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return AlertDialog(
      title: Text(s.t('games.newCampaign')),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            key: const ValueKey('new-campaign-name'),
            controller: _name,
            autofocus: true,
            maxLength: 60,
            decoration: InputDecoration(labelText: s.t('games.campaignName')),
            onSubmitted: (_) => _ok(),
          ),
          const SizedBox(height: 8),
          Row(children: [
            CampaignThumb(systemId: widget.system.id, system: widget.system, bytes: _png, size: 110),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.t('games.thumb'), style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 4),
                Text(s.t(_png == null ? 'games.thumbDefault' : 'games.thumbCustom'),
                    style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 4, children: [
                  OutlinedButton.icon(
                    key: const ValueKey('new-campaign-thumb'),
                    onPressed: () async {
                      final png = await pickImagePng();
                      if (png != null && mounted) setState(() => _png = png);
                    },
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: Text(s.t('games.thumbPick')),
                  ),
                  if (_png != null)
                    TextButton(onPressed: () => setState(() => _png = null), child: Text(s.t('games.thumbRemove'))),
                ]),
              ]),
            ),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(key: const ValueKey('new-campaign-ok'), onPressed: _ok, child: Text(s.t('common.confirm'))),
      ],
    );
  }
}
