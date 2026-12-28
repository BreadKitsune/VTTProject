import '../../rules/character.dart' show isLighterItem, isOilItem, isTorchItem, lightOf;
import '../../rules/ammo.dart' show ammoFamilyIcons, ammoIcon;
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

/// Ícones gerais (José, 28/12): mochilas, munição e textos/anotações.
const generalIconDir = 'assets/icons/items/general';

/// Ícones de texto, anotação e livro (filtro do seletor e das anotações).
const annotationIcons = [
  '$generalIconDir/nota-de-papel-comum.png',
  '$generalIconDir/anotacao-ensanguentada.png',
  '$generalIconDir/papiro-real.png',
  '$generalIconDir/manuscrito-anao.png',
  '$generalIconDir/manuscrito-elfico.png',
  '$generalIconDir/livro-empoeirado.png',
  '$generalIconDir/livro-real.png',
  '$generalIconDir/livro-de-magia.png',
];

bool isAnnotationIcon(String path) => annotationIcons.contains(path);

/// Ícone de mochila pelo tipo: mágica, militar, de aventureiro ou comum.
String? backpackIconPath(Map item) {
  final text = '${item['compendiumId'] ?? ''} ${item['baseId'] ?? ''} ${item['name'] ?? ''} ${item['nameEn'] ?? ''}'
      .toLowerCase()
      .replaceAll(RegExp(r"[\s'\-]+"), '_');
  final tags = ((item['tags'] as List?) ?? const []).map((t) => '$t');
  final bag = tags.contains('backpack') ||
      RegExp(r'backpack|mochila|adventurers?_pack|haversack|rucksack|bag_of_holding|kit_de_aventureiro').hasMatch(text);
  if (!bag) return null;
  final magic = item['magical'] == true ||
      ((item['traitIds'] as List?) ?? const []).contains('magical') ||
      RegExp(r'holding|extradimensional|magic|m[aá]gic|spacious|devour').hasMatch(text);
  if (magic) return '$generalIconDir/mochila-magica.png';
  if (RegExp(r'military|tactical|militar|t[aá]tic|ruck|combat').hasMatch(text)) return '$generalIconDir/mochila-militar.png';
  if (RegExp(r'adventurer|aventureir|_pack|kit').hasMatch(text)) return '$generalIconDir/mochila-de-aventureiro.png';
  return '$generalIconDir/mochila-comum.png';
}

/// Ícone padrão do item (munição, textos, mochilas, suprimentos, luzes, PF2e e SF2e) (asset), ou null. [system] é o sistema da
/// campanha; itens do catálogo do Foundry também se identificam pelo uuid.
String? defaultItemIconPath(Map item, {String? system}) {
  final fam = item['ammoFamily'];
  if (fam is String && ammoFamilyIcons.containsKey(fam)) {
    return ammoIcon(fam, magic: item['ammoFx'] != null || item['magical'] == true || ((item['traitIds'] as List?) ?? const []).contains('magical'));
  }
  if (item['kind'] == 'reading') return annotationIcons.first;
  final bag = backpackIconPath(item);
  if (bag != null) return bag;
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
