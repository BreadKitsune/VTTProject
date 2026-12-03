import 'package:material_ui/material_ui.dart';

/// Ícones das ações e magias (imagens brancas em assets/icons, tingidas).
///
/// Toda ação/magia tem um ícone principal; o auxiliar é opcional e só
/// enriquece o principal (fica menor, no canto). A moldura do botão indica o
/// tipo: azul magia, avermelhado ataque, amarelo classe, claro ação comum,
/// acinzentado indisponível.
enum ActionKind { spell, attack, classAction, basic, item, unavailable }

class ActionIconSpec {
  const ActionIconSpec(this.main, {this.aux, this.tint, this.auxTint, this.auxBehind, this.auxOpacity});

  /// O auxiliar vai atrás do principal (null = o padrão do auxiliar).
  final bool? auxBehind;

  /// Opacidade do auxiliar: 0.5 ou 1.0 (null = o padrão do auxiliar).
  final double? auxOpacity;

  bool get behind => auxBehind ?? auxStyle[aux]?.$1 ?? false;
  double get opacity => auxOpacity ?? auxStyle[aux]?.$2 ?? 1.0;

  /// Nome do ícone principal (arquivo assets/icons/main/NomeIcon.png).
  final String main;

  /// Nome do auxiliar (assets/icons/auxiliary/NomeAuxIcon.png), opcional.
  final String? aux;
  final Color? tint;
  final Color? auxTint;
}

/// Todos os ícones disponíveis (para dados que escolhem um pelo nome).
const mainIcons = [
  'Animal', 'Aura', 'BlastOrFlower', 'Boot', 'BowRanged', 'Brain', 'CarmenSpellLatim', 'Clouds', 'Devilish', 'Dice',
  'DragonBreath', 'FlightAction', 'Gear', 'GreatOrthodoxCross', 'GunRanged', 'HalfLightOrDarkness', 'Health', 'IceMagic',
  'Invis', 'Invocation', 'MagicCircle', 'MagicHat', 'OpenHandHoldingSpell', 'OpenHand', 'Person', 'PlayerOrPersonOrCreature',
  'PortalOrWave', 'PsyEye', 'RayOfSomething', 'Shield', 'Skull', 'SpeakOrBreath', 'Sword', 'Thunder', 'Tree',
  'UnknownOrSecret', 'UpArrow', 'WaterDroplet', 'WingsOrSlash',
];
const auxIcons = [
  'Arrows', 'Aux', 'Blast', 'CageOrBox', 'DoubleFang', 'Energy', 'FallingLeaves', 'Flaming', 'Health', 'LowFog', 'People',
  'Power', 'RaceTitle', 'Rain', 'RisingPower', 'Runes', 'Shields', 'SkullsOrAliens', 'VinePowersEnergy',
];

/// Padrão de cada auxiliar: (atrás do principal?, opacidade). Os auxiliares
/// têm o mesmo tamanho do principal; os de fundo (chamas, névoa, runas,
/// energia...) ficam atrás e meio transparentes, e os de detalhe (presas,
/// setas, cruz de cura, pessoas...) ficam na frente, inteiros.
const Map<String, (bool, double)> auxStyle = {
  'Arrows': (false, 1.0),
  'Aux': (true, 0.5),
  'Blast': (true, 0.5),
  'CageOrBox': (false, 1.0),
  'DoubleFang': (false, 1.0),
  'Energy': (true, 0.5),
  'FallingLeaves': (true, 0.5),
  'Flaming': (true, 0.5),
  'Health': (false, 1.0),
  'LowFog': (true, 0.5),
  'People': (true, 0.5),
  'Power': (true, 0.5),
  'RaceTitle': (false, 1.0),
  'Rain': (true, 0.5),
  'RisingPower': (true, 0.5),
  'Runes': (true, 0.5),
  'Shields': (true, 0.5),
  'SkullsOrAliens': (true, 0.5),
  'VinePowersEnergy': (true, 0.5),
};

String _mainPath(String name) => 'assets/icons/main/${name}Icon.png';
String _auxPath(String name) =>
    name == 'VinePowersEnergy' ? 'assets/icons/auxiliary/VinePowersEnergyAuxIcn.png' : 'assets/icons/auxiliary/${name}AuxIcon.png';

String buttonFrame(ActionKind kind) => switch (kind) {
      ActionKind.spell => 'assets/icons/buttons/BlueSkillButton.png',
      ActionKind.attack => 'assets/icons/buttons/ReddishSkillButton.png',
      ActionKind.classAction => 'assets/icons/buttons/YellowSkillButton.png',
      ActionKind.basic || ActionKind.item => 'assets/icons/buttons/PaleSkillButton.png',
      ActionKind.unavailable => 'assets/icons/buttons/GrayishSkillButon.png',
    };

