// Cobertura da tradução PT-BR dos itens (nome, resumo, descrição) e lotes
// pendentes de descrição, já sem segmentos repetidos (variantes de grau).
//
// Uso: dart run tools/items_import/coverage.dart <saida_dir>
// Gera <saida_dir>/pendentes_<sistema>.json ({hash: {en, context}}) e
// imprime/grava tools/items_import/cobertura.json.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:hub_augusto_vtt/games/foundry_text.dart';

bool eligible(String line) {
  final s = line.trim();
  return s.isNotEmpty && RegExp(r'[A-Za-z]{2,}').hasMatch(s) && !RegExp(r'^[a-z0-9_\-.:]+$').hasMatch(s);
}

String hashOf(String s) => sha1.convert(utf8.encode(s)).toString().substring(0, 16);

Map<String, String> memoryOf(String path) {
  final f = File(path);
  if (!f.existsSync()) return {};
  final segs = (jsonDecode(f.readAsStringSync()) as Map)['segments'] as Map? ?? const {};
  return {for (final e in segs.entries) '${e.key}': '${e.value}'};
}

void main(List<String> args) {
  final outDir = Directory(args.isEmpty ? 'build/itens_tr' : args.first)..createSync(recursive: true);
  final report = <String, dynamic>{};
  for (final sys in ['pf2e', 'sf2e']) {
    final idx = (jsonDecode(File('games/$sys/_items.json').readAsStringSync()) as Map)['items'] as List;
    final detail = ((jsonDecode(File('games/$sys/_items_detail.json').readAsStringSync()) as Map)['items'] as Map).cast<String, dynamic>();
    final tr = ((jsonDecode(File('games/$sys/translations/pt.json').readAsStringSync()) as Map)['items'] as Map?) ?? const {};
    final memory = {
      ...memoryOf('games/$sys/translations/catalog/pt.json'),
      ...memoryOf('games/$sys/translations/items/pt.json'),
    };
    var names = 0, summaries = 0, community = 0, withDesc = 0;
    final segs = <String, Map<String, dynamic>>{};
    var occurrences = 0;
    for (final raw in idx) {
      final i = raw as Map;
      if (tr['items/${i['id']}/name'] != null) names++;
      final uuid = i['uuid'];
      final d = uuid == null ? null : detail[uuid] as Map?;
      // Resumo PT (tipo, nível, raridade, preço) sai dos campos: vale para
      // todo item com tipo e preço conhecidos ou avaliação pendente marcada.
      if (d != null && d['resumoPt'] != null || uuid == null) summaries++;
      if (d == null) continue;
      if (d['descEn'] != null && '${d['descEn']}'.isNotEmpty) withDesc++;
      if (d['descPt'] != null && '${d['descPt']}'.trim().isNotEmpty) {
        community++;
        continue;
      }
      for (final line in foundryHtmlToText(d['descEn'] as String?).split('\n')) {
        if (!eligible(line)) continue;
        occurrences++;
        final t = line.trim();
        final e = segs.putIfAbsent(hashOf(t), () => {'en': t, 'context': <String>[]});
        final ctx = e['context'] as List<String>;
        if (ctx.length < 3) ctx.add('items/${i['id']}');
      }
    }
    final covered = segs.keys.where(memory.containsKey).length;
    final pending = {for (final e in segs.entries) if (!memory.containsKey(e.key)) e.key: e.value};
    File('${outDir.path}/pendentes_$sys.json').writeAsStringSync(jsonEncode({'sistema': sys, 'segments': pending}));
    final words = pending.values.fold<int>(0, (a, e) => a + '${e['en']}'.split(RegExp(r'\s+')).length);
    report[sys] = {
      'itens': idx.length,
      'nomesPt': names,
      'resumosPt': summaries,
      'descricoes': withDesc,
      'descricoesComunitarias': community,
      'segmentosOcorrencias': occurrences,
      'segmentosUnicos': segs.length,
      'segmentosNaMemoria': covered,
      'segmentosPendentes': pending.length,
      'palavrasPendentes': words,
    };
  }
  final out = const JsonEncoder.withIndent(' ').convert(report);
  File('tools/items_import/cobertura.json').writeAsStringSync(out);
  stdout.writeln(out);
}
