import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/ui/sheet/ancestry_panel.dart';
import 'package:material_ui/material_ui.dart';

/// Textos do assistente por idioma (os mesmos do l10n).
const wizardLabels = {
  'pt': {
    'next': 'Próximo',
    'create': 'Criar personagem',
    'shop': 'Comprar equipamento',
    'shopDone': 'Concluir compras',
    'ancestryFeat': 'Talento de ancestralidade',
    'classFeat': 'Talento de classe',
    'classSkills': 'PERÍCIAS DA CLASSE:',
  },
  'en': {
    'next': 'Next',
    'create': 'Create character',
    'shop': 'Buy equipment',
    'shopDone': 'Finish shopping',
    'ancestryFeat': 'Ancestry feat',
    'classFeat': 'Class feat',
    'classSkills': 'CLASS SKILLS:',
  },
};

/// Percorre o assistente do modo catálogo (PF2e/SF2e) clicando como um
/// jogador: busca [ancestry], [background] e [klass] nas listas e preenche
/// o resto com a primeira opção válida de cada campo. Para no resumo e cria.
Future<void> driveCatalogWizard(WidgetTester tester,
    {required String name, required String ancestry, required String background, required String klass, String lang = 'pt'}) async {
  final l = wizardLabels[lang]!;
  final dialog = find.byType(AlertDialog).first;
  // Conteúdo da etapa (fora dos chips de etapa do título).
  Finder inDialog(Finder f) => find.descendant(of: find.descendant(of: dialog, matching: find.byType(SingleChildScrollView)).first, matching: f);
  bool nextEnabled() {
    final b = find.widgetWithText(FilledButton, l['next']!);
    return b.evaluate().isNotEmpty && tester.widget<FilledButton>(b).onPressed != null;
  }

  Future<void> tap(Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f, warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 200));
  }

  Future<void> next() async {
    expect(nextEnabled(), isTrue,
        reason: 'etapa deveria estar completa: ${tester.widgetList<Text>(inDialog(find.byType(Text))).map((t) => t.data).where((t) => t != null).join(' | ')}');
    await tap(find.widgetWithText(FilledButton, l['next']!));
  }

  Future<void> pickFromList(String query) async {
    await tester.enterText(inDialog(find.byType(TextField)).first, query);
    await tester.pump();
    // Em janela baixa o item pode ficar sob os filtros: aciona como o toque.
    final tile = inDialog(find.byType(ListTile)).first;
    await tester.ensureVisible(tile);
    await tester.pump();
    tester.widget<ListTile>(tile).onTap!();
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// Dropdowns vazios: a primeira opção habilitada (as já usadas ficam
  /// bloqueadas). Escolhe pelo próprio campo, como o menu faria.
  Future<void> fillDropdowns() async {
    final drops = inDialog(find.byType(DropdownButtonFormField<String?>));
    for (var round = 0; round < 12; round++) {
      final k = [
        for (var i = 0; i < drops.evaluate().length; i++)
          if (tester.widget<DropdownButtonFormField<String?>>(drops.at(i)).initialValue == null) i,
      ].firstOrNull;
      if (k == null) break;
      final w = tester.widget<DropdownButtonFormField<String?>>(drops.at(k));
      final button = tester.widget<DropdownButton<String?>>(find.descendant(of: drops.at(k), matching: find.byType(DropdownButton<String?>)));
      final item = button.items?.where((it) => it.value != null && it.enabled).firstOrNull;
      if (item == null) break;
      w.onChanged!(item.value);
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// Escolhas obrigatórias dos editores: a primeira opção de cada uma.
  Future<void> fillChoices() async {
    for (var i = 0; i < 8 && !nextEnabled(); i++) {
      final chips = inDialog(find.descendant(of: find.byType(AncestryChoicesEditor), matching: find.byType(FilterChip)));
      final free = [for (var k = 0; k < chips.evaluate().length; k++) if (!tester.widget<FilterChip>(chips.at(k)).selected) k];
      if (free.isEmpty) break;
      await tap(chips.at(free.first));
    }
  }

  // Nome
  await tester.enterText(inDialog(find.byType(TextField)).first, name);
  await tester.pump();
  await next();
  // Ancestralidade: primeira herança comum, aumentos e escolhas.
  await pickFromList(ancestry);
  await tap(inDialog(find.byType(ChoiceChip)).first);
  await fillDropdowns();
  await fillChoices();
  await next();
  // Antecedente
  await pickFromList(background);
  await fillDropdowns();
  await fillChoices();
  await next();
  // Classe: atributo-chave e eixos de escolha.
  await pickFromListByText(tester, inDialog, klass, tap);
  final chips = inDialog(find.byType(ChoiceChip));
  for (var k = 0; k < chips.evaluate().length && !nextEnabled(); k++) {
    await tap(chips.at(k));
  }
  await fillChoices();
  await next();
  // Atributos: quatro livres distintos (os primeiros que não estouram +4).
  final attrs = inDialog(find.byType(FilterChip));
  for (var k = 0; k < attrs.evaluate().length && !nextEnabled(); k++) {
    await tap(attrs.at(k));
  }
  await next();
  // Perícias: substitutas e as da classe.
  await fillChoices();
  final title = tester.widgetList<Text>(inDialog(find.byType(Text))).map((t) => t.data ?? '').firstWhere((t) => t.startsWith(l['classSkills']!));
  final max = int.parse(RegExp(r'/(\d+)').firstMatch(title)!.group(1)!);
  for (var i = 0; i < max && !nextEnabled(); i++) {
    final all = inDialog(find.byType(FilterChip));
    for (var k = 0; k < all.evaluate().length; k++) {
      final el = all.at(k);
      final inEditor = find.descendant(of: find.byType(AncestryChoicesEditor), matching: find.byWidget(tester.widget(el))).evaluate().isNotEmpty;
      if (!inEditor && !tester.widget<FilterChip>(el).selected) {
        await tap(el);
        break;
      }
    }
  }
  await next();
  // Talentos: o primeiro disponível de cada tipo.
  for (final t in [l['ancestryFeat']!, l['classFeat']!]) {
    final slot = inDialog(find.text(t));
    if (slot.evaluate().isEmpty) continue;
    await tap(slot.first);
    // A lista geral vem do pacote de assets (E/S real): espera carregar.
    for (var i = 0; i < 20 && (i == 0 || find.byType(CircularProgressIndicator).evaluate().isNotEmpty); i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    final picker = find.byType(AlertDialog).last;
    final cards = find.descendant(of: find.descendant(of: picker, matching: find.byType(Card)), matching: find.byType(ListTile));
    for (var k = 0; k < cards.evaluate().length; k++) {
      final tile = tester.widget<ListTile>(cards.at(k));
      if (tile.enabled && tile.onTap != null) {
        // Em telas baixas o centro do item pode ficar fora da área visível
        // do diálogo: aciona o item como o toque faria.
        tile.onTap!();
        await tester.pump(const Duration(milliseconds: 300));
        break;
      }
    }
  }
  await fillChoices();
  await next();
  // Magias (se houver): do fim para o começo até completar.
  if (find.text(l['shop']!).evaluate().isEmpty) {
    final sp = inDialog(find.byType(FilterChip));
    for (var k = sp.evaluate().length - 1; k >= 0 && !nextEnabled(); k--) {
      if (!tester.widget<FilterChip>(sp.at(k)).selected) await tap(sp.at(k));
    }
    await next();
  }
  // Equipamento
  await tap(find.text(l['shop']!));
  await tester.pump(const Duration(milliseconds: 500));
  await tester.tap(find.text(l['shopDone']!));
  await tester.pump(const Duration(milliseconds: 300));
  await next();
  await tap(find.widgetWithText(FilledButton, l['create']!));
  await tester.pump(const Duration(milliseconds: 400));
}

/// Classe pela busca do nome (lista sem campo de busca: rola até achar).
Future<void> pickFromListByText(WidgetTester tester, Finder Function(Finder) inDialog, String text, Future<void> Function(Finder) tap) async {
  final f = inDialog(find.widgetWithText(ListTile, text));
  if (f.evaluate().isNotEmpty) return tap(f.first);
  // Grade de classes (José, 31/12): toca no ícone pelo nome e em Continuar.
  final g = inDialog(find.ancestor(of: find.text(text), matching: find.byType(InkWell)));
  if (g.evaluate().isEmpty) return;
  await tester.ensureVisible(g.first);
  await tester.pumpAndSettle();
  // Toque perto do topo do ícone: em janela baixa o meio pode ficar fora.
  await tester.tapAt(tester.getTopLeft(g.first) + const Offset(20, 12));
  await tester.pump(const Duration(milliseconds: 200));
  final go = inDialog(find.byKey(const ValueKey('wiz-class-continue')));
  if (go.evaluate().isNotEmpty) await tap(go);
}

/// Classe na grade pelo id, seguida de Continuar (tela completa).
Future<void> pickClassTile(Finder Function(Finder) inDialog, String id, Future<void> Function(Finder) tap) async {
  await tap(inDialog(find.byKey(ValueKey('wiz-class-$id'))));
  await tap(inDialog(find.byKey(const ValueKey('wiz-class-continue'))));
}