/// Cor do ícone por tipo (os PNGs são brancos para poderem ser tingidos).
Color kindTint(ActionKind kind) => switch (kind) {
      ActionKind.spell => const Color(0xFFB9C8FF),
      ActionKind.attack => const Color(0xFFFFC2B0),
      ActionKind.classAction => const Color(0xFFFFE08A),
      ActionKind.basic || ActionKind.item => const Color(0xFFF2EAD8),
      ActionKind.unavailable => const Color(0xFF8C8C8C),
    };

/// Escolhe o ícone de uma ação/magia pelos dados. Um campo `icon` (e
/// `auxIcon`) no JSON sempre vence; sem ele, pelas palavras do nome/traços.
ActionIconSpec iconFor(Map<String, dynamic> data, {ActionKind kind = ActionKind.basic, bool ranged = false}) {
  final forced = data['icon'];
  if (forced is String && mainIcons.contains(forced)) {
    final aux = data['auxIcon'];
    final op = data['auxOpacity'];
    return ActionIconSpec(
      forced,
      aux: aux is String && auxIcons.contains(aux) ? aux : null,
      auxBehind: data['auxBehind'] is bool ? data['auxBehind'] as bool : null,
      auxOpacity: op is num ? (op >= 0.75 ? 1.0 : 0.5) : null,
    );
  }
  String text(Object? v) => v is Map ? '${v['en'] ?? ''} ${v['tr'] ?? ''}' : '${v ?? ''}';
  final t = '${text(data['name'])} ${(data['traits'] as List?)?.join(' ') ?? ''} ${data['school'] ?? ''} '
          '${data['damageType'] ?? ''}'
      .toLowerCase();
  bool has(List<String> words) => words.any(t.contains);

  if (kind == ActionKind.attack) {
    if (has(['gun', 'pistol', 'rifle', 'laser', 'shotgun', 'firearm', 'blaster'])) return const ActionIconSpec('GunRanged');
    if (ranged || has(['bow', 'crossbow', 'sling', 'dart', 'javelin', 'arco', 'besta'])) return const ActionIconSpec('BowRanged');
    if (has(['unarmed', 'fist', 'desarmado', 'claw', 'jaws', 'bite'])) return const ActionIconSpec('OpenHand', aux: 'DoubleFang');
    return const ActionIconSpec('Sword');
  }
  final spec = switch (t) {
    _ when has(['heal', 'cure', 'cura', 'vitality', 'restor', 'life', 'vida']) => const ActionIconSpec('Health', aux: 'Health'),
    _ when has(['fire', 'flame', 'burn', 'fogo', 'chama', 'ignit', 'inferno']) => const ActionIconSpec('BlastOrFlower', aux: 'Flaming'),
    _ when has(['cold', 'ice', 'frost', 'freez', 'gelo', 'frio', 'snow', 'winter']) => const ActionIconSpec('IceMagic'),
    _ when has(['lightning', 'electric', 'thunder', 'shock', 'storm', 'relâmpago', 'trov']) => const ActionIconSpec('Thunder', aux: 'Energy'),
    _ when has(['breath', 'sopro', 'dragon']) => const ActionIconSpec('DragonBreath'),
    _ when has(['summon', 'conjure', 'convoc', 'invoca', 'animate']) => const ActionIconSpec('Invocation', aux: 'People'),
    _ when has(['invisib', 'illusion', 'ilus', 'disguise', 'disfar', 'hide', 'esconder']) => const ActionIconSpec('Invis', aux: 'LowFog'),
    _ when has(['teleport', 'portal', 'gate', 'dimension', 'plane', 'step', 'passo']) => const ActionIconSpec('PortalOrWave'),
    _ when has(['charm', 'dominat', 'mental', 'mind', 'enchant', 'suggest', 'confus', 'sleep', 'mente']) => const ActionIconSpec('Brain'),
    _ when has(['detect', 'seek', 'see', 'scry', 'divination', 'clairvoy', 'sense', 'buscar', 'detectar']) => const ActionIconSpec('PsyEye'),
    _ when has(['shield', 'ward', 'protect', 'armor', 'escudo', 'prote', 'abjur', 'sanctuary']) => const ActionIconSpec('Shield', aux: 'Shields'),
    _ when has(['death', 'necro', 'undead', 'void', 'negative', 'morte', 'drain', 'curse', 'maldi']) => const ActionIconSpec('Skull', aux: 'SkullsOrAliens'),
    _ when has(['wind', 'air', 'cloud', 'fog', 'mist', 'vento', 'névoa', 'gust']) => const ActionIconSpec('Clouds'),
    _ when has(['water', 'acid', 'água', 'ácid', 'rain']) => const ActionIconSpec('WaterDroplet'),
    _ when has(['plant', 'vine', 'thorn', 'tree', 'wood', 'entangl', 'nature', 'planta', 'espinh']) => const ActionIconSpec('Tree', aux: 'VinePowersEnergy'),
    _ when has(['animal', 'beast', 'wild shape', 'forma animal']) => const ActionIconSpec('Animal'),
    _ when has(['fly', 'flight', 'levitat', 'feather', 'voo', 'jump', 'salto']) => const ActionIconSpec('FlightAction'),
    _ when has(['light', 'dark', 'sun', 'moon', 'luz', 'escur', 'shadow', 'sombra']) => const ActionIconSpec('HalfLightOrDarkness'),
    _ when has(['divine', 'holy', 'bless', 'sacred', 'divin', 'sagrad', 'bênç', 'smite']) => const ActionIconSpec('GreatOrthodoxCross', aux: 'Power'),
    _ when has(['fiend', 'devil', 'demon', 'hell', 'infern', 'diab']) => const ActionIconSpec('Devilish'),
    _ when has(['ray', 'bolt', 'missile', 'raio', 'beam']) => const ActionIconSpec('RayOfSomething'),
    _ when has(['command', 'speak', 'word', 'song', 'shout', 'comando', 'palavra', 'canção', 'anthem', 'hino']) => const ActionIconSpec('SpeakOrBreath'),
    _ when has(['aura', 'emanat']) => const ActionIconSpec('Aura'),
    _ when has(['stride', 'move', 'run', 'dash', 'passada', 'mover', 'speed', 'velocidade']) => const ActionIconSpec('Boot', aux: 'Arrows'),
    _ when has(['interact', 'grab', 'take', 'interagir', 'pegar']) => const ActionIconSpec('OpenHand'),
    _ when has(['recall', 'knowledge', 'lembrar', 'study']) => const ActionIconSpec('Brain', aux: 'Runes'),
    _ when has(['rage', 'fúria', 'fury', 'surge']) => const ActionIconSpec('PlayerOrPersonOrCreature', aux: 'RisingPower'),
    _ when has(['ready', 'delay', 'prepar']) => const ActionIconSpec('UpArrow'),
    _ when has(['craft', 'repair', 'tech', 'hack', 'gear', 'drone', 'mecân']) => const ActionIconSpec('Gear'),
    _ => null,
  };
  if (spec != null) return spec;
  return switch (kind) {
    ActionKind.spell => const ActionIconSpec('MagicCircle', aux: 'Runes'),
    ActionKind.classAction => const ActionIconSpec('Person', aux: 'RaceTitle'),
    ActionKind.item => const ActionIconSpec('MagicHat'),
    _ => const ActionIconSpec('UnknownOrSecret'),
  };
}

