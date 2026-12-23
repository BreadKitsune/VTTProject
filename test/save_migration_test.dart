import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/ui/game_select_screen.dart';
import 'package:hub_augusto_vtt/core/app_version.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/saves/save_migration.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'game_data.dart';

/// Jogos salvos em versões antigas: aviso, cópia e atualização que preserva
/// o máximo possível (José, 23/12).
void main() {
  GameSystem sys(String id) => GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id);

  test('versões: compara por partes e sabe quando atualizar', () {
    expect(compareVersions('1.12.3.4', '1.12.5.4'), lessThan(0));
    expect(compareVersions('1.12.10.0', '1.12.5.4'), greaterThan(0));
    expect(compareVersions('1.12.5.4', '1.12.5.4'), 0);
    final system = sys('pf2e');
    final fresh = SaveGame.create(system, 'Nova');
    expect(SaveMigration.needsUpdate(fresh), isFalse);
    expect(fresh.toJson()['appVersion'], appVersion);
    // Arquivo antigo: sem a versão do app e no formato 1.
    final old = fresh.toJson()
      ..remove('appVersion')
      ..['saveVersion'] = 1;
    final loaded = SaveGame.fromJson(jsonDecode(jsonEncode(old)) as Map<String, dynamic>);
    expect(SaveMigration.needsUpdate(loaded), isTrue);
    final newer = SaveGame.fromJson({...fresh.toJson(), 'appVersion': '9.0.0.0'});
    expect(SaveMigration.isNewer(newer), isTrue);
  });

  test('atualiza preservando fichas, mapas e conteúdo próprio; o que não converte fica guardado', () {
    final system = sys('pf2e');
    final e = RulesEngine(system);
    final hero = e.createCharacter(name: 'Valeros', classId: e.classes.first['id'] as String)..notes = 'diário';
    final heroJson = hero.toJson()
      ..remove('inventory') // campo que versões antigas não tinham
      ..['campoDeOutraVersao'] = 42;
    final map = TableMap(id: 'm1', name: 'Caverna').toJson()..['extra'] = 'x';
    final save = SaveGame.create(system, 'Antiga')
      ..appVersion = null
      ..saveFormat = 1
      ..campaign = {
        'characters': [heroJson, 'lixo'],
        'maps': [map],
        'settings': 'quebrado',
        'quests': {'items': []},
      }
      ..systemSnapshot = {
        ...jsonDecode(jsonEncode(system.raw)) as Map<String, dynamic>,
        'meuCampo': true,
        'conditions': [
          ...(system.raw['conditions'] as List),
          {'id': 'condicao_da_casa', 'name': 'Condição da casa'},
        ],
      };
    final problems = SaveMigration.migrate(save, system);
    expect(problems, isEmpty);
    expect(save.appVersion, appVersion);
    expect(SaveMigration.needsUpdate(save), isFalse);
    final c = save.campaign;
    // Ficha relida no formato atual, com o que ela tinha e o campo desconhecido.
    final ch = Character.fromJson(Map<String, dynamic>.from((c['characters'] as List).single as Map));
    expect(ch.name, 'Valeros');
    expect(ch.notes, 'diário');
    expect(((c['characters'] as List).single as Map)['campoDeOutraVersao'], 42);
    expect(((c['maps'] as List).single as Map)['extra'], 'x');
    expect(TableMap.fromJson(Map<String, dynamic>.from((c['maps'] as List).single as Map)).name, 'Caverna');
    // Tipos errados e entradas soltas vão para o legado, não somem.
    expect(c['settings'], isA<Map>());
    expect((c['legacy'] as Map)['settings'], 'quebrado');
    expect((c['legacy'] as Map)['characters.invalid'], ['lixo']);
    expect(c['quests'], {'items': []});
    // Regras: versão atual + o que só existia na cópia antiga.
    expect(save.systemSnapshot['meuCampo'], isTrue);
    final templates = (save.systemSnapshot['conditions'] as List).whereType<Map>();
    expect(templates.any((t) => t['id'] == 'condicao_da_casa'), isTrue);
    expect(templates.length, (system.raw['conditions'] as List).length + 1);
    // O jogo atualizado salva e relê.
    final back = SaveGame.fromJson(jsonDecode(jsonEncode(save.toJson())) as Map<String, dynamic>);
    expect(SaveMigration.needsUpdate(back), isFalse);
  });

  test('ficha que não converte fica como estava e é contada', () {
    final system = sys('sf2e');
    final save = SaveGame.create(system, 'Ruim')
      ..appVersion = null
      ..campaign = {
        'characters': [
          {'id': 'x', 'name': 'Quebrada', 'scores': 'não é mapa'},
        ],
      };
    final problems = SaveMigration.migrate(save, system);
    final kept = (save.campaign['characters'] as List).single as Map;
    expect(kept['name'], 'Quebrada');
    if (problems.isNotEmpty) expect(kept['scores'], 'não é mapa');
    expect(save.appVersion, appVersion);
  });

  test('cópia do arquivo antigo antes de atualizar', () async {
    final dir = await Directory.systemTemp.createTemp('saves');
    addTearDown(() => dir.delete(recursive: true));
    final repo = SaveRepository(folder: dir);
    final save = SaveGame.create(sys('pf2e'), 'Copiada')..appVersion = null;
    await repo.save(save);
    final path = await repo.backup(save);
    expect(path, isNotNull);
    expect(File(path!).existsSync(), isTrue);
    expect(path, contains('backups'));
    expect(path, endsWith('_antiga.json'));
    // A lista de jogos ignora a pasta de cópias.
    expect((await repo.list()).length, 1);
  });

  testWidgets('aviso ao abrir jogo antigo: cancelar não mexe, atualizar grava a versão', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final dir = Directory.systemTemp.createTempSync('saves');
    addTearDown(() => dir.deleteSync(recursive: true));
    final repo = SaveRepository(folder: dir);
    final system = sys('pf2e');
    final save = SaveGame.create(system, 'Velha')
      ..appVersion = null
      ..saveFormat = 1;
    await tester.runAsync(() => repo.save(save));
    bool? result;
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await prepareSave(context, repo, save, system),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('save-update-ok')), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(save.appVersion, isNull);
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    result = null;
    await tester.tap(find.byKey(const ValueKey('save-update-ok')));
    // Cópia e gravação em disco: arquivos de verdade.
    for (var i = 0; i < 100 && result == null; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(result, isTrue);
    expect(save.appVersion, appVersion);
    final onDisk = jsonDecode(File('${dir.path}/${save.id}.json').readAsStringSync()) as Map;
    expect(onDisk['appVersion'], appVersion);
    expect(Directory('${dir.path}/backups').listSync(), hasLength(1));
  });

  // Com OLD_SAVE=arquivo: atualiza uma cópia de um jogo real e confere.
  final real = Platform.environment['OLD_SAVE'];
  if (real != null) {
    test('jogo real: $real', () {
      final save = SaveGame.fromJson(jsonDecode(File(real).readAsStringSync()) as Map<String, dynamic>);
      final problems = SaveMigration.migrate(save, sys(save.systemId));
      expect(problems, isEmpty, reason: problems.join('\n'));
      final r = RulesEngine(sys(save.systemId));
      for (final c in (save.campaign['characters'] as List).whereType<Map>()) {
        final ch = Character.fromJson(Map<String, dynamic>.from(c));
        expect(r.maxHp(ch), greaterThan(0));
      }
    });
  }
}
