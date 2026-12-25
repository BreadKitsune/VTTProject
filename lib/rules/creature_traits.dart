/// Características de criaturas (sentidos e movimentos) com nome, descrição
/// e o que fazem no VTT. Servem ao bestiário, às fichas (ancestralidade) e à
/// mesa (visão e movimento dos tokens).
library;

/// Como um sentido funciona na mesa.
enum SenseUse {
  /// Visão especial (visão no escuro, penumbra, verdadeira): já entra no
  /// cálculo de visão do mapa.
  vision,

  /// Sentido preciso que não é visão (ecolocalização, percepção às cegas):
  /// mostra as criaturas no alcance mesmo no escuro.
  precise,

  /// Sentido impreciso (faro, sentido sísmico...): marca no mapa onde está a
  /// criatura que não se vê, sem mostrar o token.
  imprecise,

  /// Sem visão: o token não enxerga o mapa (só os outros sentidos).
  blind,

  /// Só descrição/lembrete para o mestre.
  note,
}

/// Quem um sentido impreciso/preciso alcança.
enum SenseTarget { any, ground, living, mind, wounded, water }

class CreatureTrait {
  const CreatureTrait(
    this.id,
    this.kind,
    this.pattern,
    this.name,
    this.description,
    this.vtt, {
    this.use = SenseUse.note,
    this.target = SenseTarget.any,
    this.defaultFeet,
  });

  final String id;

  /// 'sense' ou 'move'.
  final String kind;
  final String pattern;
  final Map<String, String> name;
  final Map<String, String> description;

  /// O que o VTT faz com ela.
  final Map<String, String> vtt;
  final SenseUse use;
  final SenseTarget target;

  /// Alcance quando a criatura não diz (pés).
  final int? defaultFeet;

  RegExp get regex => _regexes[id] ??= RegExp(pattern, caseSensitive: false);
  static final Map<String, RegExp> _regexes = {};
}

/// Uma característica citada num texto ("tremorsense (imprecise) 30 feet").
class TraitMention {
  const TraitMention(this.raw, this.trait, this.feet);
  final String raw;
  final CreatureTrait? trait;
  final int? feet;

  /// Alcance em casas de 5 pés (null = sem alcance).
  int? get squares {
    final ft = feet ?? trait?.defaultFeet;
    return ft == null ? null : (ft / 5).floor().clamp(1, 9999);
  }
}

const _vttImprecise = {
  'pt': 'No mapa: quem está no alcance e não é visto aparece como um contorno pulsando na casa dele (você sabe onde está, mas não o vê).',
  'en': 'On the map: creatures in range that you can\'t see show as a pulsing outline on their square (you know where they are, but can\'t see them).',
};

