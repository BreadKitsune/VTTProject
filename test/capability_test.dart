import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'game_data.dart';

GameSystem _load(String id) => GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id);

void main() {
  final e = RulesEngine(_load('pf2e'));
  final m = ActionManager(e);
  const combat = HotbarContext(mode: TableMode.combat);

  Capability byId(List<Capability> caps, String id) => caps.firstWhere((c) => c.id == id);
  Iterable<String> ids(List<Capability> caps) => caps.map((c) => c.id);

  group('classificação (árvore de decisão)', () {
    test('ataque mágico, com arma, desarmado/especial', () {
      expect(classifyAction({}, {'check': 'attack'}, spell: true).natures, containsAll([CapNature.attack, CapNature.spell]));
      expect(classifyAction({}, {'check': 'attack', 'weapon': 'x'}).natures, {CapNature.attack});
      expect(classifyAction({}, {'check': 'attack'}).natures, containsAll([CapNature.attack, CapNature.maneuver]));
    });

    test('magia, item, atividade e movimento', () {
      expect(classifyAction({}, {}, spell: true).natures, contains(CapNature.spell));
      expect(classifyAction({}, {}, item: true).natures, contains(CapNature.itemUse));
      expect(classifyAction({}, {'cost': 1}).natures, contains(CapNature.activity));
      expect(classifyAction({}, {'moveMode': 'fly'}).natures, contains(CapNature.movement));
    });

    test('alternável, ativador persistente (postura), reação', () {
      expect(classifyAction({'toggle': true}, {}).presentation, CapPresentation.toggle);
      final stance = classifyAction({'traits': ['Stance']}, {'cost': 1});
      expect(stance.activation, CapActivation.activatePersistent);
      expect(stance.natures, contains(CapNature.stance));
      expect(classifyAction({}, {'cost': 'reaction'}).presentation, CapPresentation.reactionConfig);
    });

    test('habilidade sem ação: reação, condicional (indicador), permanente (escondida)', () {
      expect(classifyAbility({'actions': 'Reaction'}).activation, CapActivation.reaction);
      expect(classifyAbility({'condition': 'x'}).presentation, CapPresentation.indicator);
      expect(classifyAbility({'name': 'Darkvision'}).presentation, CapPresentation.hidden);
    });
  });

  group('custos', () {
    test('custo variável de magia e gasto de ações', () {
      expect(spellCostRange({'castingTime': 'Single Action to Three Actions'}), [1, 2, 3]);
      expect(spellCostRange({'castingTime': 'Two Actions'}), isEmpty);
      expect(spellCost({'castingTime': 'Reaction'}), 'reaction');
      final used = <String, int>{};
      expect(pay(e, used, 2), isTrue);
      expect(canPay(e, used, 2), isFalse);
      expect(pay(e, used, 1), isTrue);
      expect(pay(e, used, 1), isFalse);
      expect(pay(e, used, 'reaction'), isTrue);
      expect(canPay(e, used, 'reaction'), isFalse);
    });
  });

  group('gerenciador de ações', () {
    test('ações básicas pelos modos de movimento e condições', () {
      final walker = m.basicActions({}, combat);
      expect(ids(walker), containsAll(['basic:stride', 'basic:leap', 'basic:drop_prone']));
      expect(ids(walker), isNot(contains('basic:fly')));
      expect(ids(walker), isNot(contains('basic:stand')));
      // Só escava: sem andar nem saltar; ganha Escavar.
      final burrower = m.basicActions({}, const HotbarContext(mode: TableMode.combat, moveSquares: {'burrow': 4}, moveMode: 'burrow'));
      expect(ids(burrower), containsAll(['basic:burrow']));
      expect(ids(burrower), isNot(contains('basic:leap')));
      expect(ids(burrower), isNot(contains('basic:stride')));
      // Voando: Saltar fica indisponível; caído: Levantar-se e Rastejar.
      final flying = m.basicActions({}, const HotbarContext(mode: TableMode.combat, moveSquares: {'walk': 5, 'fly': 8}, moveMode: 'fly'));
      expect(byId(flying, 'basic:leap').states, contains(CapState.disabled));
      expect(ids(flying), contains('basic:fly'));
      final prone = m.basicActions({}, const HotbarContext(mode: TableMode.combat, conditions: {'prone'}));
      expect(ids(prone), containsAll(['basic:stand', 'basic:crawl']));
      expect(ids(prone), isNot(contains('basic:drop_prone')));
      // Troca no lugar (José, 31/12): Rastejar onde estava Caminhar e
      // Levantar-se onde estava Deitar; sem Passo nem Saltar.
      final w = [for (final c in walker) c.id], p = [for (final c in prone) c.id];
      expect(p, isNot(contains('basic:stride')));
      expect(p, isNot(contains('basic:step')));
      expect(p, isNot(contains('basic:leap')));
      expect(p.indexOf('basic:crawl'), w.indexOf('basic:stride'));
      expect(p.where((x) => x == 'basic:crawl').length, 1);
      // Escondido: Esgueirar-se no lugar de Caminhar; sem esconder, não há Esgueirar-se.
      expect(ids(walker), isNot(contains('basic:sneak')));
      final hid = [for (final c in m.basicActions({}, const HotbarContext(mode: TableMode.combat, hiding: true))) c.id];
      expect(hid, isNot(contains('basic:stride')));
      expect(hid.indexOf('basic:sneak'), w.indexOf('basic:stride'));
      expect(hid, contains('basic:reveal'));
    });

    test('sem ações no turno: indisponível; fora da vez só reação/livre', () {
      final out = m.basicActions({'action': 3}, combat);
      expect(byId(out, 'basic:stride').states, contains(CapState.insufficientActions));
      expect(byId(out, 'basic:stride').blocked, isTrue);
      final off = m.basicActions({}, const HotbarContext(mode: TableMode.combat, myTurn: false));
      expect(byId(off, 'basic:stride').states, contains(CapState.disabled));
      expect(byId(off, 'basic:release').blocked, isFalse);
    });

    test('manobras ficam nos especiais; Agarrar pede mão livre', () {
      final out = m.basicActions({}, const HotbarContext(mode: TableMode.combat, freeHands: 0));
      expect(byId(out, 'basic:trip').region, HotbarRegion.special);
      expect(byId(out, 'basic:grapple').states, contains(CapState.invalidEquipment));
      expect(byId(out, 'basic:grapple').reason, 'anc.needHands');
    });

    test('SF2e sem arma: o padrão é o punho corpo a corpo, não o Lançador de Discos', () {
      final sf = RulesEngine(_load('sf2e'));
      final c = sf.createCharacter(name: 'Mecânica', classId: 'mechanic');
      final main = ActionManager(sf).forCharacter(c, combat).firstWhere((x) => x.id == 'attack:main');
      expect(main.data['unarmed'], isTrue);
      expect(main.data['ranged'], isFalse);
      expect((main.data['weapon'] as Map)['baseId'], 'fist');
      expect(sf.fistBase['ranged'], isNot(true));
    });

    test('personagem: ataques pelo equipamento, consumíveis com quantidade e não letal', () {
      final c = e.createCharacter(name: 'Valeros', classId: 'fighter');
      var caps = m.forCharacter(c, combat);
      expect(byId(caps, 'attack:main').data['unarmed'], isTrue); // sem arma = desarmado
      final base = e.weaponBases.firstWhere((w) => w['ranged'] == true);
      c.inventory.add({'id': 'bow', 'kind': 'weapon', 'baseId': base['id'], 'name': 'Arco'});
      c.equipped['mainHand'] = 'bow';
      c.inventory.add({'id': 'p1', 'kind': 'consumable', 'name': 'Poção', 'qty': 2, 'use': {'heal': '1d8'}});
      caps = m.forCharacter(c, combat);
      expect(byId(caps, 'attack:main').data['ranged'], isTrue);
      expect(ids(caps), contains('attack:unarmed'));
      final potion = byId(caps, 'item:p1');
      expect(potion.quantity, 2);
      expect(potion.region, HotbarRegion.items);
      expect(potion.steps.single.options.map((o) => o.id), ['consume', 'throw']);
      expect(byId(caps, 'toggle:nonlethal').isActive, isFalse);
      setToggle(c.hotbarState, 'toggle:nonlethal', true);
      expect(byId(m.forCharacter(c, combat), 'toggle:nonlethal').isActive, isTrue);
    });

    test('Golpe Reativo vira reação configurável (e a config salva na ficha)', () {
      final c = e.createCharacter(name: 'Kyra', classId: 'fighter');
      final caps = m.forCharacter(c, combat);
      final react = byId(caps, opportunityKey);
      expect(react.presentation, CapPresentation.reactionConfig);
      expect(react.region, HotbarRegion.passives);
      expect(reactionMode(c.hotbarState, opportunityKey), 'ask');
      setReactionMode(c.hotbarState, opportunityKey, 'auto');
      final back = Character.fromJson(c.toJson());
      expect(reactionMode(back.hotbarState, opportunityKey), 'auto');
    });

    test('recursos: ações e reação; filtro por recurso', () {
      final c = e.createCharacter(name: 'Ezren', classId: 'wizard');
      final res = m.resourcesOf(c);
      expect(res.map((r) => r.id), containsAll(['action', 'reaction']));
      final caps = m.forCharacter(c, combat);
      final reactions = filterByResource(caps, 'reaction');
      expect(reactions, isNotEmpty);
      expect(reactions.every((x) => x.resources.contains('reaction')), isTrue);
    });

    test('criatura: golpes, básicas pelos deslocamentos', () {
      final cr = <String, dynamic>{'name': 'Toupeira', 'speed': 'burrow 20 feet', 'actionsUsed': <String, dynamic>{}};
      final caps = m.forCreature(cr, const HotbarContext(mode: TableMode.combat, moveSquares: {'burrow': 4}, moveMode: 'burrow'),
          strikes: [
            {'name': 'Garra', 'kind': 'melee', 'bonus': 8, 'damage': '1d6+2'},
          ],
          abilities: const []);
      expect(ids(caps), containsAll(['strike:0', 'basic:burrow']));
      expect(ids(caps), isNot(contains('basic:leap')));
    });
  });
}
