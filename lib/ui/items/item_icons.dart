import '../../rules/character.dart' show isLighterItem, isOilItem, isTorchItem, lightOf;
import 'pf2e_item_icons.dart';

/// Ícones dos itens do SF2e (assets/icons/items/sf2e/), pelo id do catálogo
/// (sem o grau: _commercial, _tactical...). Gerado da pasta de ícones do José.
const sf2eItemIcons = {
  'abadarcorp_travel_suit',
  'acid_dart_rifle',
  'aegis_series',
  'aeon_rifle',
  'arc_emitter',
  'arc_pistol',
  'arc_rifle',
  'armored_coat',
  'artillery_laser',
  'assassin_rifle',
  'aucturnite_chakram',
  'autotarget_rifle',
  'baton',
  'battery',
  'battle_ribbon',
  'battleglove',
  'bone_scepter',
  'boom_pistol',
  'breaching_gun',
  'carbon_skin',
  'card_slinger',
  'chem_tank',
  'coil_rifle',
  'crossbolter',
  'cryopike',
  'defiance_series',
  'defrex_hide',
  'disintegration_lash',
  'doshko',
  'dueling_sword',
  'electromag_grenade',
  'estex_suit',
  'fangblade',
  'flamethrower',
  'flash_grenade',
  'force_needle',
  'frag_grenade',
  'freebooter_armor',
  'grindblade',
  'gyrojet_pistol',
  'hammer',
  'hardlight_series',
  'hidden_soldier_armor',
  'incendiary_grenade',
  'knife',
  'kyokor_plating',
  'laser_pistol',
  'laser_rifle',
  'machine_gun',
  'magnetar_rifle',
  'medpatch',
  'microcord_armor',
  'nano_edge_rapier',
  'neural_lash',
  'painglaive',
  'phase_cutlass',
  'plasma_cannon',
  'plasma_caster',
  'plasma_doshko',
  'plasma_sword',
  'polyglove',
  'projectile_ammo',
  'pulse_gauntlet',
  'pulsecaster_pistol',
  'puzzleblade',
  'quilted_armor',
  'reaction_breacher',
  'rotating_pistol',
  'rotolaser',
  'scattergun',
  'screamer',
  'second_skin',
  'seeker_rifle',
  'semi_auto_pistol',
  'serum_of_healing',
  'shirren_eye_rifle',
  'shock_pad',
  'shock_truncheon',
  'shooting_starknife',
  'shotalashu_armor',
  'shuriken_drone',
  'singing_coil',
  'singing_spear',
  'skyfire_armor',
  'skyfire_sword',
  'smoke_grenade',
  'sonic_rifle',
  'starfall_pistol',
  'stellar_cannon',
  'streetsweeper',
  'swarmsuit',
  'tailblade',
  'talon',
  'tempweave',
  'thermal_dynafan',
  'thinplate',
  'veskarium_imperial_plate',
  'zero_cannon',
  'zero_knife',
  'zero_pistol',
};

/// Ids de consumíveis com nome diferente do arquivo.
const _aliases = {'healing_serum': 'serum_of_healing'};

const _grades = ['_commercial', '_tactical', '_advanced', '_superior', '_elite', '_ultimate', '_paragon'];

String _baseOf(String id) {
  for (final g in _grades) {
    if (id.endsWith(g)) return id.substring(0, id.length - g.length);
  }
  return id;
}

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
  if (!sf2e) return null;
  for (final raw in [item['compendiumId'], item['baseId'], if (item['compendiumId'] == null) item['id']]) {
    if (raw is! String || raw.isEmpty) continue;
    final base = _baseOf(raw);
    final id = _aliases[base] ?? base;
    if (sf2eItemIcons.contains(id)) return 'assets/icons/items/sf2e/${id.replaceAll('_', '-')}.png';
  }
  return null;
}