/// Glossário. A ordem importa: o mais específico vem antes (visão no escuro
/// maior antes de visão no escuro, faro de sangue antes de faro).
const creatureTraits = <CreatureTrait>[
  // ------------------------------------------------------------ sentidos
  CreatureTrait(
    'greater_darkvision', 'sense', r'greater darkvision|vis[aã]o no escuro maior',
    {'pt': 'Visão no escuro maior', 'en': 'Greater darkvision'},
    {
      'pt': 'Enxerga na escuridão, inclusive na escuridão mágica, como se fosse penumbra.',
      'en': 'Sees in darkness, even magical darkness, as if it were dim light.',
    },
    {
      'pt': 'No mapa: enxerga as casas escuras na linha de visão e também a escuridão mágica.',
      'en': 'On the map: sees dark squares in line of sight, magical darkness included.',
    },
    use: SenseUse.vision,
  ),
  CreatureTrait(
    'darkvision', 'sense', r'darkvision|vis[aã]o no escuro',
    {'pt': 'Visão no escuro', 'en': 'Darkvision'},
    {
      'pt': 'Enxerga na escuridão comum como se fosse penumbra, mas sem cores (em preto e branco). Escuridão mágica ainda cega.',
      'en': 'Sees in normal darkness as if it were dim light, but in black and white. Magical darkness still blinds it.',
    },
    {
      'pt': 'No mapa: enxerga as casas escuras na linha de visão, em preto e branco.',
      'en': 'On the map: sees dark squares in line of sight, in black and white.',
    },
    use: SenseUse.vision,
  ),
  CreatureTrait(
    'low_light_vision', 'sense', r'low[- ]?light vision|vis[aã]o na penumbra',
    {'pt': 'Visão na penumbra', 'en': 'Low-light vision'},
    {
      'pt': 'Enxerga na penumbra como se fosse luz plena: a penumbra não esconde nada dela. Na escuridão total, não vê.',
      'en': 'Sees in dim light as if it were bright light, so dim light doesn\'t conceal anything from it. It can\'t see in total darkness.',
    },
    {
      'pt': 'No mapa: a penumbra é vista inteira, sem o limite de alcance da visão comum.',
      'en': 'On the map: dim areas are fully seen, without the normal sight range limit.',
    },
    use: SenseUse.vision,
  ),
  CreatureTrait(
    'truesight', 'sense', r'true ?sight|true ?seeing|vis[aã]o verdadeira',
    {'pt': 'Visão verdadeira', 'en': 'Truesight'},
    {
      'pt': 'Vê as coisas como realmente são: atravessa ilusões, disfarces, metamorfoses e invisibilidade no alcance.',
      'en': 'Sees things as they really are: pierces illusions, disguises, shapechanges and invisibility in range.',
    },
    {
      'pt': 'No mapa: desfaz o disfarce de quem entra no alcance e enxerga em cores mesmo no escuro.',
      'en': 'On the map: removes the disguise of anyone entering its range and sees in color even in darkness.',
    },
    use: SenseUse.vision,
  ),
  CreatureTrait(
    'see_the_unseen', 'sense', r'see the unseen|see invisib|ver o invis[ií]vel',
    {'pt': 'Ver o invisível', 'en': 'See the unseen'},
    {
      'pt': 'Enxerga criaturas e objetos invisíveis ou etéreos como se estivessem visíveis.',
      'en': 'Sees invisible or ethereal creatures and objects as if they were visible.',
    },
    {
      'pt': 'Lembrete para o mestre: invisibilidade não esconde nada desta criatura.',
      'en': 'GM reminder: invisibility hides nothing from this creature.',
    },
  ),
  CreatureTrait(
    'echolocation', 'sense', r'echolocation|ecolocaliza',
    {'pt': 'Ecolocalização', 'en': 'Echolocation'},
    {
      'pt': 'Usa a audição como sentido preciso no alcance: percebe tudo ao redor pelo eco, mesmo no escuro. Ficar surdo anula.',
      'en': 'Uses hearing as a precise sense within range: perceives its surroundings by echoes, even in darkness. Being deafened negates it.',
    },
    {
      'pt': 'No mapa: as criaturas no alcance aparecem mesmo no escuro ou fora da linha de visão.',
      'en': 'On the map: creatures in range show up even in darkness or out of line of sight.',
    },
    use: SenseUse.precise,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'blindsight', 'sense', r'blind ?sight|blind ?sense|percep[cç][aã]o [aà]s cegas',
    {'pt': 'Percepção às cegas', 'en': 'Blindsight'},
    {
      'pt': 'Percebe o que está no alcance sem depender da visão, com precisão.',
      'en': 'Precisely perceives everything within range without relying on sight.',
    },
    {
      'pt': 'No mapa: as criaturas no alcance aparecem mesmo no escuro ou fora da linha de visão.',
      'en': 'On the map: creatures in range show up even in darkness or out of line of sight.',
    },
    use: SenseUse.precise,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'blood_scent', 'sense', r'blood ?scent|blood ?sense|faro de sangue|sentir sangue',
    {'pt': 'Faro de sangue', 'en': 'Blood scent'},
    {
      'pt': 'Sente o cheiro de sangue: percebe criaturas feridas no alcance (sentido impreciso).',
      'en': 'Smells blood: senses wounded creatures within range (imprecise sense).',
    },
    _vttImprecise,
    use: SenseUse.imprecise,
    target: SenseTarget.wounded,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'detect_magic', 'sense', r'detect magic|magic ?sense|smell magic|sentir magia|detectar magia',
    {'pt': 'Sentir magia', 'en': 'Detect magic'},
    {
      'pt': 'Percebe a presença de magia ao redor (sem saber os detalhes).',
      'en': 'Senses the presence of magic nearby (without its details).',
    },
    {
      'pt': 'Lembrete para o mestre: avise quando houver magia ativa no alcance.',
      'en': 'GM reminder: tell the player when active magic is in range.',
    },
  ),
  CreatureTrait(
    'scent', 'sense', r'\bscent|\bfaro|\bolfato',
    {'pt': 'Faro', 'en': 'Scent'},
    {
      'pt': 'Sente criaturas e objetos pelo cheiro, como sentido impreciso. Sem alcance escrito, vale 9 m (30 pés); o vento pode atrapalhar.',
      'en': 'Senses creatures and objects by smell as an imprecise sense. With no range listed it is 30 feet; wind can interfere.',
    },
    _vttImprecise,
    use: SenseUse.imprecise,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'tremorsense', 'sense', r'tremorsense|sentido s[ií]smico',
    {'pt': 'Sentido sísmico', 'en': 'Tremorsense'},
    {
      'pt': 'Sente vibrações pelo chão: percebe criaturas que tocam o mesmo chão no alcance (impreciso). Não sente quem voa.',
      'en': 'Feels vibrations through the ground: senses creatures touching the same surface within range (imprecise). It can\'t sense flying creatures.',
    },
    {
      'pt': 'No mapa: quem está no chão, no alcance e não é visto aparece como um contorno pulsando. Quem voa não aparece.',
      'en': 'On the map: creatures on the ground in range that you can\'t see show as a pulsing outline. Flying creatures don\'t.',
    },
    use: SenseUse.imprecise,
    target: SenseTarget.ground,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'lifesense', 'sense', r'lifesense|sentir vida|sentido vital',
    {'pt': 'Sentir vida', 'en': 'Lifesense'},
    {
      'pt': 'Sente a essência vital de criaturas vivas e mortas-vivas no alcance. Constructos não são percebidos.',
      'en': 'Senses the vital essence of living and undead creatures within range. Constructs aren\'t sensed.',
    },
    {
      'pt': 'No mapa: criaturas (menos constructos) no alcance que não são vistas aparecem como um contorno pulsando.',
      'en': 'On the map: creatures (except constructs) in range that you can\'t see show as a pulsing outline.',
    },
    use: SenseUse.imprecise,
    target: SenseTarget.living,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'infrared', 'sense', r'infrared|heat ?sense|thermal|vis[aã]o t[eé]rmica',
    {'pt': 'Visão térmica', 'en': 'Heat sense'},
    {
      'pt': 'Percebe o calor dos corpos: nota criaturas quentes no alcance mesmo sem vê-las.',
      'en': 'Perceives body heat: notices warm creatures within range even without seeing them.',
    },
    {
      'pt': 'No mapa: criaturas vivas no alcance que não são vistas aparecem como um contorno pulsando.',
      'en': 'On the map: living creatures in range that you can\'t see show as a pulsing outline.',
    },
    use: SenseUse.imprecise,
    target: SenseTarget.living,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'wavesense', 'sense', r'wave ?sense|water ?sense|sentir ondas',
    {'pt': 'Sentir ondas', 'en': 'Wavesense'},
    {
      'pt': 'Sente o movimento na água: percebe criaturas dentro da água no alcance (impreciso).',
      'en': 'Feels movement in water: senses creatures in the water within range (imprecise).',
    },
    {
      'pt': 'No mapa: quem está em casas de água, no alcance e não é visto aparece como um contorno pulsando.',
      'en': 'On the map: creatures on water squares in range that you can\'t see show as a pulsing outline.',
    },
    use: SenseUse.imprecise,
    target: SenseTarget.water,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'motion_sense', 'sense', r'motion ?sense|sentir movimento',
    {'pt': 'Sentir movimento', 'en': 'Motion sense'},
    {
      'pt': 'Percebe criaturas e objetos que se movem no alcance (impreciso).',
      'en': 'Senses moving creatures and objects within range (imprecise).',
    },
    _vttImprecise,
    use: SenseUse.imprecise,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'thoughtsense', 'sense', r'thought ?sense|telepathy sense|sentir pensamentos',
    {'pt': 'Sentir pensamentos', 'en': 'Thoughtsense'},
    {
      'pt': 'Sente as mentes ao redor: percebe criaturas com mente no alcance (impreciso). Criaturas sem mente passam despercebidas.',
      'en': 'Senses nearby minds: notices creatures with a mind within range (imprecise). Mindless creatures go unnoticed.',
    },
    {
      'pt': 'No mapa: criaturas com mente no alcance que não são vistas aparecem como um contorno pulsando.',
      'en': 'On the map: creatures with a mind in range that you can\'t see show as a pulsing outline.',
    },
    use: SenseUse.imprecise,
    target: SenseTarget.mind,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'emotion_sense', 'sense', r'fear ?sense|emotion ?sense|taste fear|sentir emo',
    {'pt': 'Sentir emoções', 'en': 'Emotion sense'},
    {
      'pt': 'Percebe emoções (como medo) das criaturas ao redor.',
      'en': 'Senses the emotions (such as fear) of nearby creatures.',
    },
    _vttImprecise,
    use: SenseUse.imprecise,
    target: SenseTarget.mind,
    defaultFeet: 30,
  ),
  CreatureTrait(
    'techsense', 'sense', r'tech ?sense|electromagnetic|radar|camera ?vision|detect metal|magnetic sense|electric ?sense',
    {'pt': 'Sentido tecnológico', 'en': 'Techsense'},
    {
      'pt': 'Percebe tecnologia, eletricidade ou metal ao redor (sinais, aparelhos, armaduras).',
      'en': 'Senses technology, electricity or metal nearby (signals, devices, armor).',
    },
    {
      'pt': 'Lembrete para o mestre: informe aparelhos e criaturas tecnológicas no alcance.',
      'en': 'GM reminder: point out devices and tech creatures in range.',
    },
  ),
  CreatureTrait(
    'no_vision', 'sense', r'no vision|sem vis[aã]o|vestigial eyes',
    {'pt': 'Sem visão', 'en': 'No vision'},
    {
      'pt': 'Não tem olhos funcionais: é imune ao que depende da visão (cegueira, padrões visuais), mas só percebe pelos outros sentidos.',
      'en': 'Has no working eyes: immune to sight-based effects (blinded, visual patterns), but only perceives through its other senses.',
    },
    {
      'pt': 'No mapa: o token não revela o mapa pela visão; só os outros sentidos dele mostram criaturas.',
      'en': 'On the map: the token reveals nothing by sight; only its other senses show creatures.',
    },
    use: SenseUse.blind,
  ),
  CreatureTrait(
    'light_blindness', 'sense', r'light blindness|cegueira [aà] luz|cegueira luminosa',
    {'pt': 'Cegueira à luz', 'en': 'Light blindness'},
    {
      'pt': 'A luz plena atrapalha: ao entrar em luz intensa pela primeira vez, fica cego por um tempo e depois ofuscado enquanto estiver nela.',
      'en': 'Bright light hurts it: when first exposed to bright light it is blinded for a while, then dazzled while it stays in the light.',
    },
    {
      'pt': 'Lembrete para o mestre: aplique cego/ofuscado quando a criatura entrar em luz plena.',
      'en': 'GM reminder: apply blinded/dazzled when the creature enters bright light.',
    },
  ),
  CreatureTrait(
    'weather_vision', 'sense', r'smoke vision|snow vision|mist ?vision|fog vision|sandstorm sight|storm ?sight|vis[aã]o na (fuma[cç]a|neve|n[eé]voa)',
    {'pt': 'Visão através de fumaça, neve ou névoa', 'en': 'Smoke, snow or mist vision'},
    {
      'pt': 'Ignora a camuflagem causada por esse tipo de obstrução (fumaça, neve, névoa, tempestade de areia).',
      'en': 'Ignores concealment caused by that kind of obscurement (smoke, snow, mist, sandstorm).',
    },
    {
      'pt': 'Lembrete para o mestre: não aplique camuflagem dessas fontes contra esta criatura.',
      'en': 'GM reminder: don\'t apply concealment from those sources against this creature.',
    },
  ),
  CreatureTrait(
    'all_around_vision', 'sense', r'all[- ]around vision|vis[aã]o panor[aâ]mica',
    {'pt': 'Visão panorâmica', 'en': 'All-around vision'},
    {
      'pt': 'Vê em todas as direções ao mesmo tempo: não pode ser flanqueada nem pega desprevenida por estar de costas.',
      'en': 'Sees in all directions at once: it can\'t be flanked or caught off guard from behind.',
    },
    {
      'pt': 'Lembrete para o mestre: ignore o flanco contra esta criatura.',
      'en': 'GM reminder: ignore flanking against this creature.',
    },
  ),
  CreatureTrait(
    'web_sense', 'sense', r'web ?sense|sentido da teia',
    {'pt': 'Sentir teia', 'en': 'Web sense'},
    {
      'pt': 'Sente, com precisão, qualquer criatura que toque as teias dela.',
      'en': 'Precisely senses any creature touching its webs.',
    },
    {
      'pt': 'Lembrete para o mestre: quem toca as teias é localizado.',
      'en': 'GM reminder: anyone touching its webs is located.',
    },
  ),
  CreatureTrait(
    'status_sight', 'sense', r'painsight|status sight|vis[aã]o da dor',
    {'pt': 'Ver ferimentos', 'en': 'Status sight'},
    {
      'pt': 'Vê, de relance, o quão ferida está cada criatura ao redor.',
      'en': 'Can tell at a glance how hurt each nearby creature is.',
    },
    {
      'pt': 'Lembrete para o mestre: esta criatura sabe quem está mais ferido.',
      'en': 'GM reminder: this creature knows who is most hurt.',
    },
  ),
  // Sentido próprio da criatura ("entropy sense", "x-ray vision"...): só descrição.
  CreatureTrait(
    'special_sense', 'sense', r'\((?:im)?precise\)|sense|sight|vision|hearing|location|network|reception|sentido|vis[aã]o',
    {'pt': 'Sentido especial', 'en': 'Special sense'},
    {
      'pt': 'Um sentido próprio desta criatura. Preciso funciona como a visão para localizar; impreciso só diz onde algo está. Os detalhes ficam nas habilidades da criatura.',
      'en': 'A sense of this creature\'s own. A precise sense pinpoints like sight; an imprecise one only tells where something is. Details are in the creature\'s abilities.',
    },
    {
      'pt': 'Lembrete para o mestre: confira nas habilidades o que esse sentido percebe.',
      'en': 'GM reminder: check its abilities for what this sense detects.',
    },
  ),
  // ------------------------------------------------------------ movimento
  CreatureTrait(
    'unfettered_movement', 'move', r'unfettered movement|movimento desimpedido|movimento livre',
    {'pt': 'Movimento desimpedido', 'en': 'Unfettered movement'},
    {
      'pt': 'Não é atrapalhada por terreno difícil (nem o maior), superfícies estreitas ou instáveis, e escapa com facilidade de quem tenta prendê-la.',
      'en': 'Isn\'t slowed by difficult terrain (even greater), narrow or uneven surfaces, and easily slips out of grabs.',
    },
    {
      'pt': 'No mapa: não paga terreno difícil.',
      'en': 'On the map: pays no difficult terrain cost.',
    },
  ),
  CreatureTrait(
    'earth_glide', 'move', r'earth glide|deslizar pela terra',
    {'pt': 'Deslizar pela terra', 'en': 'Earth glide'},
    {
      'pt': 'Atravessa terra e pedra com o deslocamento de escavação, sem deixar túnel.',
      'en': 'Moves through earth and stone at its burrow Speed without leaving a tunnel.',
    },
    {
      'pt': 'No mapa: use o modo Cavar em "Movimentação"; atravessa desníveis do relevo.',
      'en': 'On the map: use the Burrow mode under "Movement"; it crosses relief changes.',
    },
  ),
  CreatureTrait(
    'water_walk', 'move', r'water walk|andar sobre a [aá]gua|caminhar na [aá]gua',
    {'pt': 'Andar sobre a água', 'en': 'Water walk'},
    {
      'pt': 'Anda sobre a superfície de líquidos como se fosse chão firme.',
      'en': 'Walks on the surface of liquids as if they were solid ground.',
    },
    {
      'pt': 'No mapa: a água não conta como terreno difícil.',
      'en': 'On the map: water doesn\'t count as difficult terrain.',
    },
  ),
  CreatureTrait(
    'terrain_passage', 'move',
    r'(swamp|forest|jungle|ice|scree|woodland) (passage|stride|strider)|walk through plants|passo da (floresta|selva|mata)',
    {'pt': 'Passagem pelo terreno', 'en': 'Terrain passage'},
    {
      'pt': 'Ignora o terreno difícil do ambiente citado (pântano, floresta, selva, gelo, cascalho, plantas).',
      'en': 'Ignores difficult terrain from the named environment (swamp, forest, jungle, ice, scree, plants).',
    },
    {
      'pt': 'Lembrete para o mestre: desconte à mão o terreno difícil desse ambiente.',
      'en': 'GM reminder: waive that environment\'s difficult terrain by hand.',
    },
  ),
  CreatureTrait(
    'fly', 'move', r'\bfly|\bflying|\bvoo|\bvoar|\bvoando',
    {'pt': 'Voo', 'en': 'Fly'},
    {
      'pt': 'Desloca-se pelo ar com o deslocamento de voo. Precisa gastar uma ação para pairar no lugar, e cai se ficar sem poder voar.',
      'en': 'Moves through the air at its fly Speed. It must spend an action to hover in place and falls if it loses the ability to fly.',
    },
    {
      'pt': 'No mapa: troque o modo em "Movimentação" na hotbar. Voando, passa por cima de relevo, abismos e do que é intransitável no chão, sem pagar terreno difícil, e não cai em abismos.',
      'en': 'On the map: switch mode under "Movement" on the hotbar. While flying it passes over relief, chasms and ground obstacles, ignores difficult terrain and doesn\'t fall into chasms.',
    },
  ),
  CreatureTrait(
    'swim', 'move', r'\bswim|\bnad[ao]|\bnatação',
    {'pt': 'Natação', 'en': 'Swim'},
    {
      'pt': 'Nada com o deslocamento de natação, sem testes de Atletismo para nadar.',
      'en': 'Swims at its swim Speed without Athletics checks to swim.',
    },
    {
      'pt': 'No mapa: troque o modo em "Movimentação". Nadando, a água não conta como terreno difícil.',
      'en': 'On the map: switch mode under "Movement". While swimming, water isn\'t difficult terrain.',
    },
  ),
  CreatureTrait(
    'climb', 'move', r'\bclimb|\bescal[ae]',
    {'pt': 'Escalada', 'en': 'Climb'},
    {
      'pt': 'Escala paredes e superfícies com o deslocamento de escalada, sem testes de Atletismo para escalar.',
      'en': 'Climbs walls and surfaces at its climb Speed without Athletics checks to climb.',
    },
    {
      'pt': 'No mapa: troque o modo em "Movimentação". Escalando, atravessa desníveis do relevo sem rampa.',
      'en': 'On the map: switch mode under "Movement". While climbing it crosses relief changes without a ramp.',
    },
  ),
  CreatureTrait(
    'burrow', 'move', r'\bburrow|\bescava|\bcava',
    {'pt': 'Escavação', 'en': 'Burrow'},
    {
      'pt': 'Cava pela terra solta com o deslocamento de escavação (pedra só se disser).',
      'en': 'Digs through loose earth at its burrow Speed (stone only if stated).',
    },
    {
      'pt': 'No mapa: troque o modo em "Movimentação". Cavando, atravessa desníveis do relevo.',
      'en': 'On the map: switch mode under "Movement". While burrowing it crosses relief changes.',
    },
  ),
];

