import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/identity.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hub_augusto_vtt/core/campaign_view.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/net/net_session.dart';
import 'package:hub_augusto_vtt/ui/notes_quests.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';

/// Anotações, rolagens ocultas do mestre e objetivos: o que é só do mestre
/// nunca sai pela rede; cada jogador recebe só as próprias anotações.
Map<String, dynamic> _campaign() => {
      'characters': [],
      'notebook': {
        'general': [
          {'id': 'g', 'title': 'Pista', 'text': 'Todos veem'},
        ],
        'players': {
          'Ana': [
            {'id': 'a', 'title': 'Da Ana', 'text': 'só ela'},
          ],
          'Beto': [
            {'id': 'b', 'title': 'Do Beto', 'text': 'só ele'},
          ],
        },
      },
      'dmNotebook': [
        {'id': 'x', 'title': 'Traidor', 'text': 'o taverneiro'},
      ],
      'rollLog': [
        {'expr': '2d6', 'total': 7, 'hidden': true},
        {'expr': '1d20', 'total': 12},
      ],
      'quests': {
        'items': [
          {'id': 'q1', 'title': 'Achar o mapa', 'description': 'No porão', 'rewards': '50 po', 'done': true},
          {'id': 'q2', 'title': 'Segredo', 'secret': true},
        ],
        'shown': 'q2',
      },
    };

/// ID público de quem entra sem perfil carregado (testes): sai do nome.
String idOf(String name) => UserProfile.publicIdOf(UserProfile.anonymousToken(name));