/// O botão desenhado: moldura colorida + ícone principal + auxiliar.
class ActionIcon extends StatelessWidget {
  const ActionIcon({super.key, required this.spec, required this.kind, this.size = 52});
  final ActionIconSpec spec;
  final ActionKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = spec.tint ?? kindTint(kind);
    final pad = EdgeInsets.all(size * 0.16);
    final main = Padding(
      padding: pad,
      child: Image.asset(_mainPath(spec.main), color: tint, colorBlendMode: BlendMode.srcIn, filterQuality: FilterQuality.medium),
    );
    final aux = spec.aux == null
        ? null
        : Padding(
            padding: pad,
            child: Opacity(
              opacity: spec.opacity,
              child: Image.asset(
                _auxPath(spec.aux!),
                color: spec.auxTint ?? Color.lerp(tint, Colors.white, 0.35),
                colorBlendMode: BlendMode.srcIn,
                filterQuality: FilterQuality.medium,
              ),
            ),
          );
    return SizedBox(
      width: size,
      height: size,
      child: Stack(fit: StackFit.expand, children: [
        Image.asset(buttonFrame(kind), fit: BoxFit.fill, filterQuality: FilterQuality.medium),
        if (aux != null && spec.behind) aux,
        main,
        if (aux != null && !spec.behind) aux,
      ]),
    );
  }
}

/// Ícone de ação, ação bônus ou reação (no lugar das bolinhas do turno).
class TurnResourceIcon extends StatelessWidget {
  const TurnResourceIcon({super.key, required this.kind, required this.available, this.size = 22});

  /// action, bonus ou reaction.
  final String kind;
  final bool available;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (path, color) = switch (kind) {
      'reaction' => ('assets/icons/ReactionIcon.png', const Color(0xFFFFB04C)),
      'bonus' => ('assets/icons/BonusAction.png', const Color(0xFFFFE45C)),
      _ => ('assets/icons/ActionIcon.png', const Color(0xFF6FE38A)),
    };
    return Image.asset(
      path,
      width: size,
      height: size,
      color: available ? color : Colors.white24,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.medium,
    );
  }
}
