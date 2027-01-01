import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/identity.dart';
import 'package:hub_augusto_vtt/core/l10n.dart';
import 'package:hub_augusto_vtt/core/platform.dart' show debugPhoneLayout;
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/saves/save_repository.dart';
import 'package:hub_augusto_vtt/ui/items/item_compendium.dart';
import 'package:hub_augusto_vtt/ui/start_game_screen.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:hub_augusto_vtt/ui/widgets/confirm.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'game_data.dart';

RulesEngine engineOf(String id) =>
    RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));

Map<String, dynamic> catalogItem(String sys, String id) {
  final items = (jsonDecode(File('games/$sys/_items.json').readAsStringSync()) as Map)['items'] as List;
  return Map<String, dynamic>.from(items.firstWhere((i) => i['id'] == id) as Map);
}

Future<Widget> app(Widget home) async {
  SharedPreferences.setMockInitialValues({'language': 'pt'});
  final settings = await AppSettings.load();
  return AppSettingsScope(settings: settings, child: MaterialApp(theme: buildHubTheme(), home: home));
}

/// O fundo animado do Hub nunca para: avança o tempo das animações dos diálogos.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  group('perfil e ID do aparelho', () {
    test('gera o ID secreto uma vez, guarda e recupera pela reserva', () async {
      final dir = await Directory.systemTemp.createTemp('hub_profile');
      addTearDown(() => dir.delete(recursive: true));
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final a = await UserProfile.load(folder: dir, prefs: prefs);
      expect(a.secret, matches(RegExp(r'^[0-9a-f]{64}$')));
      await a.update(name: 'Ana', color: 0xFF64B5F6);
      final b = await UserProfile.load(folder: dir, prefs: prefs);
      expect(b.secret, a.secret);
      expect(b.name, 'Ana');
      expect(b.configured, isTrue);
      // O resumo enviado nunca é o secreto e o ID público começa com p_.
      expect(b.token, isNot(contains(b.secret)));
      expect(b.publicId, startsWith('p_'));
      // Arquivo quebrado: o ID volta pela reserva nas preferências.
      File('${dir.path}/user.json').writeAsStringSync('{quebrado');
      final c = await UserProfile.load(folder: dir, prefs: prefs);
      expect(c.secret, a.secret);
      expect(File('${dir.path}/user.json.broken').existsSync(), isTrue);
    });

    test('campanhas visitadas: a mais recente primeiro, sem repetir', () async {
      final dir = await Directory.systemTemp.createTemp('hub_profile');
      addTearDown(() => dir.delete(recursive: true));
      SharedPreferences.setMockInitialValues({});
      final u = await UserProfile.load(folder: dir, prefs: await SharedPreferences.getInstance());
      await u.visit(id: 'c1', name: 'Um', system: 'pf2e');
      await u.visit(id: 'c2', name: 'Dois', system: 'sf2e');
      await u.visit(id: 'c1', name: 'Um', system: 'pf2e');
      expect(u.visited.map((v) => v['id']), ['c1', 'c2']);
      await u.forget('c2');
      expect(u.visited.map((v) => v['id']), ['c1']);
    });

    test('registro do jogador migra os dados do nome antigo para o ID', () {
      final camp = <String, dynamic>{};
      final owners = {'Ana'};
      String? migrated;
      PlayerDirectory.register(camp, 'p_1', {'name': 'Ana', 'color': 0xFF4DD0E1},
          ownsLegacy: owners.contains, migrate: (n) => migrated = n);
      expect(migrated, 'Ana');
      expect(PlayerDirectory.nameOf(camp, 'p_1'), 'Ana');
      expect(PlayerDirectory.colorOf(camp, 'p_1'), 0xFF4DD0E1);
      // Trocou de nome: continua o mesmo ID, sem nova migração.
      migrated = null;
      PlayerDirectory.register(camp, 'p_1', {'name': 'Aninha'}, ownsLegacy: (_) => true, migrate: (n) => migrated = n);
      expect(migrated, isNull);
      expect(PlayerDirectory.nameOf(camp, 'p_1'), 'Aninha');
      // Outro ID com o nome que já foi migrado: não toma os dados.
      PlayerDirectory.register(camp, 'p_2', {'name': 'Ana'}, ownsLegacy: (_) => true, migrate: (n) => migrated = n);
      expect(migrated, isNull);
      // Foto grande demais é descartada.
      PlayerDirectory.register(camp, 'p_3', {'name': 'Beto', 'avatar': 'x' * 70000}, ownsLegacy: (_) => false, migrate: (_) {});
      expect(PlayerDirectory.avatarOf(camp, 'p_3'), isNull);
      expect(PlayerDirectory.nameOf(camp, 'Velho'), 'Velho'); // dono antigo (nome) fica como está
    });

    test('pela rede: o ID vem do resumo, o nome pode mudar e o secreto não sai', () async {
      final joined = <String, Map<String, dynamic>>{};
      final host = HostSession(
        openRouter: false,
        p2p: false,
        code: 'IDID2345',
        password: 'x',
        welcome: () => {'system': {'id': 'pf2e'}, 'campaign': <String, dynamic>{}},
        onAction: (_, _) {},
      )..onJoin = (id, profile) => joined[id] = profile;
      await host.start();
      addTearDown(host.stop);
      final a = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'IDID2345', password: 'x');
      final id = a.id;
      // Perfil do disco carregado (testes acima): o resumo é o dele.
      expect(id, UserProfile.loaded ? UserProfile.instance.publicId : UserProfile.publicIdOf(UserProfile.anonymousToken('Ana')));
      expect(joined[id]?['name'], 'Ana');
      expect(host.nameOf(id), 'Ana');
      await a.close();
      // Mesmo aparelho com outro nome: mesmo ID (o nome só muda a exibição).
      final b = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Beto', code: 'IDID2345', password: 'x');
      addTearDown(b.close);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(host.players.value, [b.id]);
      expect(b.id, id);
      expect(host.nameOf(id), 'Beto');
      expect(b.welcome['you'], b.id);
    });
  });

  group('itens: arma com dano nunca é consumível', () {
    test('bengala-espada com "usar" antigo continua arma; bomba ataca e empilha', () {
      final e = engineOf('pf2e');
      final cane = {'id': 'x', 'name': 'Sword Cane', 'kind': 'weapon', 'baseId': 'sword_cane', 'use': {'removeConditions': ['concealed']}};
      expect(e.weaponBase('sword_cane'), isNotNull);
      expect(e.isAttackItem(cane), isTrue);
      expect(e.isConsumable(cane), isFalse);
      expect(e.isEquippable(cane), isTrue);
      final bomb = {'id': 'b', 'name': 'Acid Flask', 'kind': 'weapon', 'baseId': 'alchemical_bomb', 'damage': '2d6', 'damageType': 'acid', 'traitIds': ['consumable', 'bomb']};
      expect(e.isAttackItem(bomb), isTrue);
      expect(e.spentOnAttack(bomb), isTrue);
      expect(e.isConsumable(bomb), isTrue); // fica em pilha na mochila
      final atk = e.itemAttack(Character(id: 'c', name: 'C'), bomb);
      expect(atk.damage, startsWith('2d6'));
      expect(atk.damageType, 'acid');
    });

    test('armas de fogo e exóticas ganharam base; o compêndio não dá "usar" a arma', () {
      final e = engineOf('pf2e');
      for (final id in ['blunderbuss', 'flintlock_pistol', 'arquebus', 'dueling_pistol', 'katana', 'sword_cane']) {
        expect(e.weaponBase(id), isNotNull, reason: id);
      }
      expect(e.weaponBase('blunderbuss')!['group'], 'firearm');
      expect(e.weaponBase('blunderbuss')!['reload'], 1);
      expect(engineOf('sf2e').weaponBase('grenade'), isNotNull);
      final s = AppStrings(AppLanguage.pt);
      final inv = compendiumToInventory(e, s, catalogItem('pf2e', 'sword_cane'));
      expect(inv['use'], isNull);
      expect(inv['baseId'], 'sword_cane');
      final acc = catalogItem('pf2e', 'infiltrator_s_accessory');
      expect(acc['kind'], 'weapon');
      expect(acc['damage'], '1d6');
    });
  });

  group('telas de início', () {
    testWidgets('Iniciar jogo: três opções e Jogo Rápido abre o Editor de fichas', (tester) async {
      await tester.pumpWidget(await app(const StartGameScreen()));
      expect(find.byKey(const ValueKey('start-new')), findsOneWidget);
      expect(find.byKey(const ValueKey('start-load')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('start-quick')));
      await settle(tester);
      expect(find.byKey(const ValueKey('quick-sheets')), findsOneWidget);
    });

    testWidgets('celular deitado: Jogo rápido no vão entre os dois cartões, sem estourar', (tester) async {
      debugPhoneLayout = true;
      addTearDown(() => debugPhoneLayout = false);
      tester.view.physicalSize = const Size(1640, 720);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(await app(const StartGameScreen()));
      await tester.pump();
      expect(tester.takeException(), isNull);
      final n = tester.getRect(find.byKey(const ValueKey('start-new')));
      final l = tester.getRect(find.byKey(const ValueKey('start-load')));
      final q = tester.getRect(find.byKey(const ValueKey('start-quick')));
      expect(n.top, closeTo(l.top, 0.5));
      expect(q.center.dx, closeTo((n.left + l.right) / 2, 1));
      expect(q.bottom, closeTo(n.bottom, 2));
    });

    testWidgets('Carregar mesa: sem saves só o voltar; com save, apagar pede confirmação', (tester) async {
      final dir = Directory.systemTemp.createTempSync('hub_saves');
      addTearDown(() => dir.deleteSync(recursive: true));
      final repo = SaveRepository(folder: dir);
      await tester.pumpWidget(await app(LoadGameScreen(saves: repo)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await settle(tester);
      expect(find.byKey(const ValueKey('load-back')), findsOneWidget);

      final save = SaveGame(
        id: 's1',
        campaignName: 'Mesa de teste',
        systemId: 'pf2e',
        systemSnapshot: const {'id': 'pf2e', 'shortName': 'PF2e'},
        createdAt: DateTime(2026, 12, 1),
        updatedAt: DateTime(2026, 12, 2),
        campaign: {
          'players': {'p_1': {'name': 'Ana'}, 'p_2': {'name': 'Beto'}},
        },
      );
      await tester.runAsync(() => repo.save(save));
      await tester.pumpWidget(await app(LoadGameScreen(key: const ValueKey('again'), saves: repo)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await settle(tester);
      expect(find.text('Mesa de teste'), findsOneWidget);
      expect(find.text('Jogadores que já entraram: 2'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('save-delete-s1')));
      await settle(tester);
      expect(find.byKey(const ValueKey('save-delete-ok')), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await settle(tester);
      expect(File('${dir.path}/s1.json').existsSync(), isTrue);
    });

    testWidgets('confirmação de fechar o app muda o texto pela mesa aberta', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(await app(Builder(builder: (c) {
        ctx = c;
        return const SizedBox();
      })));
      AppExitGuard.context = 'dm';
      var saved = false;
      AppExitGuard.beforeExit = () async => saved = true;
      addTearDown(() {
        AppExitGuard.context = null;
        AppExitGuard.beforeExit = null;
      });
      final result = AppExitGuard.confirm(ctx);
      await settle(tester);
      expect(find.textContaining('a campanha será salva'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('exit-confirm')));
      await settle(tester);
      expect(await result, isTrue);
      expect(saved, isTrue);
    });
  });
}