void main() {
  test('visão do jogador tira o que é só do mestre', () {
    final c = _campaign();
    final ana = playerCampaignView(c, 'Ana');
    expect(ana.containsKey('dmNotebook'), isFalse);
    expect((ana['notebook'] as Map)['players'], {'Ana': (c['notebook'] as Map)['players']['Ana']});
    expect((ana['notebook'] as Map)['general'], hasLength(1));
    expect(ana['rollLog'], [
      {'expr': '1d20', 'total': 12},
    ]);
    final q = ana['quests'] as Map;
    expect((q['items'] as List).map((e) => e['id']), ['q1']);
    expect(q['shown'], isNull, reason: 'objetivo secreto não aparece na tela dos jogadores');
    // O original (do mestre) fica inteiro.
    expect(c['dmNotebook'], hasLength(1));
    expect(c['rollLog'], hasLength(2));
    expect((c['quests'] as Map)['shown'], 'q2');
    // Nada a esconder: devolve a própria campanha (sem copiar).
    final plain = {'maps': [], 'rollLog': [{'total': 3}]};
    expect(identical(playerCampaignView(plain, 'Ana'), plain), isTrue);
  });

  test('mestre manda a cada jogador só a visão dele', () async {
    final campaign = _campaign();
    // Pela rede, as anotações ficam pelo ID público de quem entrou.
    final notes = (campaign['notebook'] as Map)['players'] as Map;
    notes[idOf('Ana')] = notes.remove('Ana');
    final host = HostSession(
      openRouter: false,
      p2p: false,
      code: 'NOTE2345',
      password: '1',
      welcome: () => {'system': {'id': 'pf2e'}, 'campaign': campaign},
      onAction: (_, _) {},
    )..viewFor = playerCampaignView;
    await host.start();
    addTearDown(host.stop);
    final ana = await ClientSession.connect(address: '127.0.0.1:${host.port}', name: 'Ana', code: 'NOTE2345', password: '1');
    addTearDown(ana.close);
    final w = ana.welcome['campaign'] as Map;
    expect(w.containsKey('dmNotebook'), isFalse);
    expect(((w['notebook'] as Map)['players'] as Map).keys, [idOf('Ana')]);
    expect((w['rollLog'] as List).any((e) => e['hidden'] == true), isFalse);

    // Nova rolagem oculta + anotação escondida: não chegam ao jogador.
    final next = ana.states.first;
    (campaign['rollLog'] as List).insert(0, {'expr': '1d8', 'total': 5, 'hidden': true});
    (campaign['dmNotebook'] as List).add({'id': 'y', 'title': 'Outro segredo'});
    campaign['tableMode'] = 'combat';
    host.broadcastState(campaign);
    final state = await next.timeout(const Duration(seconds: 2));
    expect(state['tableMode'], 'combat');
    expect(state.containsKey('dmNotebook'), isFalse);
    expect((state['rollLog'] as List).map((e) => e['total']), [12]);
  });

  Future<void> pump(WidgetTester tester, Widget Function(VoidCallback refresh) build) async {
    SharedPreferences.setMockInitialValues({'language': 'pt', 'dice3d': false});
    final settings = await AppSettings.load();
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(theme: buildHubTheme(), home: Scaffold(body: StatefulBuilder(builder: (context, setS) => build(() => setS(() {}))))),
    ));
  }

  testWidgets('jogador escreve a própria anotação; mestre vê as de todos', (tester) async {
    final c = _campaign();
    var changes = 0;
    await pump(
      tester,
      (refresh) => NotebookPanel(
        notebook: c['notebook'] as Map<String, dynamic>,
        hidden: const [],
        isDm: false,
        player: 'Ana',
        onChanged: () {
          changes++;
          refresh();
        },
      ),
    );
    expect(find.text('Da Ana'), findsOneWidget);
    expect(find.text('Pista'), findsOneWidget);
    expect(find.text('Traidor'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('notes-add-notes-mine')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('note-title')), 'Nome do rei');
    await tester.enterText(find.byKey(const ValueKey('note-text')), 'Aldric');
    await tester.tap(find.byKey(const ValueKey('note-save')));
    await tester.pumpAndSettle();
    expect(changes, 1);
    final mine = ((c['notebook'] as Map)['players'] as Map)['Ana'] as List;
    expect(mine.first['title'], 'Nome do rei');

    // Mestre: gerais, escondidas e as dos jogadores.
    await pump(
      tester,
      (_) => NotebookPanel(
        notebook: c['notebook'] as Map<String, dynamic>,
        hidden: NotebookPanel.notesIn(c, 'dmNotebook'),
        isDm: true,
        player: 'DM',
        onChanged: () {},
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Traidor'), findsOneWidget);
    expect(find.byKey(const ValueKey('notes-player-Ana')), findsOneWidget);
    expect(find.byKey(const ValueKey('notes-player-Beto')), findsOneWidget);
  });

  testWidgets('objetivos: mestre cria, mostra e conclui; X fecha só na tela', (tester) async {
    final quests = <String, dynamic>{};
    var changes = 0;
    await pump(
        tester,
        (refresh) => QuestsPanel(
            quests: quests,
            isDm: true,
            onChanged: () {
              changes++;
              refresh();
            }));
    await tester.tap(find.byKey(const ValueKey('quest-new')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('quest-title')), 'Resgatar o ferreiro');
    await tester.enterText(find.byKey(const ValueKey('quest-description')), 'Ele está na mina');
    await tester.enterText(find.byKey(const ValueKey('quest-rewards')), 'Uma espada +1');
    await tester.tap(find.byKey(const ValueKey('quest-save')));
    await tester.pumpAndSettle();
    final q = QuestsPanel.itemsOf(quests).single;
    expect(q['title'], 'Resgatar o ferreiro');
    expect(q['rewards'], 'Uma espada +1');
    expect(q['done'], isFalse);

    await tester.tap(find.text('Resgatar o ferreiro'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('quest-show-${q['id']}')));
    await tester.pumpAndSettle();
    expect(quests['shown'], q['id']);
    await tester.tap(find.byKey(ValueKey('quest-done-${q['id']}')));
    await tester.pump();
    expect(q['done'], isTrue);
    expect(changes, 3);

    var closed = false;
    await pump(tester, (_) => Stack(children: [QuestBanner(quest: q, onClose: () => closed = true)]));
    expect(find.text('Resgatar o ferreiro'), findsOneWidget);
    expect(find.text('Uma espada +1'), findsOneWidget);
    final x = tester.getTopLeft(find.byKey(const ValueKey('quest-banner-close')));
    final box = tester.getTopLeft(find.byType(QuestBanner));
    expect(x.dx - box.dx, lessThan(12), reason: 'X no canto superior esquerdo');
    await tester.tap(find.byKey(const ValueKey('quest-banner-close')));
    expect(closed, isTrue);
  });
}