CreatureTrait? creatureTraitById(String id) => creatureTraits.where((t) => t.id == id).firstOrNull;

/// A característica que um trecho cita (a primeira do glossário que casa).
CreatureTrait? creatureTraitOf(String text, {String? kind}) {
  // IDs vêm com _ ou - ("low-light-vision"): viram espaço para o padrão casar.
  final t = text.replaceAll(RegExp(r'(?<=\w)[_-](?=\w)'), ' ');
  for (final c in creatureTraits) {
    if ((kind == null || c.kind == kind) && c.regex.hasMatch(t)) return c;
  }
  return null;
}

/// Lê "darkvision, tremorsense (imprecise) 30 feet" / "25 feet, fly 40 feet":
/// cada trecho com a característica que cita (null = sem descrição) e o alcance.
List<TraitMention> creatureTraitsIn(String text, {String? kind}) => [
      for (final part in text.split(RegExp(r'[,;]')))
        if (part.trim().isNotEmpty)
          TraitMention(
            part.trim(),
            creatureTraitOf(part, kind: kind),
            int.tryParse(RegExp(r'(\d+)\s*(?:feet|ft|foot|pés)').firstMatch(part)?[1] ?? ''),
          ),
    ];

/// Sentidos que fazem algo na mesa além da visão (preciso, impreciso, sem visão).
List<TraitMention> tableSensesIn(String text) => [
      for (final m in creatureTraitsIn(text, kind: 'sense'))
        if (m.trait != null && const {SenseUse.precise, SenseUse.imprecise, SenseUse.blind}.contains(m.trait!.use)) m,
    ];
