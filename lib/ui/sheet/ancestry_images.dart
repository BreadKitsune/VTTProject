import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';

/// Imagens que representam a ancestralidade (e as variantes, como a forma
/// humana de quem muda de forma), em `assets/races/<sistema>/<id>.png` e
/// `<id>-<variante>.png`. Sem imagem, não mostra nada. Serve também para as
/// classes ([folder] 'classes': `assets/classes/<sistema>/<id>.png`).
class AncestryImages extends StatelessWidget {
  const AncestryImages(
      {super.key, required this.systemId, required this.ancestry, this.height = 240, this.folder = 'races'});

  final String systemId;
  final Map<String, dynamic> ancestry;
  final double height;
  final String folder;

  static Future<Set<String>>? _assets;

  /// A lista já lida: com ela o widget desenha as imagens no primeiro
  /// quadro (sem a tela pular quando a lista chega).
  static Set<String>? _loaded;

  /// Assets de raça e de classe empacotados (lidos uma vez).
  static Future<Set<String>> assets([AssetBundle? bundle]) => _assets ??= () async {
        try {
          final m = await AssetManifest.loadFromAssetBundle(bundle ?? rootBundle);
          return _loaded =
              m.listAssets().where((a) => a.startsWith('assets/races/') || a.startsWith('assets/classes/')).toSet();
        } catch (_) {
          return _loaded = <String>{};
        }
      }();

  /// Para testes: troca a lista de assets conhecida.
  @visibleForTesting
  static void debugSetAssets(Set<String> v) {
    _loaded = v;
    _assets = Future.value(v);
  }

  /// "Awakened Animal" / "animal_desperto" → "awakened-animal".
  static String slug(String v) {
    const from = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
    const to = 'aaaaaeeeeiiiiooooouuuucn';
    final b = StringBuffer();
    for (final ch in v.toLowerCase().trim().split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString().replaceAll(RegExp(r'[\s_]+'), '-').replaceAll(RegExp(r'[^a-z0-9-]'), '').replaceAll(RegExp(r'-+'), '-');
  }

  /// Caminhos (principal primeiro, depois as variantes) e o rótulo da variante.
  static List<(String, String?)> imagesFor(String systemId, Map ancestry, Set<String> assets, {String folder = 'races'}) {
    final base = 'assets/$folder/${systemId.toLowerCase()}/';
    final name = ancestry['name'];
    final cands = <String>{
      slug('${ancestry['id'] ?? ''}'),
      for (final a in (ancestry['aliases'] as List?) ?? const []) slug('$a'),
      if (name is Map) ...[slug('${name['en'] ?? ''}'), slug('${name['pt'] ?? ''}')] else slug('${name ?? ''}'),
    }..removeWhere((c) => c.isEmpty);
    for (final c in cands) {
      final main = '$base$c.png';
      if (!assets.contains(main)) continue;
      final variants = assets.where((a) => a.startsWith('$base$c-') && a.endsWith('.png')).toList()..sort();
      return [
        (main, null),
        for (final v in variants) (v, v.substring(base.length + c.length + 1, v.length - 4)),
      ];
    }
    return const [];
  }

  @override
  Widget build(BuildContext context) {
    final known = _loaded;
    if (known != null) return _row(context, known);
    return FutureBuilder<Set<String>>(
      future: assets(DefaultAssetBundle.of(context)),
      builder: (context, snap) => _row(context, snap.data ?? const {}),
    );
  }

  Widget _row(BuildContext context, Set<String> known) {
    final s = context.strings;
    final imgs = imagesFor(systemId, ancestry, known, folder: folder);
    if (imgs.isEmpty) return const SizedBox.shrink();
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final (path, variant) in imgs)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                InkWell(
                  key: ValueKey('anc-img-${variant ?? 'main'}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _zoom(context, path),
                  child: Image.asset(path,
                      height: height,
                      cacheHeight: (height * dpr).round(),
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, _, _) => const SizedBox.shrink()),
                ),
                if (variant != null)
                  Text(s.has('wiz.variant.$variant') ? s.t('wiz.variant.$variant') : variant.replaceAll('-', ' '),
                      style: const TextStyle(fontSize: 11, fontStyle: FontStyle.italic)),
              ]),
            ),
        ]),
      ),
    );
  }

  void _zoom(BuildContext context, String path) => showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          backgroundColor: Colors.transparent,
          child: GestureDetector(
            onTap: () => Navigator.pop(ctx),
            child: InteractiveViewer(child: Image.asset(path, fit: BoxFit.contain)),
          ),
        ),
      );
}
