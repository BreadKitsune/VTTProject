import '../../rules/character.dart' show isLighterItem, isOilItem, isTorchItem, lightOf;
import 'pf2e_item_icons.dart';
import 'sf2e_item_icons.dart';

/// Ícone das fontes de luz e do que as acende (assets/icons/items/lighting):
/// tocha acesa/apagada, lamparinas a óleo e de cristal, lanternas sci-fi,
/// óleo e isqueiro. Lanternas do catálogo do PF2e usam a lamparina a óleo.
String? lightingIconPath(Map item, {bool sciFi = false}) {
  const dir = 'assets/icons/items/lighting';
  if (isOilItem(item)) return '$dir/frasco-oleo.png';
  if (isLighterItem(item)) return '$dir/isqueiro-medieval.png';
  final name = '${item['compendiumId'] ?? ''} ${item['name'] ?? ''}'.toLowerCase();
  final l = lightOf(item);
  if (l == null) {
    return !sciFi && RegExp(r'\b(lantern|lamparina|lampião)').hasMatch(name) ? '$dir/lamparina-oleo.png' : null;
  }
  final crystal = l.radius >= 8 || RegExp(r'crystal|cristal').hasMatch(name);
  if (sciFi) return crystal ? '$dir/lanterna-cristal.png' : '$dir/lanterna-sci-fi.png';
  if (isTorchItem(item)) return l.lit ? 'assets/icons/items/pf2e/tocha.png' : '$dir/tocha-apagada.png';
  return !l.flame || crystal ? '$dir/lamparina-cristal.png' : '$dir/lamparina-oleo.png';
}

/// Ícone padrão do item (suprimentos, luzes, PF2e e SF2e) (asset), ou null. [system] é o sistema da
/// campanha; itens do catálogo do Foundry também se identificam pelo uuid.
String? defaultItemIconPath(Map item, {String? system}) {
  // Suprimentos: ícone pelo estilo do jogo (fantasia medieval ou sci-fi).
  if (((item['tags'] as List?) ?? const []).contains('supplies')) {
    return system == 'sf2e' ? 'assets/icons/items/supplies/scifi.png' : 'assets/icons/items/supplies/medieval.png';
  }
  final uuid = '${item['uuid'] ?? ''}';
  final light = lightingIconPath(item, sciFi: uuid.startsWith('Compendium.sf2e.') || (uuid.isEmpty && system == 'sf2e'));
  if (light != null) return light;
  if (uuid.startsWith('Compendium.pf2e.') || (uuid.isEmpty && system == 'pf2e')) return pf2eItemIcon(item);
  final sf2e = uuid.startsWith('Compendium.sf2e.') || (uuid.isEmpty && system == 'sf2e');
  return sf2e ? sf2eItemIcon(item) : null;
}
