/// Texto dos compêndios do Foundry (HTML + marcações de dados) em texto
/// legível para o app. Um ponto só para:
/// - `@UUID[...]{Rótulo}` → rótulo (ou o nome do documento resolvido);
/// - `@Check[reflex|dc:20|basic]` → "teste básico de Reflexos CD 20";
/// - `@Damage[2d6[fire]]` → "2d6 fire";
/// - `@Template[type:burst|distance:10]` → "explosão de 3 m";
/// - `[[/r 1d4]]{rótulo}`, `[[/act x]]{rótulo}`, `@Localize[...]`;
/// - tabelas HTML → linhas separadas por " | ".
///
/// Os trechos também saem como [FoundrySegment] para a interface montar
/// componentes (link, teste, dano, área) em vez de texto puro.
library;

/// Um pedaço de texto já convertido.
class FoundrySegment {
  const FoundrySegment(this.kind, this.text, {this.data = const {}});

  /// 'text', 'link', 'check', 'damage', 'template', 'roll', 'action'.
  final String kind;
  final String text;
  final Map<String, String> data;
}

/// Resolve um UUID literal para o nome do documento (null = desconhecido).
typedef UuidNamer = String? Function(String uuid);

final _uuid = RegExp(r'@UUID\[([^\]]+)\](?:\{([^}]*)\})?');
final _check = RegExp(r'@Check\[([^\]]+)\](?:\{([^}]*)\})?');
final _damage = RegExp(r'@Damage\[((?:[^\[\]]|\[[^\]]*\])+)\](?:\{([^}]*)\})?');
final _template = RegExp(r'@Template\[([^\]]+)\](?:\{([^}]*)\})?');
final _inline = RegExp(r'\[\[/(\w+) ([^\]]*?)\]\](?:\{([^}]*)\})?');
final _localize = RegExp(r'@Localize\[([^\]]+)\]');

const _templateNames = {'burst': 'burst', 'cone': 'cone', 'line': 'line', 'emanation': 'emanation'};

/// Pés → metros de jogo (5 pés = 1,5 m).
String feetToMeters(num feet) {
  final m = feet * 0.3;
  return m == m.roundToDouble() ? '${m.round()}' : m.toStringAsFixed(1).replaceAll('.', ',');
}

Map<String, String> _params(String body) {
  final out = <String, String>{};
  final parts = body.split('|');
  for (var i = 0; i < parts.length; i++) {
    final p = parts[i];
    final at = p.indexOf(':');
    if (at < 0) {
      out[i == 0 ? 'type' : p] = i == 0 ? p : 'true';
    } else {
      out[p.substring(0, at)] = p.substring(at + 1);
    }
  }
  return out;
}

String _lastSegment(String uuid) => uuid.split('.').last;

/// Converte as marcações em segmentos (o HTML já deve estar sem tags).
List<FoundrySegment> foundrySegments(String text, {UuidNamer? namer}) {
  final out = <FoundrySegment>[];
  final pattern = RegExp('${_uuid.pattern}|${_check.pattern}|${_damage.pattern}|${_template.pattern}|${_inline.pattern}|${_localize.pattern}');
  var at = 0;
  for (final m in pattern.allMatches(text)) {
    if (m.start > at) out.add(FoundrySegment('text', text.substring(at, m.start)));
    at = m.end;
    final s = m.group(0)!;
    RegExpMatch? x;
    if ((x = _uuid.firstMatch(s)) != null && s.startsWith('@UUID')) {
      final uuid = x!.group(1)!;
      out.add(FoundrySegment('link', x.group(2) ?? namer?.call(uuid) ?? _lastSegment(uuid), data: {'uuid': uuid}));
    } else if ((x = _check.firstMatch(s)) != null && s.startsWith('@Check')) {
      final p = _params(x!.group(1)!);
      final label = x.group(2);
      final type = p['type'] ?? '';
      final dc = p['dc'];
      final basic = p['basic'] == 'true' || p.containsKey('basic');
      out.add(FoundrySegment('check', label ?? '${basic ? 'basic ' : ''}$type${dc != null ? ' DC $dc' : ''}'.trim(), data: p));
    } else if ((x = _damage.firstMatch(s)) != null && s.startsWith('@Damage')) {
      final body = x!.group(1)!;
      final pretty = body
          .replaceAll(RegExp(r'@actor\.level'), 'level')
          .replaceAllMapped(RegExp(r'\[([a-z,-]+)\]'), (mm) => ' ${mm.group(1)!.replaceAll(',', ' ')}');
      out.add(FoundrySegment('damage', x.group(2) ?? pretty.trim(), data: {'formula': body}));
    } else if ((x = _template.firstMatch(s)) != null && s.startsWith('@Template')) {
      final p = _params(x!.group(1)!);
      final dist = num.tryParse(p['distance'] ?? '');
      final kind = _templateNames[p['type'] ?? p['type:']] ?? p['type'] ?? '';
      out.add(FoundrySegment('template', x.group(2) ?? '${dist == null ? '' : '${feetToMeters(dist)} m '}$kind'.trim(), data: p));
    } else if ((x = _inline.firstMatch(s)) != null && s.startsWith('[[')) {
      final cmd = x!.group(1)!;
      final body = x.group(2)!.trim();
      final label = x.group(3);
      if (cmd == 'act') {
        out.add(FoundrySegment('action', label ?? body.replaceAll('-', ' '), data: {'action': body}));
      } else {
        final formula = body.split('#').first.trim().replaceAllMapped(RegExp(r'\[([a-z,-]+)\]'), (mm) => ' ${mm.group(1)}');
        out.add(FoundrySegment('roll', label ?? formula, data: {'formula': body, 'gm': cmd == 'gmr' ? 'true' : 'false'}));
      }
    } else if ((x = _localize.firstMatch(s)) != null) {
      out.add(FoundrySegment('text', x!.group(1)!.split('.').last));
    }
  }
  if (at < text.length) out.add(FoundrySegment('text', text.substring(at)));
  return out;
}

/// HTML do Foundry → texto simples, com parágrafos, listas e tabelas.
String foundryHtmlToText(String? html, {UuidNamer? namer}) {
  if (html == null || html.isEmpty) return '';
  var t = html
      .replaceAll(RegExp(r'<hr\s*/?>'), '\n—\n')
      .replaceAll(RegExp(r'<br\s*/?>'), '\n')
      .replaceAll(RegExp(r'</(p|h[1-6]|section|thead|tbody|table)>'), '\n')
      .replaceAll(RegExp(r'<li[^>]*>'), '\n• ')
      .replaceAll(RegExp(r'</tr>'), '\n')
      .replaceAll(RegExp(r'</t[dh]>\s*<t[dh][^>]*>'), ' | ')
      .replaceAll(RegExp(r'<[^>]+>'), '');
  t = t
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");
  t = foundrySegments(t, namer: namer).map((s) => s.text).join();
  return t.replaceAll(RegExp(r'[ \t]+\n'), '\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
}

/// Primeira frase (resumo para listas).
String firstSentence(String text, {int max = 200}) {
  final line = text.split('\n').firstWhere((l) => l.trim().isNotEmpty && l.trim() != '—', orElse: () => '').trim();
  final dot = RegExp(r'[.!?](\s|$)').firstMatch(line);
  var s = dot == null ? line : line.substring(0, dot.start + 1);
  if (s.length > max) s = '${s.substring(0, max - 1)}…';
  return s;
}
