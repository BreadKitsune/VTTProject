/// Imagens de token do bestiário (José, 27/12).
///
/// Arquivos em `assets/creatures/<sistema>/<grupo>__<nome>.png` (256 px,
/// origem `../Assets/Imagens/Creatures/<Sistema>-bestiario/<grupo>/`).
/// Cada imagem vale para as criaturas cujo id casa com [CreatureArt.match]
/// e aparece na galeria das criaturas customizadas (campo `art`). Para uma
/// imagem nova: o PNG e uma linha aqui.
class CreatureArt {
  const CreatureArt(this.system, this.group, this.file, this.pt, this.en, [this.match]);

  final String system;

  /// criaturas, humanoides ou peoes.
  final String group;
  final String file;
  final String pt;
  final String en;

  /// Ids do bestiário que usam esta imagem (null: só pela galeria).
  final String? match;

  String get asset => 'assets/creatures/$system/${group}__$file.png';
  String name(bool pt) => pt ? this.pt : en;
}

const creatureArtGroups = ['criaturas', 'humanoides', 'peoes'];

const creatureArts = <CreatureArt>[
  // ---------------------------------------------------------------- PF2e
  CreatureArt('pf2e', 'criaturas', 'aranha_gigante', 'Aranha gigante', 'Giant spider', r'^(hunting|goliath|ogre|ether)_spider$'),
  CreatureArt('pf2e', 'criaturas', 'armadura_animada', 'Armadura animada', 'Animated armor', r'^animated_armor$'),
  CreatureArt('pf2e', 'criaturas', 'cubo_gelatinoso', 'Cubo gelatinoso', 'Gelatinous cube', r'gelatinous_cube'),
  CreatureArt('pf2e', 'criaturas', 'dragao_vermelho', 'Dragão vermelho', 'Red dragon', r'(cinder|red)_dragon$'),
  CreatureArt('pf2e', 'criaturas', 'driade', 'Dríade', 'Dryad', r'^dryad'),
  CreatureArt('pf2e', 'criaturas', 'esqueleto_guerreiro', 'Esqueleto guerreiro', 'Skeleton warrior', r'^(skeleton_guard|skeletal_champion|skeleton_infantry)$'),
  CreatureArt('pf2e', 'criaturas', 'fada_alada', 'Fada alada', 'Winged fairy', r'^(pixie|sprite|faerie.*|fairy.*)$'),
  CreatureArt('pf2e', 'criaturas', 'gargula', 'Gárgula', 'Gargoyle', r'gargoyle'),
  CreatureArt('pf2e', 'criaturas', 'goblin_saqueador', 'Goblin saqueador', 'Goblin raider', r'^goblin_(warrior|commando|pyro|war_chanter)$'),
  CreatureArt('pf2e', 'criaturas', 'grifo', 'Grifo', 'Griffon', r'^(griffon|gryphon)$'),
  CreatureArt('pf2e', 'criaturas', 'kobold_mineiro', 'Kobold mineiro', 'Kobold miner', r'^kobold_'),
  CreatureArt('pf2e', 'criaturas', 'medusa', 'Medusa', 'Medusa', r'^medusa$'),
  CreatureArt('pf2e', 'criaturas', 'mimico', 'Mímico', 'Mimic', r'^mimic$'),
  CreatureArt('pf2e', 'criaturas', 'minotauro', 'Minotauro', 'Minotaur', r'^minotaur'),
  CreatureArt('pf2e', 'criaturas', 'troll', 'Troll', 'Troll', r'(^|_)troll(_warleader)?$'),
  CreatureArt('pf2e', 'criaturas', 'urso_coruja', 'Urso-coruja', 'Owlbear', r'owlbear'),
  CreatureArt('pf2e', 'criaturas', 'vampiro', 'Vampiro', 'Vampire', r'^vampire_(servitor|count|mastermind)$'),
  CreatureArt('pf2e', 'criaturas', 'zumbi', 'Zumbi', 'Zombie', r'^(zombie_(shambler|brute|hulk)|plague_zombie|sulfur_zombie)$'),
  CreatureArt('pf2e', 'humanoides', 'bandido', 'Bandido', 'Bandit', r'^(bandit|brigand|highwayman)'),
  CreatureArt('pf2e', 'humanoides', 'capitao_da_guarda', 'Capitão da guarda', 'Guard captain', r'^guard_captain'),
  CreatureArt('pf2e', 'humanoides', 'guarda_com_penacho', 'Guarda com penacho', 'Plumed guard'),
  CreatureArt('pf2e', 'humanoides', 'guarda_da_cidade', 'Guarda da cidade', 'City guard', r'^(city_guard|watch_officer|halfling_street_watcher)$'),
  CreatureArt('pf2e', 'peoes', 'agricultor', 'Agricultor', 'Farmer', r'^(farmer|peasant)'),
  CreatureArt('pf2e', 'peoes', 'camponesa', 'Camponesa', 'Villager', r'^commoner'),
  CreatureArt('pf2e', 'peoes', 'ferreiro', 'Ferreiro', 'Blacksmith', r'smith$'),
  CreatureArt('pf2e', 'peoes', 'mercador', 'Mercador', 'Merchant', r'^merchant'),
  CreatureArt('pf2e', 'peoes', 'taverneira', 'Taverneira', 'Barkeep', r'^(barkeep|innkeeper)'),
  // ---------------------------------------------------------------- SF2e
  CreatureArt('sf2e', 'criaturas', 'akata', 'Akata', 'Akata', r'^akata'),
  CreatureArt('sf2e', 'criaturas', 'cao_cibernetico', 'Cão cibernético', 'Cyber hound', r'(cyber_?hound|robo_?hound)'),
  CreatureArt('sf2e', 'criaturas', 'caranguejo_alienigena', 'Caranguejo alienígena', 'Alien crab', r'crab'),
  CreatureArt('sf2e', 'criaturas', 'dragao_cosmico', 'Dragão cósmico', 'Cosmic dragon', r'^(young|adult|ancient)_\w+_dragon$'),
  CreatureArt('sf2e', 'criaturas', 'drone_de_vigilancia', 'Drone de vigilância', 'Surveillance drone', r'^(scout_drones|sihedron_drone|observer_class_security_robot)$'),
  CreatureArt('sf2e', 'criaturas', 'fantasma_de_astronauta', 'Fantasma de astronauta', 'Astronaut ghost', r'^digital_ghost'),
  CreatureArt('sf2e', 'criaturas', 'goblin_espacial', 'Goblin espacial', 'Space goblin', r'^space_goblin'),
  CreatureArt('sf2e', 'criaturas', 'gosma_alienigena', 'Gosma alienígena', 'Alien ooze', r'(_ooze$|_slime$)'),
  CreatureArt('sf2e', 'criaturas', 'gremlin_espacial', 'Gremlin espacial', 'Space gremlin', r'gremlin'),
  CreatureArt('sf2e', 'criaturas', 'guerreiro_do_enxame', 'Guerreiro do Enxame', 'Swarm warrior', r'^swarm_'),
  CreatureArt('sf2e', 'criaturas', 'lula_espacial', 'Lula espacial', 'Space squid', r'(squid|kraken)'),
  CreatureArt('sf2e', 'criaturas', 'necromante_cibernetico', 'Necromante cibernético', 'Cyber necromancer', r'^necrovite$'),
  CreatureArt('sf2e', 'criaturas', 'pirata_vesk', 'Pirata vesk', 'Vesk pirate', r'^vesk_'),
  CreatureArt('sf2e', 'criaturas', 'robo_de_seguranca', 'Robô de segurança', 'Security robot',
      r'^(repair|protection)_class_security_robot$|_class_soldier_robot$|^robotic_\w+_war_machine$'),
  CreatureArt('sf2e', 'criaturas', 'soldado_esqueletico', 'Soldado esquelético', 'Skeletal soldier', r'(skelet|bonecrusher)'),
  CreatureArt('sf2e', 'criaturas', 'squox', 'Squox', 'Squox', r'^(trained_)?squox$'),
  CreatureArt('sf2e', 'criaturas', 'verme_de_areia', 'Verme de areia', 'Sand worm', r'^dust_worm'),
  CreatureArt('sf2e', 'criaturas', 'zumbi_espacial', 'Zumbi espacial', 'Space zombie', r'^(cybernetic_zombie|zombie_shambler|void_zombie)$'),
  CreatureArt('sf2e', 'humanoides', 'capitao_pirata', 'Capitão pirata', 'Pirate captain', r'^free_captain'),
  CreatureArt('sf2e', 'humanoides', 'guarda_da_estacao', 'Guarda da estação', 'Station guard', r'^(security_goon|security_sharpshooter|aeon_guard_trooper|stillward_sentinel)$'),
  CreatureArt('sf2e', 'humanoides', 'pirata_espacial', 'Pirata espacial', 'Space pirate', r'^groggy_corsair$'),
  CreatureArt('sf2e', 'humanoides', 'saqueador_espacial', 'Saqueador espacial', 'Space raider', r'(raider|marauder)'),
  CreatureArt('sf2e', 'peoes', 'civil_de_capuz', 'Civil de capuz', 'Hooded civilian'),
  CreatureArt('sf2e', 'peoes', 'civil_de_macacao', 'Civil de macacão', 'Civilian in coveralls', r'^(admin|retail)_employee'),
  CreatureArt('sf2e', 'peoes', 'estivador', 'Estivador', 'Dockworker', r'^(dockworker|stevedore)'),
  CreatureArt('sf2e', 'peoes', 'mecanica', 'Mecânica', 'Mechanic', r'^mechanic'),
  CreatureArt('sf2e', 'peoes', 'mercador', 'Mercador', 'Merchant', r'^(merchant|entrepreneurial_agent|credshark)'),
];

/// Imagens de um sistema (para a galeria).
List<CreatureArt> creatureArtsOf(String system) => [for (final a in creatureArts) if (a.system == system) a];

final _compiled = <CreatureArt, RegExp>{};

/// Imagem do token de uma criatura: a escolhida (`art`, um asset) ou a do
/// bestiário pelo id (também o `baseId` de uma cópia ajustada).
String? creatureArtFor(String system, Map creature) {
  final own = creature['art'];
  if (own is String && own.startsWith('assets/creatures/')) return own;
  final ids = {'${creature['id'] ?? ''}', '${creature['baseId'] ?? ''}'}..remove('');
  for (final a in creatureArts) {
    if (a.system != system || a.match == null) continue;
    final re = _compiled[a] ??= RegExp(a.match!);
    if (ids.any(re.hasMatch)) return a.asset;
  }
  return null;
}
