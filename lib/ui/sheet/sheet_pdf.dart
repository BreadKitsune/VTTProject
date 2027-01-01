import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Offset, Rect;
import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../../combat/ability_actions.dart';
import '../../core/l10n.dart';
import '../../rules/ancestry_rules.dart';
import '../../rules/character.dart';
import '../../rules/languages.dart';
import '../../rules/proficiencies.dart';
import '../../rules/rules_engine.dart';
import '../widgets/damage_icons.dart' show damageLabel;

/// Exportar a ficha para o PDF oficial do sistema (José, 31/12): os números,
/// listas e nomes que o VTT calcula vão para a ficha. O `fields.json` de
/// cada sistema diz onde: nomes dos campos do formulário (SF2e, o PDF
/// continua editável) ou, numa ficha sem formulário (PF2e Remaster), a
/// posição de cada informação (`layout`), escrita por cima da página.
class SheetPdf {
  /// Sistemas com a ficha oficial em `assets/sheets/<sistema>/`.
  static const systems = {'pf2e', 'sf2e'};

  static bool supports(String systemId) => systems.contains(systemId);

  /// O PDF preenchido.
  static Future<Uint8List> build(RulesEngine e, Character c, AppStrings s) async {
    final dir = 'assets/sheets/${e.system.id}';
    final template = (await rootBundle.load('$dir/sheet.pdf')).buffer.asUint8List();
    final fields = jsonDecode(await rootBundle.loadString('$dir/fields.json')) as Map<String, dynamic>;
    final values = sheetPdfValues(e, c, s);
    final layout = fields['layout'];
    return layout is Map<String, dynamic> ? drawPdfLayout(template, layout, values) : fillPdfForm(template, fields, values);
  }
}

/// Preenche o formulário: texto nos campos de texto, número N numa lista de
/// caixas (marca as N primeiras, como os graus T/E/M/L) e listas de linhas.
Uint8List fillPdfForm(List<int> template, Map<String, dynamic> fields, Map<String, Object?> values) {
  final doc = PdfDocument(inputBytes: template);
  final form = doc.form;
  final byName = <String, PdfField>{
    for (var i = 0; i < form.fields.count; i++) form.fields[i].name ?? '': form.fields[i],
  };
  void text(Object? name, String v) {
    final f = byName['$name'];
    if (f is! PdfTextBoxField || v.trim().isEmpty) return;
    final lines = v.split('\n');
    final longest = lines.fold<int>(1, (a, l) => max(a, l.length));
    final b = f.bounds;
    // Fonte que cabe na caixa (de 5 a 10 pt): pela altura das linhas e pela
    // largura da linha maior.
    final multi = lines.length > 1 || longest * 5.0 > b.width && b.height > 24;
    var size = min(10.0, multi ? b.height / (max(lines.length, (longest * 4.6 / b.width).ceil()) * 1.18) : b.height * 0.62);
    if (!multi) size = min(size, b.width / (longest * 0.52));
    size = size.clamp(5.0, 10.0);
    if (multi) f.multiline = true;
    f.font = PdfStandardFont(PdfFontFamily.helvetica, size);
    f.text = v;
  }

  // Coluna de uma tabela (nome, ações, grau...): uma linha por item, todas
  // as colunas com a mesma fonte para as linhas baterem; o que não cabe na
  // largura é cortado em vez de quebrar a linha.
  void column(Object? name, List<String> lines) {
    final f = byName['$name'];
    if (f is! PdfTextBoxField || lines.every((l) => l.trim().isEmpty)) return;
    final b = f.bounds;
    final size = min(10.0, b.height / (lines.length * 1.18)).clamp(4.0, 10.0);
    final fit = max(1, (b.width / (size * 0.5)).floor());
    f.multiline = true;
    f.font = PdfStandardFont(PdfFontFamily.helvetica, size);
    f.text = [for (final l in lines) l.length > fit ? '${l.substring(0, max(1, fit - 1))}…' : l].join('\n');
  }

  void check(Object? name, bool v) {
    final f = byName['$name'];
    if (f is PdfCheckBoxField) f.isChecked = v;
  }

  values.forEach((k, v) {
    final target = fields[k];
    if (target == null || v == null) return;
    if (target is List) {
      if (v is int) {
        for (var i = 0; i < target.length; i++) {
          check(target[i], i < v);
        }
      } else if (v is List) {
        for (var i = 0; i < min(target.length, v.length); i++) {
          final x = v[i];
          x is bool ? check(target[i], x) : text(target[i], '${x ?? ''}');
        }
      }
    } else if (v is PdfColumn) {
      column(target, v.lines);
    } else if (v is bool) {
      check(target, v);
    } else {
      text(target, '$v');
    }
  });
  final out = doc.saveSync();
  doc.dispose();
  return Uint8List.fromList(out);
}

