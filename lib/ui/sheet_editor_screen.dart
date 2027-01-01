import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/dice.dart';
import '../core/l10n.dart';
import '../games/game_repository.dart';
import '../games/game_system.dart';
import '../rules/character.dart';
import '../rules/level_history.dart';
import '../rules/rules_engine.dart';
import '../rules/ancestry_rules.dart';
import '../rules/catalog_build.dart';
import 'sheet/character_sheet.dart';
import 'sheet/level_up_dialog.dart';
import 'sheet/new_character_dialog.dart';
import 'sheet/sheet_pdf.dart';
import 'sheet/sheet_transfer.dart';
import 'theme.dart';
import 'widgets/confirm.dart';
import 'widgets/hub_widgets.dart';

/// Jogo rápido (José, 30/12): módulos que abrem sem mesa. Por enquanto, o
/// Editor de fichas.
class QuickPlayScreen extends StatelessWidget {
  const QuickPlayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return HubScaffold(
      title: s.t('start.quick'),
      maxWidth: 600,
      child: ListView(padding: const EdgeInsets.all(20), children: [
        Card(
          child: ListTile(
            key: const ValueKey('quick-sheets'),
            leading: const Icon(Icons.assignment_ind, size: 36, color: HubColors.gold),
            title: Text(s.t('quick.sheets'), style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(s.t('quick.sheetsHint')),
            onTap: () => Navigator.push(context, fadeRoute(const SheetEditorScreen())),
          ),
        ),
      ]),
    );
  }
}

/// Editor de fichas: escolhe um dos sistemas instalados.
class SheetEditorScreen extends StatefulWidget {
  const SheetEditorScreen({super.key, this.repository});

  final GameRepository? repository;

  @override
  State<SheetEditorScreen> createState() => _SheetEditorScreenState();
}

