import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/image_store.dart';
import '../../core/l10n.dart';
import '../../core/platform.dart';
import '../../rules/character.dart';
import '../../rules/pathbuilder_import.dart';
import '../../rules/rules_engine.dart';
import '../../rules/sheet_file.dart';
import '../items/item_compendium.dart';
import 'level_up_dialog.dart' show FeatCatalog;
import 'sheet_pdf.dart';

/// Exportar e importar fichas em arquivo, usado pela mesa e pelo Editor de
/// fichas do Jogo rápido (José, 30/12).

/// Salva a ficha num arquivo (com as imagens), para levar a outra mesa.
Future<void> exportSheetFile(BuildContext context, Character ch, String systemId) async {
  final s = context.strings;
  final messenger = ScaffoldMessenger.of(context);
  final text = SheetFile.encode(ch, systemId);
  final name = '${ch.name.replaceAll(RegExp(r'[^\w\- ]'), '').trim().replaceAll(' ', '_')}.hubsheet.json';
  try {
    final uri = await FilePicker.saveFile(
      dialogTitle: s.t('sheet.export'),
      fileName: name == '.hubsheet.json' ? 'ficha.hubsheet.json' : name,
      bytes: utf8.encode(text),
    );
    final path = uri == null ? null : (uri.scheme == 'file' ? uri.toFilePath() : uri.toString());
    if (path != null && isDesktop && uri!.scheme == 'file' && !File(path).existsSync()) await File(path).writeAsString(text);
    if (path != null) messenger.showSnackBar(SnackBar(content: Text(s.t('sheet.exported', {'path': path}))));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
  }
}

/// Salva a ficha no PDF oficial do sistema, com os campos preenchidos
/// (José, 31/12). Cada aparelho gera o seu: nada passa pela rede.
Future<void> exportSheetPdf(BuildContext context, RulesEngine engine, Character ch) async {
  final s = context.strings;
  final messenger = ScaffoldMessenger.of(context);
  final base = ch.name.replaceAll(RegExp(r'[^\w\- ]'), '').trim().replaceAll(' ', '_');
  final name = '${base.isEmpty ? 'ficha' : base}.pdf';
  try {
    final bytes = await SheetPdf.build(engine, ch, s);
    final uri = await FilePicker.saveFile(dialogTitle: s.t('sheet.exportPdf'), fileName: name, bytes: bytes);
    final path = uri == null ? null : (uri.scheme == 'file' ? uri.toFilePath() : uri.toString());
    if (path != null && isDesktop && uri!.scheme == 'file' && !File(path).existsSync()) await File(path).writeAsBytes(bytes);
    if (path != null) messenger.showSnackBar(SnackBar(content: Text(s.t('sheet.exported', {'path': path}))));
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(s.t('sheet.exportPdfFailed', {'error': '$e'}))));
  }
}

/// Abre um arquivo de ficha (do Hub ou JSON do Pathbuilder 2e). Null = nada
/// importado (cancelou, outro sistema recusado ou arquivo ruim, com aviso).
Future<({Character character, bool sameSystem})?> importSheetFile(BuildContext context, RulesEngine engine, {required String owner}) async {
  final s = context.strings;
  final messenger = ScaffoldMessenger.of(context);
  final picked = await FilePicker.pickFiles(type: FileType.any);
  final path = picked.firstOrNull?.path;
  if (path == null || !context.mounted) return null;
  try {
    final text = utf8.decode(await File(path).readAsBytes());
    final pb = _pathbuilderJson(text);
    if (pb != null) {
      final feats = await FeatCatalog.load(engine.system.id);
      final items = (await ItemCatalog.load(engine.system.id)).items;
      if (!context.mounted) return null;
      final r = PathbuilderImport.build(
        engine,
        pb,
        owner: owner,
        catalogFeats: feats,
        item: (name, qty) {
          final i = PathbuilderImport.find(items, name);
          return i == null ? null : compendiumToInventory(engine, s, i, qty: qty);
        },
      );
      if (r.missing.isNotEmpty) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(s.t('sheet.pbMissingTitle')),
            content: SingleChildScrollView(child: Text('${s.t('sheet.pbMissing')}\n\n• ${r.missing.join('\n• ')}')),
            actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.confirm')))],
          ),
        );
      }
      return (character: r.character, sameSystem: true);
    }
    final r = await SheetFile.decode(text, (b, ext) => ImageStore.saveBytes(b, 'characters', ext));
    if (!context.mounted) return null;
    final same = r.systemId.isEmpty || r.systemId == engine.system.id;
    if (!same) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          content: Text(s.t('sheet.importOtherSystem', {'system': r.systemId})),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.confirm'))),
          ],
        ),
      );
      if (ok != true) return null;
    }
    return (character: r.character, sameSystem: r.systemId == engine.system.id);
  } catch (_) {
    messenger.showSnackBar(SnackBar(content: Text(s.t('sheet.importFailed'))));
    return null;
  }
}

Map<String, dynamic>? _pathbuilderJson(String text) {
  try {
    final j = jsonDecode(text);
    return j is Map<String, dynamic> && PathbuilderImport.matches(j) ? j : null;
  } catch (_) {
    return null;
  }
}