/// Escreve os valores por cima de uma ficha sem formulário. Cada chave do
/// [layout] tem a página (`p`) e o retângulo em pontos (`r`: x, y, largura,
/// altura, a partir do canto de cima), ou as caixas T/E/M/L (`boxes`), ou
/// várias caixas lado a lado (`rows`). `a: 'c'` centraliza; `also` junta
/// listas de outras chaves; `pad` completa a lista até o tamanho de outra.
Uint8List drawPdfLayout(List<int> template, Map<String, dynamic> layout, Map<String, Object?> values) {
  final doc = PdfDocument(inputBytes: template);
  final ink = PdfSolidBrush(PdfColor(20, 20, 60));
  final pen = PdfPen(PdfColor(20, 20, 60), width: 0.9);
  PdfFont font(double size) => PdfStandardFont(PdfFontFamily.helvetica, size);
  Rect rect(List r) => Rect.fromLTWH((r[0] as num).toDouble(), (r[1] as num).toDouble(), (r[2] as num).toDouble(), (r[3] as num).toDouble());

  // Texto que cabe no retângulo: a maior fonte (de 10 a 4,5 pt) com que o
  // texto, quebrando nas palavras, não passa da altura.
  void text(PdfPage page, Rect b, String v, bool center) {
    // Linhas do texto quebrando nas palavras, nesta fonte.
    List<String> wrap(PdfFont f) {
      final out = <String>[];
      for (final para in v.split('\n')) {
        var line = '';
        for (final w in para.split(' ')) {
          final next = line.isEmpty ? w : '$line $w';
          if (line.isNotEmpty && f.measureString(next).width > b.width) {
            out.add(line);
            line = w;
          } else {
            line = next;
          }
        }
        out.add(line);
      }
      return out;
    }

    // A maior fonte (de 10 a 4,5 pt) com que as linhas cabem na altura.
    var size = min(10.0, b.height * 0.8);
    var lines = wrap(font(size));
    while (size > 4.5 && (lines.length * size * 1.2 > b.height + 0.5 || lines.any((l) => font(size).measureString(l).width > b.width + 0.5))) {
      size -= 0.5;
      lines = wrap(font(size));
    }
    final f = font(size);
    final lineH = size * 1.2;
    final top = b.top + max(0.0, (b.height - lines.length * lineH) / 2);
    final format = PdfStringFormat(alignment: center ? PdfTextAlignment.center : PdfTextAlignment.left, lineAlignment: PdfVerticalAlignment.middle);
    for (var i = 0; i < lines.length; i++) {
      page.graphics.drawString(lines[i], f, brush: ink, bounds: Rect.fromLTWH(b.left, top + i * lineH, b.width, lineH), format: format);
    }
  }

  // Coluna de tabela: uma linha por item, mesma fonte nas colunas vizinhas
  // (mesma altura e mesmo número de linhas), cortando o que não cabe.
  void column(PdfPage page, Rect b, List<String> lines, bool center) {
    if (lines.every((l) => l.trim().isEmpty)) return;
    final size = min(9.0, b.height / (lines.length * 1.25)).clamp(4.0, 9.0);
    final f = font(size);
    final lineH = size * 1.25;
    for (var i = 0; i < lines.length; i++) {
      var l = lines[i];
      while (l.length > 1 && f.measureString(l).width > b.width) {
        l = '${l.substring(0, l.length - 2)}…';
      }
      page.graphics.drawString(l, f,
          brush: ink,
          bounds: Rect.fromLTWH(b.left, b.top + i * lineH, b.width, lineH),
          format: PdfStringFormat(alignment: center ? PdfTextAlignment.center : PdfTextAlignment.left));
    }
  }

  // Caixa marcada com um X.
  void mark(PdfPage page, List box) {
    final x = (box[0] as num).toDouble(), y = (box[1] as num).toDouble(), s = (box[2] as num).toDouble();
    page.graphics.drawLine(pen, Offset(x + 0.6, y + 0.6), Offset(x + s - 0.6, y + s - 0.6));
    page.graphics.drawLine(pen, Offset(x + s - 0.6, y + 0.6), Offset(x + 0.6, y + s - 0.6));
  }

  List<Object?> listOf(String key) {
    final v = values[key];
    return v is PdfColumn ? v.lines : (v is List ? v : (v == null ? const [] : [v]));
  }

  layout.forEach((k, spec) {
    if (spec is! Map) return;
    final page = doc.pages[(spec['p'] as num).toInt()];
    final center = spec['a'] == 'c';
    Object? v = values[k];
    final also = spec['also'];
    if (also is List) v = [...listOf(k), for (final o in also) ...listOf('$o')];
    final pad = spec['pad'];
    if (pad != null) {
      final n = [...listOf('$pad'), for (final o in ((layout['$pad'] as Map?)?['also'] as List? ?? const [])) ...listOf('$o')].length;
      v = [...listOf(k), for (var i = listOf(k).length; i < n; i++) false];
    }
    if (v == null) return;
    if (spec['boxes'] is List) {
      final boxes = spec['boxes'] as List;
      if (v is int) {
        for (var i = 0; i < min(v, boxes.length); i++) {
          mark(page, boxes[i] as List);
        }
      }
      return;
    }
    if (spec['rows'] is List) {
      final rows = spec['rows'] as List;
      final list = listOf(k);
      for (var i = 0; i < min(rows.length, list.length); i++) {
        text(page, rect(rows[i] as List), '${list[i] ?? ''}', center);
      }
      return;
    }
    final b = rect(spec['r'] as List);
    if (v is PdfColumn || v is List) {
      column(page, b, [for (final x in (v is PdfColumn ? v.lines : v as List)) x is bool ? (x ? 'X' : '') : '${x ?? ''}'], center);
    } else if (v is bool) {
      if (v) text(page, b, 'X', true);
    } else if ('$v'.trim().isNotEmpty) {
      text(page, b, '$v', center);
    }
  });
  final out = doc.saveSync();
  doc.dispose();
  return Uint8List.fromList(out);
}