class _SheetEditorScreenState extends State<SheetEditorScreen> {
  late final Future<GameCatalog> _catalog = (widget.repository ?? GameRepository()).loadAll();

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return HubScaffold(
      title: s.t('quick.sheets'),
      maxWidth: 700,
      child: FutureBuilder<GameCatalog>(
        future: _catalog,
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final systems = snap.data!.systems.where((x) => x.type == GameType.rpg).toList();
          if (systems.isEmpty) return Center(child: Text(s.t('quick.noSystems')));
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text(s.t('quick.pickSystem'), style: const TextStyle(color: HubColors.textMuted)),
            const SizedBox(height: 8),
            for (final sys in systems)
              Card(
                child: ListTile(
                  key: ValueKey('quick-system-${sys.id}'),
                  leading: const Icon(Icons.menu_book, color: HubColors.gold),
                  title: Text(s.pick(sys.name)),
                  subtitle: Text(sys.shortName),
                  onTap: () => Navigator.push(context, fadeRoute(SheetLibraryScreen(system: sys))),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// Fichas guardadas por sistema (`Documentos/HubAugusto/sheets/<id>/`).
class SheetLibrary {
  SheetLibrary(this.systemId, {this.override});

  final String systemId;

  /// Pasta trocada (testes).
  final Directory? override;

  Future<Directory> folder() async {
    final f = override;
    if (f != null) return f;
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'HubAugusto', 'sheets', systemId));
  }

  Future<List<Character>> load() async {
    final dir = await folder();
    if (!dir.existsSync()) return [];
    final out = <Character>[];
    for (final f in dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'))) {
      try {
        out.add(Character.fromJson(jsonDecode(await f.readAsString()) as Map<String, dynamic>));
      } catch (_) {} // arquivo quebrado: fica de fora, não derruba a lista
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  String _file(Directory dir, Character c) => p.join(dir.path, '${c.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}.json');

  Future<void> save(Character c) async {
    final dir = await folder();
    await dir.create(recursive: true);
    // Grava num temporário e troca: não perde a ficha se o app fechar no meio.
    final path = _file(dir, c);
    final tmp = File('$path.tmp');
    await tmp.writeAsString(jsonEncode(c.toJson()));
    await tmp.rename(path);
  }

  Future<void> delete(Character c) async {
    final f = File(_file(await folder(), c));
    if (f.existsSync()) await f.delete();
  }
}

/// Lista de fichas do sistema, como a barra lateral da mesa: criar, abrir,
/// subir de nível e apagar. Ações aparecem na ficha para ler (mesa física).
class SheetLibraryScreen extends StatefulWidget {
  const SheetLibraryScreen({super.key, required this.system, this.library});

  final GameSystem system;
  final SheetLibrary? library;

  @override
  State<SheetLibraryScreen> createState() => _SheetLibraryScreenState();
}

class _SheetLibraryScreenState extends State<SheetLibraryScreen> {
  late final RulesEngine _engine = RulesEngine(widget.system);
  late final SheetLibrary _lib = widget.library ?? SheetLibrary(widget.system.id);
  final _roller = DiceRoller(Random());
  List<Character>? _sheets;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await _lib.load();
    for (final c in list) {
      if (!_engine.migrateLegacyCatalogSheet(c)) _engine.migrateAncestryIds(c);
    }
    if (mounted) setState(() => _sheets = list);
  }

  void _save(Character c) {
    unawaited(_lib.save(c));
    if (mounted) setState(() {});
  }

  Future<void> _create() async {
    final c = await showDialog<Character>(
      context: context,
      builder: (_) => NewCharacterDialog(engine: _engine, owner: 'DM'),
    );
    if (c == null || !mounted) return;
    await _lib.save(c);
    setState(() => _sheets = [...?_sheets, c]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));
  }

  /// Importar (José, 30/12): ficha do Hub ou do Pathbuilder vira ficha nova da biblioteca.
  Future<void> _import() async {
    final r = await importSheetFile(context, _engine, owner: 'DM');
    if (r == null || !mounted) return;
    final c = r.character;
    await _lib.save(c);
    if (!mounted) return;
    setState(() => _sheets = [...?_sheets, c]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.strings.t('sheet.imported', {'name': c.name}))));
  }

  Future<void> _levelUp(Character c) async {
    if (c.level >= _engine.maxLevel) return;
    // Sem mesa não há XP: o editor dá o marco do nível quando pedir.
    final granted = !_engine.levelUpAvailable(c);
    if (granted) c.pendingMilestones++;
    final choices = await showLevelUpDialog(context, engine: _engine, character: c, allowRestricted: true);
    if (choices == null || !mounted) {
      if (granted) c.pendingMilestones--;
      return;
    }
    recordLevelSnapshot(c);
    _engine.levelUp(c, TableMode.exploration, classId: _engine.allowsMulticlass ? choices.classId : null);
    applyLevelUpChoices(_engine, c, choices);
    _save(c);
  }

  void _roll(Character c, String label, StatLine line) {
    final expr = line.rollExpression(_engine.checkDice);
    final r = _roller.roll(expr);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${c.name} · $label: $expr = ${r.total}')));
  }

  Future<void> _open(Character c) async {
    final size = MediaQuery.sizeOf(context);
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => Dialog(
          insetPadding: EdgeInsets.all(size.width < 700 ? 8 : 24),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: min(1000, size.width - 16),
            height: size.height - 48,
            child: Stack(children: [
              Positioned.fill(
                child: CharacterSheet(
                  key: ValueKey('editor-${c.id}'),
                  engine: _engine,
                  character: c,
                  mode: TableMode.exploration,
                  onChanged: () {
                    _save(c);
                    setLocal(() {});
                  },
                  onRoll: (label, line) => _roll(c, label, line),
                  onLevelUp: () async {
                    await _levelUp(c);
                    setLocal(() {});
                  },
                  onDelete: () async {
                    Navigator.pop(ctx);
                    await _delete(c);
                  },
                ),
              ),
              Positioned(
                right: 4,
                top: 4,
                child: IconButton.filledTonal(
                  key: const ValueKey('editor-close'),
                  tooltip: ctx.tr('common.close'),
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _delete(Character c) async {
    final s = context.strings;
    final ok = await confirmDialog(context,
        title: s.t('quick.deleteTitle'), message: s.t('quick.deleteBody', {'name': c.name}), confirm: s.t('quick.delete'), danger: true);
    if (!ok || !mounted) return;
    await _lib.delete(c);
    setState(() => _sheets?.remove(c));
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final list = _sheets;
    return HubScaffold(
      title: '${s.t('quick.sheets')} · ${widget.system.shortName}',
      maxWidth: 760,
      actions: [
        IconButton(key: const ValueKey('editor-import'), tooltip: s.t('sheet.import'), icon: const Icon(Icons.file_open_outlined), onPressed: _import),
        IconButton(key: const ValueKey('editor-new'), tooltip: s.t('quick.new'), icon: const Icon(Icons.person_add), onPressed: _create),
      ],
      child: list == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text(s.t('quick.sheetsListHint'), style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
              const SizedBox(height: 8),
              if (list.isEmpty)
                Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(s.t('quick.empty')))),
              for (final c in list)
                Card(
                  child: ListTile(
                    key: ValueKey('editor-sheet-${c.id}'),
                    leading: CircleAvatar(
                      backgroundImage: c.portraitImage != null && File(c.portraitImage!).existsSync() ? FileImage(File(c.portraitImage!)) : null,
                      child: c.portraitImage == null ? Text(c.name.isEmpty ? '?' : c.name[0].toUpperCase()) : null,
                    ),
                    title: Text(c.name),
                    subtitle: Text([
                      s.pick(_engine.ancestryOf(c)?['name']),
                      s.pick(_engine.classOf(c)?['name']),
                      s.t('sheet.level', {'n': '${c.level}'}),
                    ].where((x) => x.isNotEmpty).join(' · ')),
                    onTap: () => _open(c),
                    trailing: PopupMenuButton<String>(
                      key: ValueKey('editor-menu-${c.id}'),
                      onSelected: (v) {
                        if (v == 'open') unawaited(_open(c));
                        if (v == 'level') unawaited(_levelUp(c));
                        if (v == 'export') unawaited(exportSheetFile(context, c, widget.system.id));
                        if (v == 'pdf') unawaited(exportSheetPdf(context, _engine, c));
                        if (v == 'delete') unawaited(_delete(c));
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'open', child: Text(s.t('quick.open'))),
                        PopupMenuItem(value: 'level', child: Text(s.t('quick.levelUp'))),
                        PopupMenuItem(value: 'export', child: Text(s.t('sheet.export'))),
                        if (SheetPdf.supports(widget.system.id)) PopupMenuItem(value: 'pdf', child: Text(s.t('sheet.exportPdf'))),
                        PopupMenuItem(value: 'delete', child: Text(s.t('quick.delete'))),
                      ],
                    ),
                  ),
                ),
            ]),
    );
  }
}