/// Valor de [sheetPdfValues] para uma coluna de tabela (ver [fillPdfForm]).
class PdfColumn {
  const PdfColumn(this.lines);
  final List<String> lines;
}

String _sg(num v) => v >= 0 ? '+${v.round()}' : '${v.round()}';

/// Metros do VTT para os pés da ficha (1,5 m = 5 pés).
String _feet(num m) => '${((m / 1.5).round() * 5)}';

String _bulk(num w) => w <= 0 ? '—' : (w < 1 ? 'L' : (w == w.roundToDouble() ? '${w.round()}' : '$w'));

/// Texto corrido de uma descrição do Foundry (sem tags e marcadores).
String _plain(String t) => t
    .replaceAllMapped(RegExp(r'@\w+\[[^\]]*\]\{([^}]*)\}'), (m) => m[1]!)
    .replaceAll(RegExp(r'@\w+\[[^\]]*\]'), '')
    .replaceAll(RegExp(r'<[^>]+>'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Custo em ações como na ficha impressa (1, 2, 3, R = reação, L = livre).
String _cost(Object? cost) {
  final t = '${cost ?? ''}'.toLowerCase();
  if (t.isEmpty) return '';
  final long = RegExp(r'minute|hour|day').hasMatch(t);
  if (t.contains('reaction')) return 'R';
  if (t.contains('free')) return 'L';
  if (!long && (t.contains('three') || t == '3')) return '3';
  if (!long && (t.contains('two') || t == '2')) return '2';
  if (!long && (t.contains('single') || t.contains('one') || t == '1' || t == 'action')) return '1';
  // Tempo longo, abreviado para caber na coluna ("10 minutes" → "10 min").
  return '${cost ?? ''}'.replaceAll(RegExp(r'\s*minutes?', caseSensitive: false), ' min').replaceAll(RegExp(r'\s*hours?', caseSensitive: false), ' h').trim();
}

/// Os valores da ficha, pelas chaves do `fields.json`. Só números e textos que
/// o VTT conhece; o resto do PDF fica em branco para escrever à mão.
Map<String, Object?> sheetPdfValues(RulesEngine e, Character c, AppStrings s) {
  final v = <String, Object?>{};
  final vars = e.variables(c);
  final derived = e.derived(c);
  final profs = currentProficiencies(e, c);
  int base(StatLine l) => l.parts.where((p) => !p.fromCondition).fold<num>(0, (a, p) => a + p.amount).round();

  // Identidade.
  v['name'] = c.name;
  v['player'] = c.owner;
  v['level'] = '${c.level}';
  v['xp'] = '${c.xp}';
  final anc = e.ancestryOf(c);
  v['ancestry'] = s.pick(anc?['name']);
  v['heritage'] = s.pick(e.heritageOf(c)?['name']);
  final size = e.sizeOf(c);
  if (size != null) v['size'] = s.has('anc.size.$size') ? s.t('anc.size.$size') : size;
  v['background'] = s.pick(e.backgroundOf(c)?['name']);
  final entries = e.classEntries(c);
  v['class'] = [for (final x in entries) s.pick(e.classById(x['classId'])?['name'])].where((t) => t.isNotEmpty).join(' / ');
  v['classNotes'] = [for (final x in entries) s.pick(e.subclassOf(x)?['name'])].where((t) => t.isNotEmpty).join(', ');

  // Atributos.
  for (final a in e.system.attributes) {
    v['attr.${a['id']}'] = _sg(e.modifier(c, '${a['id']}'));
  }

  // Defesas.
  v['ac'] = '${(derived['ac'] ?? 0).round()}';
  final dex = min(e.modifier(c, 'dex'), (vars['armor.dexCap'] ?? 99).toInt());
  v['ac.dex'] = _sg(dex);
  v['ac.prof'] = _sg(vars['armorRank'] ?? 0);
  final acItem = (vars['armor.itemBonus'] ?? 0) + (vars['items.acBonus'] ?? 0);
  if (acItem != 0) v['ac.item'] = _sg(acItem);
  if (e.hasShield(c)) {
    v['shield.bonus'] = _sg(vars['shield.bonus'] ?? 0);
    final sh = e.shieldItemOf(c);
    for (final (k, f) in [('hardness', 'shield.hardness'), ('hp', 'shield.maxHp'), ('bt', 'shield.bt')]) {
      if (sh?[k] is num) v[f] = '${sh![k]}';
    }
  }
  for (final k in armorCategories) {
    v['rank.armor.$k'] = profs.armor[k] ?? 0;
  }
  for (final def in e.saves) {
    final id = def['id'] as String;
    final line = e.save(c, def);
    final total = base(line);
    final attr = e.modifier(c, '${def['attribute']}');
    final rank = c.saveRanks[id] ?? 0;
    final prof = e.profFor(c, rank);
    v['save.$id'] = _sg(total);
    v['save.$id.attr'] = _sg(attr);
    v['save.$id.prof'] = _sg(prof);
    if (total - attr - prof != 0) v['save.$id.item'] = _sg(total - attr - prof);
    v['rank.save.$id'] = rank;
  }
  v['hp.max'] = '${e.maxHp(c)}';
  v['hp.current'] = '${c.hp}';
  if (c.tempHp > 0) v['hp.temp'] = '${c.tempHp}';
  final wounded = e.conditionValue(c, 'wounded');
  if (wounded > 0) v['wounded'] = '$wounded';
  v['conditions'] = [
    for (final x in c.conditions)
      if (x.id != 'wounded') '${s.pick(e.conditionDef(x.id)?['name'] ?? x.id)}${e.isValued(e.conditionDef(x.id) ?? const {}) && x.value > 0 ? ' ${x.value}' : ''}',
  ].join(', ');

  // Perícias (o Saber vai na primeira linha de Saber).
  for (final def in e.system.skills) {
    final id = '${def['id']}';
    final key = id == 'lore' ? 'lore1' : id;
    final rank = c.skillRanks[id] ?? 0;
    if (id == 'lore' && rank == 0) continue;
    final total = base(e.skill(c, def));
    final attr = def['attribute'] == null ? 0 : e.modifier(c, '${def['attribute']}');
    final prof = e.profFor(c, rank);
    v['skill.$key'] = _sg(total);
    v['skill.$key.attr'] = _sg(attr);
    v['skill.$key.prof'] = _sg(prof);
    if (total - attr - prof != 0) v['skill.$key.item'] = _sg(total - attr - prof);
    v['rank.skill.$key'] = rank;
  }
  if ((c.skillRanks['lore'] ?? 0) > 0) v['lore1.name'] = c.build['lore'] is String ? '${c.build['lore']}' : '';

  // Percepção, idiomas e deslocamento.
  final perc = e.otherChecks.where((o) => o['id'] == 'perception').firstOrNull;
  if (perc != null) {
    final rank = c.saveRanks['perception'] ?? 0;
    final total = base(e.save(c, perc));
    final attr = e.modifier(c, '${perc['attribute'] ?? 'wis'}');
    final prof = e.profFor(c, rank);
    v['perception'] = _sg(total);
    v['perception.attr'] = _sg(attr);
    v['perception.prof'] = _sg(prof);
    if (total - attr - prof != 0) v['perception.item'] = _sg(total - attr - prof);
    v['rank.perception'] = rank;
  }
  v['languages'] = [for (final l in spokenLanguages(e, c)) s.pick(Languages.name(l))].join(', ');
  v['speed'] = _feet(derived['speed'] ?? 0);
  v['specialMovement'] = [
    for (final m in e.speedsOf(c).entries)
      if (m.key != 'land' && m.value > 0) '${s.has('speed.${m.key}') ? s.t('speed.${m.key}') : m.key} ${_feet(m.value)}',
  ].join(', ');

  // Golpes: as armas empunhadas, corpo a corpo e à distância.
  final melee = <Attack>[], ranged = <Attack>[];
  for (final item in e.equippedWeapons(c)) {
    final a = e.attack(c, item);
    (a.base['ranged'] == true ? ranged : melee).add(a);
  }
  void strike(String k, Attack a) {
    num part(String label) => a.line.parts.where((p) => p.label == label).fold<num>(0, (x, p) => x + p.amount);
    final attr = a.line.parts.firstOrNull;
    v['$k.name'] = s.pick(a.item['name'] ?? a.base['name']);
    v['$k.attack'] = _sg(base(a.line));
    if (attr != null) v['$k.attr'] = _sg(attr.amount);
    v['$k.prof'] = _sg(part('prof'));
    if (part('item') != 0) v['$k.item'] = _sg(part('item'));
    v['$k.damage'] = '${a.damage} ${damageLabel(s, e.system.mapOf('damageTypes'), a.damageType)}'.trim();
    v['$k.traits'] = a.traits.join(', ');
    if (a.base['range'] is num) v['$k.range'] = _feet(a.base['range'] as num);
  }

  for (var i = 0; i < min(2, melee.length); i++) {
    strike('melee$i', melee[i]);
  }
  for (var i = 0; i < min(3, ranged.length); i++) {
    strike('ranged$i', ranged[i]);
  }
  for (final k in weaponCategories) {
    v['rank.weapon.$k'] = profs.weapons[k] ?? 0;
  }
  v['weapon.other'] = [for (final w in profs.specificWeapons) s.pick(e.weaponBase(w)?['name'] ?? w)].join(', ');
  if (entries.isNotEmpty) {
    v['classDc'] = '${(derived['class_dc'] ?? 0).round()}';
    if (c.keyAttribute != null) v['classDc.key'] = _sg(e.modifier(c, c.keyAttribute!));
    v['classDc.prof'] = _sg(e.profFor(c, profs.classDc));
  }

  // Página 2: talentos por nível e habilidades de classe.
  final feats = [for (final f in c.feats) (f, ((f['level'] as num?) ?? 1).toInt(), '${f['type'] ?? ''}')];
  String featsAt(String type, int level) => [
        for (final (f, l, t) in feats)
          if (t == type && l == level) s.featName(f),
      ].join(', ');
  // Habilidades da ancestralidade e da herança (as ações concedidas só
  // quando vêm delas, não da classe).
  const ancestral = {'ancestry', 'heritage', 'ability', 'option'};
  v['feat.ancestryAbilities'] = {
    for (final g in e.grantSources(c))
      if (g.kind == 'ability') s.pick(e.localizedAbility(g.record)['name']),
    for (final (g, a) in e.grants(c, 'action'))
      if (ancestral.contains(g.kind) || g.feat?['type'] == 'ancestry') s.pick(e.localizedAbility(actionGrantAbility(a))['name']),
  }.where((n) => n.isNotEmpty).join(', ');
  v['feat.ancestry1'] = featsAt('ancestry', 1);
  v['feat.backgroundSkill'] = featsAt('skill', 1);
  final features = entries.isEmpty ? const <Map<String, dynamic>>[] : e.featuresFor(c, entries.first);
  String featuresAt(int level) => [
        for (final f in features)
          if (((f['level'] as num?) ?? 0).toInt() == level) s.pick(f['name']),
      ].where((t) => t.isNotEmpty).join(', ');
  v['feat.class1'] = [featuresAt(1), featsAt('class', 1)].where((t) => t.isNotEmpty).join('\n');
  for (var l = 2; l <= 20; l++) {
    for (final type in ['skill', 'general', 'ancestry', 'class']) {
      final t = featsAt(type, l);
      if (t.isNotEmpty) v['feat.$type$l'] = t;
    }
    if (l.isOdd) v['feature$l'] = featuresAt(l);
  }

  // Inventário: vestidos, armas, consumíveis e o resto (na mão/na mochila).
  final equippedIds = c.equipped.values.toSet();
  final held = <Map<String, dynamic>>[], consumables = <Map<String, dynamic>>[], worn = <Map<String, dynamic>>[], weapons = <Map<String, dynamic>>[];
  for (final i in c.inventory) {
    if (i['kind'] == 'weapon' || e.weaponBase(i['baseId']) != null) {
      weapons.add(i);
    } else if (e.isConsumable(i)) {
      consumables.add(i);
    } else if (equippedIds.contains(i['id'])) {
      worn.add(i);
    } else {
      held.add(i);
    }
  }
  String itemName(Map<String, dynamic> i) {
    final q = ((i['qty'] as num?) ?? 1).toInt();
    return '${s.pick(i['name'])}${q > 1 ? ' ×$q' : ''}';
  }

  String itemBulk(Map<String, dynamic> i) => _bulk(e.itemWeight(i) * ((i['qty'] as num?) ?? 1));
  for (final (k, list) in [('held', held), ('consumable', consumables), ('worn', worn), ('weapons', weapons)]) {
    v['$k.name'] = [for (final i in list) itemName(i)];
    v['$k.bulk'] = [for (final i in list) itemBulk(i)];
  }
  v['worn.invested'] = [for (final i in worn) i['invested'] == true];
  // Volume total: inteiros mais os leves que sobram (10 leves = 1).
  final load = e.carriedLoad(c);
  final whole = load.floor(), light = ((load - whole) * 10).round();
  v['bulk'] = light == 0 ? '$whole' : (whole == 0 ? '${light}L' : '$whole + ${light}L');
  v['credits'] = '${e.moneyTotal(c)}';
  for (final m in c.money.entries) {
    if (m.value > 0) v['money.${m.key}'] = '${m.value}';
  }
  if ((c.money['upb'] ?? 0) > 0) v['upb'] = '${c.money['upb']}';

  // Página 3: o que o jogador escreveu e as ações da ficha.
  v['appearance'] = c.roleplay['appearance'] ?? '';
  v['attitude'] = c.roleplay['personality'] ?? '';
  v['deity'] = s.pick(e.deityOf(c)?['name']);
  v['notes'] = [c.notes, c.roleplay['backstory'] ?? ''].where((t) => t.trim().isNotEmpty).join('\n\n');
  final acts = <GrantedAction>[], reacts = <GrantedAction>[];
  for (final a in e.actionsOf(c)) {
    final k = _cost(a.cost);
    (k == 'R' || k == 'L' ? reacts : acts).add(a);
  }
  String effects(GrantedAction a) => _plain(s.pick(a.action['summary'] ?? a.ability['summary'] ?? a.action['text'] ?? a.ability['text'] ?? a.ability['description'] ?? ''));
  String traits(GrantedAction a) => [for (final t in ((a.action['traits'] ?? a.ability['traits']) as List? ?? const [])) s.pick(t)].join(', ');
  for (var i = 0; i < min(4, acts.length); i++) {
    final a = acts[i];
    v['action$i.name'] = s.pick(a.name);
    v['action$i.actions'] = _cost(a.cost);
    v['action$i.traits'] = traits(a);
    v['action$i.effects'] = effects(a);
  }
  for (var i = 0; i < min(4, reacts.length); i++) {
    final a = reacts[i];
    v['reaction$i.name'] = '${s.pick(a.name)} (${_cost(a.cost)})';
    v['reaction$i.traits'] = traits(a);
    v['reaction$i.trigger'] = _plain(s.pick(a.action['trigger'] ?? a.ability['trigger'] ?? ''));
    v['reaction$i.effects'] = effects(a);
  }

  // Página 4: magias.
  final attack = e.spellAttack(c), dc = e.spellDc(c);
  if (attack != null && dc != null) {
    final key = e.castingAbility(c);
    final keyMod = key == null ? 0 : e.modifier(c, key);
    final prof = e.profFor(c, profs.spell);
    v['spell.attack'] = _sg(attack);
    v['spell.attack.key'] = _sg(keyMod);
    v['spell.attack.prof'] = _sg(prof);
    v['spell.dc'] = '$dc';
    v['spell.dc.key'] = _sg(keyMod);
    v['spell.dc.prof'] = _sg(prof);
    v['rank.spell.attack'] = profs.spell;
    v['rank.spell.dc'] = profs.spell;
    final slots = e.spellSlots(c);
    v['slots'] = [for (final n in slots) '$n'];
    v['slotsLeft'] = [for (var r = 0; r < slots.length; r++) '${max(0, slots[r] - (c.slotsUsed['${r + 1}'] ?? 0))}'];
    v['cantripRank'] = '${(c.level + 1) ~/ 2}';
  }
  final known = [
    for (final k in c.spells)
      if (k['custom'] == true ? k : e.spellById(k['id']) case final sp?) (k, sp),
  ]..sort((a, b) => ((a.$2['level'] as num?) ?? 0).compareTo((b.$2['level'] as num?) ?? 0));
  String actions(Map sp) => _cost(sp['actions'] ?? sp['castingTime']);
  final cantrips = known.where((x) => e.isCantrip(x.$2) && x.$2['focus'] != true).toList();
  final focus = known.where((x) => x.$2['focus'] == true).toList();
  final ranked = known.where((x) => !e.isCantrip(x.$2) && x.$2['focus'] != true).toList();
  v['cantrips.name'] = PdfColumn([for (final x in cantrips) s.pick(x.$2['name'])]);
  v['cantrips.actions'] = PdfColumn([for (final x in cantrips) actions(x.$2)]);
  v['cantrips.prep'] = PdfColumn([for (final x in cantrips) x.$1['prepared'] == true ? 'X' : '']);
  if (focus.isNotEmpty) {
    v['focus.name'] = PdfColumn([for (final x in focus) s.pick(x.$2['name'])]);
    v['focus.actions'] = PdfColumn([for (final x in focus) actions(x.$2)]);
    v['focusRank'] = '${(c.level + 1) ~/ 2}';
  }
  // Coluna da esquerda e, passando de 40 linhas, a da direita.
  final cols = [ranked.take(40).toList(), ranked.skip(40).take(40).toList()];
  for (final (i, col) in cols.indexed) {
    final k = i == 0 ? 'spells' : 'spells2';
    if (col.isEmpty) continue;
    v['$k.name'] = PdfColumn([for (final x in col) s.pick(x.$2['name'])]);
    v['$k.actions'] = PdfColumn([for (final x in col) actions(x.$2)]);
    v['$k.rank'] = PdfColumn([for (final x in col) '${x.$2['level'] ?? ''}']);
    v['$k.prep'] = PdfColumn([for (final x in col) x.$1['prepared'] == true ? 'X' : '']);
  }
  final innate = e.innateSpellsOf(c);
  if (innate.isNotEmpty) {
    v['innate.name'] = PdfColumn([for (final sp in innate) s.pick(sp['name'])]);
    v['innate.actions'] = PdfColumn([for (final sp in innate) actions(sp)]);
    v['innate.freq'] = PdfColumn([
      for (final sp in innate) sp['atWill'] == true ? s.t('anc.atWill') : (sp['uses'] != null ? '${sp['uses']}/${s.t('pdf.day')}' : ''),
    ]);
  }
  v.removeWhere((k, x) => x is String && x.trim().isEmpty);
  return v;
}
