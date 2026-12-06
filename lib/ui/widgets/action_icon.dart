import 'package:material_ui/material_ui.dart';

import '../../combat/spell_info.dart' show damageColor;
import 'icon_catalog.dart';

/// Ícones das ações e magias (assets/icons/actions e assets/icons/spells,
/// cinza-claro sobre fundo transparente) dentro das molduras de
/// assets/icons/frames, tingidas pelo tipo.
///
/// Não há mais diferença entre ícone principal e auxiliar: qualquer ícone
/// serve para os dois papéis. O principal fica na frente e o auxiliar atrás,
/// para dar mais perspectiva à ação quando um ícone só não basta (ex.: Ataque
/// furtivo = atacar corpo a corpo na frente + esconder-se atrás).
///
/// Molduras: quadrada para ações, ataques e itens; redonda para magias;
/// hexagonal para habilidades (classe, ancestralidade). A versão "divina" é
/// usada no que é divino (tradição divina, Canalizar divindade, Destruição
/// divina...). A cor indica o tipo: vermelho ataque, azul magia, dourado
/// habilidade, aço ação comum, verde item, cinza indisponível.
enum ActionKind { spell, attack, classAction, basic, item, unavailable }

class ActionIconSpec {
  const ActionIconSpec(this.main, {this.aux, this.tint, this.divine = false, this.iconColor});

  /// Cor dos ícones (magias: a cor do tipo de dano principal). Null = branco.
  final Color? iconColor;

  /// Ícone da frente: 'actions/nome' ou 'spells/nome' (sem .png).
  final String main;

  /// Ícone de trás (opcional), no mesmo formato.
  final String? aux;

  /// Cor da moldura no lugar da cor do tipo.
  final Color? tint;

  /// Moldura divina.
  final bool divine;

  ActionIconSpec copyWith({bool? divine, Color? iconColor}) =>
      ActionIconSpec(main, aux: aux, tint: tint, divine: divine ?? this.divine, iconColor: iconColor ?? this.iconColor);
}

/// Normaliza um nome de ícone vindo dos dados: 'actions/x', 'spells/x' ou só
/// 'x' (procura primeiro nas ações). Null se não existe.
String? iconRef(Object? name) {
  if (name is! String || name.isEmpty) return null;
  final n = name.endsWith('.png') ? name.substring(0, name.length - 4) : name;
  final slash = n.indexOf('/');
  if (slash > 0) {
    final dir = n.substring(0, slash), base = n.substring(slash + 1);
    if (dir == 'actions' && actionIconNames.contains(base)) return n;
    if (dir == 'spells' && spellIconNames.contains(base)) return n;
    return null;
  }
  if (actionIconNames.contains(n)) return 'actions/$n';
  if (spellIconNames.contains(n)) return 'spells/$n';
  return null;
}

String _path(String ref) => 'assets/icons/$ref.png';

/// Moldura do botão pelo tipo (forma) e se é divina.
String buttonFrame(ActionKind kind, {bool divine = false}) {
  final shape = switch (kind) {
    ActionKind.spell => 'Rounded',
    ActionKind.classAction => 'Hex',
    _ => 'Square',
  };
  return divine ? 'assets/icons/frames/Divine${shape}Button.png' : 'assets/icons/frames/${shape}ButtonDefault.png';
}

/// Cor da moldura (multiplicada sobre o PNG cinza, que guarda o relevo).
Color kindTint(ActionKind kind) => switch (kind) {
      ActionKind.spell => const Color(0xFF4256B8),
      ActionKind.attack => const Color(0xFF8C3A2E),
      ActionKind.classAction => const Color(0xFFA8812A),
      ActionKind.basic => const Color(0xFF575E6C),
      ActionKind.item => const Color(0xFF356F4A),
      ActionKind.unavailable => const Color(0xFF555555),
    };

// ------------------------------------------------------------ Escolha pelo texto

typedef _Rule = (List<String> words, String main, String? aux);

/// Ações, ataques, habilidades e itens (a primeira regra que bater vence).
const List<_Rule> _actionRules = [
  // Combinações (principal + auxiliar).
  (['sneak attack', 'ataque furtivo', 'surprise attack', 'ataque surpresa'], 'actions/atacar_corpo_a_corpo', 'actions/ocultar_se_ou_esconder_se'),
  (['smite', 'destruição divina', 'golpe divino'], 'actions/atacar_corpo_a_corpo', 'spells/canalizar_poderes_divinos_profanos_e_cosmicos'),
  (['lay on hands', 'imposição de mãos'], 'actions/curar_ferimentos', 'spells/canalizar_poderes_divinos_profanos_e_cosmicos'),
  (['second wind', 'retomar o fôlego', 'fôlego'], 'actions/curar_ferimentos', 'actions/recuperar_recursos'),
  (['battle medicine', 'medicina de batalha', 'treat wounds', 'tratar ferimentos'], 'actions/curar_ferimentos', 'actions/socorrer_criatura'),
  (['channel divinity', 'canalizar divindade', 'divine font', 'fonte divina'], 'spells/canalizar_poderes_divinos_profanos_e_cosmicos', null),
  (['rage', 'fúria', 'frenzy', 'frenesi'], 'actions/entrar_em_postura_ou_modo_ou_transformacao', 'spells/fortalecer_criaturas'),
  (['wild shape', 'forma selvagem', 'forma animal', 'shapechange'], 'spells/transformar_criaturas', 'spells/controlar_plantas_e_animais'),
  (['bardic inspiration', 'inspiração de bardo', 'inspiration', 'inspiração', 'anthem', 'hino', 'courageous'], 'actions/atuar_ou_performar', 'spells/conceder_bencaos'),
  (['flurry', 'rajada de golpes', 'twin', 'dual', 'two-weapon', 'duas armas', 'double slice'], 'actions/atacar_com_duas_armas', null),
  (['cunning action', 'ação ardilosa'], 'actions/usar_habilidade_de_classe', 'actions/furtividade_ou_esgueirar_se'),
  (['action surge', 'surto de ação'], 'actions/usar_habilidade_de_classe', 'actions/disparar_ou_sprintar'),
  (['extra attack', 'ataque extra'], 'actions/atacar', 'actions/atacar_com_duas_armas'),
  (['divine sense', 'sentido divino'], 'spells/detectar_presencas_e_criaturas', 'spells/canalizar_poderes_divinos_profanos_e_cosmicos'),
  (['aura'], 'spells/criar_zonas_de_influencia', null),
  (['darkvision', 'visão no escuro', 'low-light', 'visão na penumbra'], 'actions/perceber_ou_observar', 'spells/controlar_luz_e_sombras'),
  (['breath weapon', 'sopro', 'arma de sopro', 'arma de bafo'], 'spells/criar_ondas_de_choque', 'spells/controlar_elementos'),
  // Reações.
  (['attack of opportunity', 'opportunity attack', 'ataque de oportunidade', 'reactive strike', 'golpe reativo'], 'actions/realizar_ataque_de_oportunidade_ou_reacao', null),
  (['uncanny dodge', 'esquiva sobrenatural', 'shield block', 'bloqueio com escudo', 'deflect', 'parry', 'aparar'], 'actions/usar_reacao_defensiva', null),
  (['intercept', 'interceptar', 'protector', 'protetor'], 'actions/interceptar_ataque', null),
  (['counterspell', 'contramágica', 'counter'], 'actions/contramagica_ou_anular_magia', null),
  (['evasion', 'evasão', 'dodge', 'esquivar', 'esquiva'], 'actions/esquivar', null),
  // Resistências.
  (['poison', 'veneno'], 'actions/resistir_a_veneno', null),
  (['disease', 'doença'], 'actions/resistir_a_doenca', null),
  (['fear', 'medo', 'frightened', 'amedrontado', 'brave', 'bravura'], 'actions/resistir_a_medo', null),
  (['charm', 'enfeiti', 'mental', 'mente'], 'actions/resistir_a_influencia_mental', null),
  (['resist', 'resili', 'saving throw', 'salvaguarda', 'evasive'], 'actions/resistir_a_efeito', null),
  // Manobras.
  (['grapple', 'agarrar', 'grab'], 'actions/agarrar', null),
  (['escape', 'escapar'], 'actions/escapar_de_agarrao', null),
  (['trip', 'derrubar', 'knock prone'], 'actions/derrubar', null),
  (['shove', 'empurrar'], 'actions/empurrar', null),
  (['disarm', 'desarmar'], 'actions/desarmar', null),
  (['reposition', 'reposicionar'], 'actions/deslocar_ou_reposicionar_inimigo', null),
  (['maneuver', 'manobra', 'combat superiority'], 'actions/fazer_uma_manobra_especial', null),
  // Movimento.
  (['dash', 'disparada', 'sprint'], 'actions/disparar_ou_sprintar', null),
  (['disengage', 'desengajar', 'step', 'passo'], 'actions/recuar_ou_desengajar', null),
  (['fly', 'flight', 'voar', 'voo', 'wings', 'asas'], 'actions/voar', null),
  (['swim', 'nadar', 'natação', 'aquatic', 'aquático'], 'actions/nadar', null),
  (['climb', 'escalar'], 'actions/escalar', null),
  (['burrow', 'cavar', 'escavar', 'dig'], 'actions/cavar', null),
  (['jump', 'leap', 'saltar', 'salto'], 'actions/saltar', null),
  (['crawl', 'rastejar'], 'actions/rastejar', null),
  (['stand', 'levantar'], 'actions/levantar_se', null),
  (['drop prone', 'deitar'], 'actions/cair_voluntariamente', null),
  (['fast movement', 'movimento rápido', 'unarmored movement', 'movimento sem armadura', 'speed', 'velocidade'], 'actions/correr', null),
  (['stride', 'passada', 'move', 'mover', 'walk', 'andar'], 'actions/mover_se_ou_deslocar_se', null),
  (['mount', 'montar', 'ride'], 'actions/montar', null),
  (['pilot', 'pilotar', 'drive', 'vehicle', 'veículo', 'starship', 'nave'], 'actions/pilotar_veiculo', null),
  // Furtividade e percepção.
  (['hide', 'esconder', 'ocultar'], 'actions/ocultar_se_ou_esconder_se', null),
  (['sneak', 'furtiv', 'stealth', 'esgueirar'], 'actions/furtividade_ou_esgueirar_se', null),
  (['search', 'seek', 'procurar', 'buscar', 'investigat'], 'actions/procurar_ou_investigar', null),
  (['perception', 'percep', 'observ', 'sense', 'senses', 'sentido'], 'actions/perceber_ou_observar', null),
  (['track', 'rastrear', 'hunt', 'caçar', 'favored enemy', 'inimigo favorito'], 'actions/rastrear', null),
  (['identify', 'identificar'], 'actions/identificar_objeto', null),
  (['recall', 'knowledge', 'lembrar', 'recordar', 'conhecimento', 'lore'], 'actions/recordar_conhecimento', null),
  // Social.
  (['demoralize', 'desmoralizar', 'intimidat', 'intimid', 'menacing'], 'actions/intimidar', null),
  (['feint', 'fintar', 'deceive', 'enganar', 'deception', 'enganação'], 'actions/enganar', null),
  (['lie', 'mentir', 'bluff', 'blefar'], 'actions/blefar', null),
  (['persuad', 'persuas', 'diplomacy', 'diplomacia'], 'actions/persuadir', null),
  (['taunt', 'provocar', 'goad'], 'actions/provocar', null),
  (['command', 'comandar', 'commander', 'tactic', 'tática'], 'actions/comandar_aliado', null),
  (['perform', 'atuar', 'song', 'canção', 'music', 'música'], 'actions/atuar_ou_performar', null),
  // Ajuda e defesa.
  (['help', 'aid', 'ajudar', 'auxiliar'], 'actions/ajudar_ou_auxiliar_aliado', null),
  (['raise a shield', 'raise shield', 'erguer escudo', 'protect', 'proteger', 'guard', 'defend', 'defender', 'shield', 'escudo'], 'actions/defender_ou_proteger_aliado', null),
  (['take cover', 'cobertura', 'cover'], 'actions/proteger_se_de_perigo_ambiental', null),
  (['ready', 'preparar', 'delay', 'atrasar'], 'actions/preparar_acao', null),
  // Cura.
  (['stabiliz', 'estabiliz', 'spare the dying'], 'actions/estabilizar_criatura', null),
  (['revive', 'reviver', 'raise dead', 'resurrect', 'ressusc'], 'actions/reviver_criatura', null),
  (['heal', 'cure', 'curar', 'cura', 'medicine', 'medicina', 'first aid', 'primeiros socorros'], 'actions/curar_ferimentos', null),
  (['restor', 'restaur', 'treat', 'tratar', 'remove condition'], 'actions/tratar_condicao_ou_doenca', null),
  // Magia (ações de conjurador).
  (['sustain', 'sustentar'], 'actions/sustentar_magia', null),
  (['concentrat', 'concentra', 'focus', 'foco', 'ki', 'meditat'], 'actions/concentrar_se', null),
  (['dispel', 'dissipar'], 'actions/dissipar_magia', null),
  (['spellcasting', 'conjura', 'spell', 'magia', 'cast'], 'actions/lancar_magia', null),
  (['ritual'], 'actions/executar_ritual', null),
  (['summon', 'convoc', 'invoca', 'companion', 'companheiro', 'familiar', 'eidolon', 'drone'], 'actions/invocar_criatura', null),
  (['stance', 'postura', 'transform', 'mode', 'modo'], 'actions/entrar_em_postura_ou_modo_ou_transformacao', null),
  // Itens e objetos.
  (['potion', 'poção', 'elixir', 'drink', 'beber'], 'actions/beber_pocao', null),
  (['scroll', 'pergaminho'], 'actions/ler_pergaminho', null),
  (['activate', 'ativar', 'invest', 'wand', 'varinha', 'staff', 'cajado'], 'actions/ativar_item_magico', null),
  (['draw', 'sacar', 'quick draw'], 'actions/sacar_arma', null),
  (['stow', 'guardar', 'sheathe'], 'actions/guardar_arma', null),
  (['equip', 'equipar', 'don ', 'vestir'], 'actions/equipar_item', null),
  (['pick up', 'pegar'], 'actions/pegar_objeto', null),
  (['drop', 'soltar', 'release'], 'actions/soltar_objeto', null),
  (['lockpick', 'pick a lock', 'arrombar', 'thieves', 'ladrão'], 'actions/arrombar_fechadura', null),
  (['trap', 'armadilha'], 'actions/desarmar_armadilha', null),
  (['hack', 'computer', 'computador', 'disable', 'desabilitar', 'engineering', 'engenharia', 'tech'], 'actions/desabilitar_dispositivo', null),
  (['craft', 'fabricar', 'forge', 'forjar', 'invent', 'inventor', 'alchem', 'alquim'], 'actions/fabricar_item', null),
  (['repair', 'reparar', 'mend', 'consertar'], 'actions/reparar_objeto', null),
  (['build', 'construir', 'assemble'], 'actions/construir_ou_montar_objeto', null),
  (['break', 'quebrar', 'force open', 'smash'], 'actions/quebrar_objeto', null),
  (['door', 'porta'], 'actions/abrir_ou_fechar_porta', null),
  (['chest', 'baú'], 'actions/abrir_ou_fechar_bau', null),
  (['use object', 'usar objeto', 'use an item', 'usar item'], 'actions/usar_item', null),
  (['interact', 'interagir', 'object', 'objeto'], 'actions/interagir_com_objeto', null),
  // Descanso e exploração.
  (['rest', 'descans'], 'actions/descansar', null),
  (['recover', 'recuperar', 'regain', 'recharge'], 'actions/recuperar_recursos', null),
  (['watch', 'vigiar', 'alert', 'alerta'], 'actions/vigiar', null),
  (['initiative', 'iniciativa'], 'actions/fazer_um_teste_de_iniciativa', null),
  (['explor', 'scout', 'batedor'], 'actions/explorar', null),
  (['travel', 'viajar', 'navigat', 'navegar'], 'actions/viajar', null),
  (['ancestry', 'ancestral', 'heritage', 'herança', 'race', 'raça', 'lineage', 'linhagem'], 'actions/usar_habilidade_de_ancestralidade_ou_raca', null),
  (['skill', 'perícia', 'expertise', 'especialização'], 'actions/usar_habilidade_de_pericia', null),
];

/// Magias: temas sem dano (a primeira que bater vence).
const List<_Rule> _spellRules = [
  (['resurrect', 'raise dead', 'revivify', 'true resurrection', 'ressusc'], 'spells/ressuscitar_mortos', null),
  (['revive', 'breath of life', 'reviver'], 'spells/reviver_criaturas', null),
  (['regenerat', 'regener'], 'spells/regenerar_tecidos_e_membros', null),
  (['spare the dying', 'stabiliz'], 'actions/estabilizar_criatura', null),
  (['heal', 'cure', 'cura', 'vitality', 'mending wounds', 'soothe', 'vigor'], 'spells/curar_ferimentos_e_doencas', null),
  (['restoration', 'restauração', 'remove curse', 'remover maldição', 'neutralize poison', 'cleanse', 'purify', 'protection from poison'], 'spells/remover_venenos_e_maldicoes', null),
  (['blindness', 'deafness', 'cegueira', 'restore senses'], 'spells/restaurar_sentidos', null),
  (['wish', 'desejo', 'miracle', 'milagre'], 'spells/reescrever_acontecimentos', null),
  (['time stop', 'parar o tempo', 'haste', 'slow', 'acelerar', 'lentidão', 'longstrider', 'expeditious', 'speed'], 'spells/alterar_movimento_e_velocidade', null),
  (['reverse gravity', 'gravity', 'gravidade'], 'spells/controlar_gravidade', null),
  (['foresight', 'augury', 'divination', 'presságio', 'premonition', 'precognition'], 'spells/prever_acontecimentos', null),
  (['legend lore', 'retrocognition', 'postcognition'], 'spells/consultar_passado_e_futuro', null),
  (['speak with dead', 'commune', 'contact other plane', 'planar ally', 'comunhão'], 'spells/comunicar_se_com_outras_entidades', null),
  (['animate dead', 'create undead', 'undead', 'morto-vivo', 'mortos-vivos', 'necromantic servant'], 'spells/criar_e_controlar_mortos_vivos', null),
  (['animate object', 'animar objeto'], 'spells/animar_objetos', null),
  (['familiar', 'construct', 'construto', 'drone', 'servant', 'servo'], 'spells/conjurar_familiares_e_construtos', null),
  (['summon', 'conjure', 'convoc', 'invoca', 'call ', 'gate'], 'spells/invocar_criaturas_e_entidades', null),
  (['banish', 'banir', 'dismissal', 'banimento'], 'spells/banir_criaturas', null),
  (['plane shift', 'interplanar', 'etherealness', 'astral', 'dimensional'], 'spells/viajar_entre_dimensoes_e_planos', null),
  (['portal', 'arcane gate'], 'spells/criar_portais', null),
  (['teleport', 'misty step', 'dimension door', 'translocate', 'passo nebuloso', 'teletrans', 'blink'], 'spells/teletransportar', null),
  (['demiplane', 'semiplano', 'rope trick', 'magnificent mansion', 'extradimensional', 'secret chest'], 'spells/criar_espacos_extradimensionais', null),
  (['imprison', 'aprisionar', 'forcecage', 'maze', 'labirinto'], 'spells/aprisionar_criaturas_objetos_e_consciencias', null),
  (['invisib', 'invisível'], 'spells/tornar_invisivel', null),
  (['pass without trace', 'nondetection', 'conceal', 'ocultar', 'obscure'], 'spells/ocultar_presenca', null),
  (['mirror image', 'simulacrum', 'clone', 'duplicat', 'imagem espelhada'], 'spells/criar_duplicatas_e_clones', null),
  (['illusion', 'ilus', 'image', 'imagem', 'phantasm', 'mirage', 'hallucinat'], 'spells/criar_ilusoes', null),
  (['blur', 'displacement', 'distort', 'disorient'], 'spells/distorcer_percepcoes', null),
  (['disguise', 'disfar', 'alter self', 'seeming', 'illusory disguise'], 'spells/alterar_forma_e_aparencia', null),
  (['polymorph', 'shapechange', 'animal shape', 'form', 'forma'], 'spells/transformar_criaturas', null),
  (['enlarge', 'reduce', 'shrink', 'aumentar', 'reduzir'], 'spells/alterar_tamanho_e_densidade', null),
  (['magic jar', 'possess', 'possuir'], 'spells/possuir_criaturas_e_objetos', null),
  (['soul', 'alma'], 'spells/manipular_almas', null),
  (['modify memory', 'memory', 'memória', 'forget'], 'spells/alterar_memorias', null),
  (['detect thoughts', 'read thoughts', 'mind reading', 'ler pensamentos'], 'spells/ler_pensamentos', null),
  (['telepath', 'message', 'sending', 'mensagem', 'whisper'], 'spells/transmitir_pensamentos', null),
  (['mind link', 'rary', 'mental link'], 'spells/criar_vinculos_mentais', null),
  (['dream', 'sonho', 'nightmare', 'pesadelo'], 'spells/manipular_sonhos', null),
  (['clairvoyance', 'scry', 'vidência', 'arcane eye', 'projected', 'astral projection'], 'spells/projetar_consciencia', null),
  (['dominate', 'charm', 'command', 'suggestion', 'geas', 'compel', 'enfeiti', 'dominar', 'sugestão'], 'spells/controlar_mentes', null),
  (['fear', 'calm', 'emotion', 'emoção', 'medo', 'hideous laughter', 'riso', 'enthrall'], 'spells/influenciar_emocoes', null),
  (['sleep', 'sono', 'confus', 'daze', 'stun', 'feeblemind', 'befuddle', 'synaptic'], 'spells/provocar_estados_mentais', null),
  (['detect magic', 'detectar magia', 'read aura'], 'spells/detectar_magia_e_energia', null),
  (['detect evil', 'detect good', 'locate creature', 'detect life', 'detect', 'detectar', 'locate', 'localizar'], 'spells/detectar_presencas_e_criaturas', null),
  (['identify', 'identificar', 'hypercognition'], 'spells/identificar_propriedades_e_fraquezas', null),
  (['true seeing', 'see invisibility', 'see the unseen', 'revelation', 'reveal'], 'spells/revelar_informacoes_ocultas', null),
  (['antimagic', 'antimagia'], 'spells/criar_campos_de_antimagia', null),
  (['dispel', 'dissipar', 'disjunction'], 'spells/anular_e_dissipar_magia', null),
  (['counterspell', 'contramágica'], 'spells/interromper_conjuracoes', null),
  (['spell turning', 'reflect', 'refletir'], 'spells/refletir_e_redirecionar_magia', null),
  (['contingency', 'contingência'], 'spells/criar_efeitos_magicos_condicionais', null),
  (['glyph', 'symbol', 'rune', 'runa', 'sigil', 'símbolo'], 'spells/criar_runas_e_simbolos_magicos', null),
  (['alarm', 'alarme', 'trap', 'armadilha', 'snare'], 'spells/criar_armadilhas_magicas', null),
  (['hallow', 'unhallow', 'consecrat', 'desecrat', 'consagr'], 'spells/consagrar_e_corromper_locais', null),
  (['sanctuary', 'santuário', 'private sanctum', 'guards and wards'], 'spells/criar_santuarios_e_dominios_magicos', null),
  (['wall of force', 'force field', 'campo de força', 'resilient sphere', 'globe'], 'spells/criar_campos_de_forca', null),
  (['wall', 'muralha', 'parede', 'barricade'], 'spells/criar_obstaculos_e_estruturas', null),
  (['shield', 'escudo', 'armor', 'armadura', 'ward', 'barkskin', 'stoneskin', 'mage armor'], 'spells/criar_barreiras_e_escudos', null),
  (['resistance', 'resistência', 'protection from', 'proteção contra', 'immunity', 'imunidade', 'death ward'], 'spells/conceder_resistencias_e_imunidades', null),
  (['bless', 'bênção', 'guidance', 'orientação', 'aid', 'auxílio', 'prayer', 'oração'], 'spells/conceder_bencaos', null),
  (['bane', 'curse', 'hex', 'maldi', 'bestow', 'malefic'], 'spells/amaldicoar_criaturas_objetos_e_locais', null),
  (['enfeeble', 'weakness', 'ray of', 'fraqueza', 'debilit', 'sicken'], 'spells/enfraquecer_criaturas', null),
  (['heroism', 'heroísmo', 'bull', 'strength', 'enhance', 'aprimorar'], 'spells/aprimorar_capacidades_fisicas_e_mentais', null),
  (['magic weapon', 'arma mágica', 'spiritual weapon', 'arma espiritual', 'shillelagh', 'flame blade', 'weapon'], 'spells/criar_armas_e_equipamentos', null),
  (['fly', 'levitat', 'feather fall', 'queda suave', 'jump', 'salto', 'voo', 'voar', 'spider climb'], 'spells/levitar_e_voar', null),
  (['mage hand', 'mão mágica', 'telekin', 'telecin'], 'spells/manipular_objetos_a_distancia', null),
  (['mending', 'make whole', 'reparar', 'consertar'], 'spells/reparar_materia', null),
  (['disintegrat', 'desintegr'], 'spells/desintegrar_materia', null),
  (['fabricate', 'create food', 'creation', 'criação', 'unseen servant', 'floating disk', 'object'], 'spells/criar_objetos', null),
  (['stone shape', 'move earth', 'transmute', 'transmutar', 'flesh to stone', 'shape'], 'spells/transmutar_materia', null),
  (['light', 'luz', 'darkness', 'escuridão', 'daylight', 'shadow', 'sombra', 'faerie fire', 'dancing lights'], 'spells/controlar_luz_e_sombras', null),
  (['silence', 'silêncio', 'sound', 'som', 'ventriloquism'], 'spells/controlar_som', null),
  (['weather', 'clima', 'storm', 'tempestade', 'fog', 'névoa', 'mist', 'cloud', 'nuvem', 'wind', 'vento', 'gust'], 'spells/controlar_clima', null),
  (['earthquake', 'terremoto', 'tsunami', 'volcan'], 'spells/controlar_fenomenos_naturais', null),
  (['plant', 'planta', 'entangl', 'thorn', 'vine', 'animal', 'beast', 'speak with', 'goodberry', 'druidcraft'], 'spells/controlar_plantas_e_animais', null),
  (['grease', 'spike growth', 'web', 'teia', 'difficult terrain', 'terreno difícil', 'quagmire'], 'spells/criar_terrenos_magicos', null),
  (['water', 'água', 'earth', 'terra', 'elemental', 'thaumaturgy', 'prestidigitation'], 'spells/controlar_elementos', null),
  (['temperature', 'heat', 'calor', 'endure elements'], 'spells/controlar_temperatura', null),
  (['vampiric', 'drain', 'drenar', 'life transference'], 'spells/drenar_vida_e_energia', null),
  (['ritual'], 'spells/executar_rituais', null),
  (['zone', 'zona', 'area', 'emanation', 'emanação'], 'spells/criar_zonas_magicas', null),
];

/// Cores por categoria de efeito (ações, habilidades e magias sem dano).
const effectColors = {
  'attack': Color(0xFFFF6A55), // vermelho: ataque, manobra ofensiva
  'recovery': Color(0xFF5FB0FF), // azul: cura, recuperação, descanso
  'defense': Color(0xFF63E0C6), // verde-água: defesa, proteção, resistência
  'movement': Color(0xFF8BE36F), // verde: movimento
  'stealth': Color(0xFFB98CFF), // roxo: furtividade, ilusão
  'perception': Color(0xFFFFE27A), // amarelo: perceber, detectar, conhecimento
  'social': Color(0xFFFF93CF), // rosa: social, mente
  'magic': Color(0xFF9FA8FF), // lilás: conjuração, invocação, rituais
  'item': Color(0xFFFFB45A), // âmbar: itens, objetos, mecanismos
  'buff': Color(0xFFFFD24D), // dourado: bênçãos, fortalecer, postura
  'debuff': Color(0xFFB0E05A), // verde-amarelado: maldição, enfraquecer
  'reaction': Color(0xFFFF9F45), // laranja: reações
};

/// Categoria de efeito pelo nome do ícone escolhido.
String? effectCategory(String ref) {
  final n = ref.substring(ref.indexOf('/') + 1);
  bool has(String pattern) => RegExp(pattern).hasMatch(n);
  if (has(r'oportunidade|reagir|reacao|interceptar')) return 'reaction';
  if (has(r'curar|cura|estabilizar|socorrer|reviver|ressuscitar|regenerar|restaurar|remover|purificar|tratar|descansar|recuperar|alimentar|beber|respirar|reparar_materia')) {
    return 'recovery';
  }
  if (has(r'atacar|agarrar|derrubar|empurrar$|desarmar$|deslocar_ou|manobra|disparar_projeteis|disparar_feixes|explosoes|ondas_de_choque|desintegrar|destruir|drenar|quebrar')) {
    return 'attack';
  }
  if (has(r'defender|esquivar|proteger|barreiras|campos_de_forca|resistir|resistencias|santuarios|antimagia|anular|dissipar|refletir|contramagica|interromper')) {
    return 'defense';
  }
  if (has(r'mover|correr|disparar_ou|recuar|escalar|saltar|nadar|voar|cavar|rastejar|levantar_se|cair|atravessar|teletransportar|portais|viajar|levitar|movimento|montar|desmontar|pilotar|navegar|fugir|perseguir|seguir|orientar|explorar')) {
    return 'movement';
  }
  if (has(r'ocultar|furtividade|invisivel|ilusoes|distorcer|duplicatas|alterar_forma')) return 'stealth';
  if (has(r'procurar|perceber|rastrear|identificar|detectar|revelar|prever|consultar|recordar|teste|ler_pensamentos|vigiar')) {
    return 'perception';
  }
  if (has(r'intimidar|persuadir|enganar|blefar|diplomacia|negociar|impressionar|atuar|distracao|provocar|comandar|instrucoes|comunicar|conversar|mentes|emocoes|estados_mentais|sonhos|memorias|vinculos|transmitir')) {
    return 'social';
  }
  if (has(r'bencaos|fortalecer|aprimorar|conceder|postura|concentra|preparar|ajudar')) return 'buff';
  if (has(r'amaldicoar|enfraquecer|selar|aprisionar|roubar')) return 'debuff';
  if (has(r'objeto|item|pocao|pergaminho|arma|equipar|porta|bau|fechadura|armadilha|mecanismo|dispositivo|fabricar|construir|reparar|arrastar|carregar|puxar')) {
    return 'item';
  }
  return 'magic';
}

/// Tipo de dano → ícone de trás (o "elemento" do ataque mágico).
String? _elementAux(String t) {
  bool has(List<String> w) => w.any(t.contains);
  if (has(['fire', 'fogo', 'flame', 'chama', 'burn', 'heat', 'cold', 'frio', 'ice', 'gelo', 'frost'])) return 'spells/controlar_temperatura';
  if (has(['lightning', 'electric', 'eletric', 'relâmpago', 'shock', 'raio elétrico'])) return 'spells/controlar_energia';
  if (has(['thunder', 'trovão', 'sonic', 'sônico'])) return 'spells/controlar_som';
  if (has(['acid', 'ácid', 'corros'])) return 'spells/transmutar_materia';
  if (has(['poison', 'veneno', 'toxic'])) return 'actions/resistir_a_veneno';
  if (has(['necrotic', 'necrótico', 'void', 'vazio', 'negative', 'negativ'])) return 'spells/drenar_vida_e_energia';
  if (has(['radiant', 'radiante', 'holy', 'sagrado', 'spirit', 'espiritual'])) return 'spells/controlar_luz_e_sombras';
  if (has(['psychic', 'psíquico', 'mental'])) return 'spells/controlar_mentes';
  if (has(['force', 'força'])) return 'spells/criar_campos_de_forca';
  if (has(['bludgeon', 'piercing', 'slashing', 'concuss', 'perfur', 'cortante'])) return 'spells/controlar_materia';
  return null;
}

/// Escolhe o ícone de uma ação/magia/habilidade pelos dados. Campos `icon`
/// e `auxIcon` no JSON sempre vencem; sem eles, pelas palavras do nome,
/// traços, escola e tipo de dano.
ActionIconSpec iconFor(Map<String, dynamic> data, {ActionKind kind = ActionKind.basic, bool ranged = false}) {
  final divine = _isDivine(data);
  final forced = iconRef(data['icon']);
  if (forced != null) return ActionIconSpec(forced, aux: iconRef(data['auxIcon']), divine: divine);

  String text(Object? v) => v is Map ? '${v['en'] ?? ''} ${v['tr'] ?? ''}' : '${v ?? ''}';
  final name = text(data['name']).toLowerCase();
  final t = '$name ${(data['traits'] as List?)?.join(' ') ?? ''} ${data['school'] ?? ''}'.toLowerCase();
  final dmg = data['damage'];
  final dmgType = '${data['damageType'] ?? (dmg is Map ? dmg['type'] : '') ?? ''}'.toLowerCase();

  ActionIconSpec? match(List<_Rule> rules, String hay) {
    for (final (words, main, aux) in rules) {
      if (words.any(hay.contains)) return ActionIconSpec(main, aux: aux, divine: divine);
    }
    return null;
  }

  if (kind == ActionKind.spell) {
    final color = dmgType.isEmpty ? null : damageColor(dmgType);
    ActionIconSpec paint(ActionIconSpec x) => color == null || color == const Color(0xFFFFFFFF) ? x : x.copyWith(iconColor: color);
    // Magia de dano: a forma (raio, projéteis, explosão, onda) na frente e o
    // elemento atrás.
    final hasDamage = dmg is Map || dmgType.isNotEmpty;
    final named = match(_spellRules, name);
    if (hasDamage && (named == null || named.main == 'spells/controlar_luz_e_sombras' || named.main == 'spells/controlar_clima')) {
      final area = data['area'];
      final shape = '${area is Map ? area['type'] ?? area['shape'] ?? '' : area ?? ''} ${data['range'] ?? ''} $name'.toLowerCase();
      final aux = _elementAux('$dmgType $name');
      final String main;
      if (RegExp(r'cone|line|linha|wave|onda|shock|spray|breath|sopro|thunderwave').hasMatch(shape)) {
        main = 'spells/criar_ondas_de_choque';
      } else if (RegExp(r'burst|ball|bola|sphere|esfera|explos|blast|radius|raio de|cube|cubo|circle|storm|cylinder').hasMatch(shape)) {
        main = 'spells/criar_explosoes';
      } else if (RegExp(r'missile|míssil|dart|dardo|orb|globo|bolt|projétil|stone|pedra|arrow|flecha').hasMatch(shape)) {
        main = 'spells/disparar_projeteis_magicos';
      } else if (data['attack'] == true || RegExp(r'ray|raio|beam|feixe|lance').hasMatch(shape)) {
        main = 'spells/disparar_feixes_de_energia';
      } else {
        main = 'spells/canalizar_energia';
      }
      return paint(ActionIconSpec(main, aux: aux == main ? null : aux, divine: divine));
    }
    return paint(named ?? match(_spellRules, t) ?? ActionIconSpec('actions/lancar_magia', aux: _elementAux(dmgType), divine: divine));
  }

  if (kind == ActionKind.attack) {
    final special = match(_actionRules.take(18).toList(), t);
    if (special != null) return special;
    if (RegExp(r'improvis').hasMatch(t)) return const ActionIconSpec('actions/atacar_com_arma_improvisada');
    if (ranged || RegExp(r'bow|crossbow|sling|dart|javelin|arco|besta|gun|pistol|rifle|laser|shotgun|firearm|blaster|thrown|arremess').hasMatch(t)) {
      return const ActionIconSpec('actions/atacar_a_distancia');
    }
    if (RegExp(r'unarmed|fist|desarmado|punho|claw|garra|jaws|bite|mordida').hasMatch(t)) {
      return const ActionIconSpec('actions/atacar', aux: 'actions/agarrar');
    }
    return const ActionIconSpec('actions/atacar_corpo_a_corpo');
  }

  final hit = match(_actionRules, t);
  if (hit != null) return hit;
  return switch (kind) {
    ActionKind.classAction => ActionIconSpec('actions/usar_habilidade_de_classe', divine: divine),
    ActionKind.item => const ActionIconSpec('actions/usar_item'),
    _ => const ActionIconSpec('actions/usar_habilidade_especial'),
  };
}

/// Divino: tradição só divina, magia só de clérigo/paladino, ou palavras
/// como divino/sagrado no nome.
bool _isDivine(Map<String, dynamic> data) {
  final trad = data['traditions'];
  if (trad is List && trad.length == 1 && trad.first == 'divine') return true;
  final classes = data['classes'];
  if (classes is List && classes.isNotEmpty && classes.every((c) => c == 'cleric' || c == 'paladin')) return true;
  final n = '${data['name'] is Map ? (data['name'] as Map)['en'] : data['name']}'.toLowerCase();
  return RegExp(r'divine|divin|holy|sacred|sagrad|smite|channel divinity|lay on hands|bless').hasMatch(n);
}

/// O botão desenhado: moldura tingida + ícone de trás + ícone da frente.
class ActionIcon extends StatelessWidget {
  const ActionIcon({super.key, required this.spec, required this.kind, this.size = 52});
  final ActionIconSpec spec;
  final ActionKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final off = kind == ActionKind.unavailable;
    final frameTint = off ? kindTint(kind) : (spec.tint ?? kindTint(kind));
    // Magia de dano: cor do tipo de dano; o resto: cor da categoria do efeito.
    final iconTint = off
        ? const Color(0xFF9A9A9A)
        : (spec.iconColor ?? effectColors[effectCategory(spec.main)] ?? Colors.white);
    Widget img(String ref, Color tint, double s, {double opacity = 1}) => Image.asset(
          _path(ref),
          width: s,
          height: s,
          color: opacity < 1 ? tint.withValues(alpha: opacity) : tint,
          colorBlendMode: BlendMode.modulate,
          filterQuality: FilterQuality.medium,
        );
    final aux = spec.aux;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(children: [
        Positioned.fill(
          child: Image.asset(buttonFrame(kind, divine: spec.divine),
              fit: BoxFit.fill, color: frameTint, colorBlendMode: BlendMode.modulate, filterQuality: FilterQuality.medium),
        ),
        if (aux == null)
          Positioned(left: size * 0.21, top: size * 0.21, child: img(spec.main, iconTint, size * 0.58))
        else ...[
          // Atrás: menor, mais escuro, no alto à direita.
          Positioned(
            left: size * 0.37,
            top: size * 0.18,
            child: img(aux, Color.lerp(iconTint, Colors.black, 0.42)!, size * 0.5, opacity: 0.9),
          ),
          // Frente: embaixo à esquerda.
          Positioned(left: size * 0.15, top: size * 0.33, child: img(spec.main, iconTint, size * 0.56)),
        ],
      ]),
    );
  }
}

/// Ícone de custo (assets/icons/cost): ação, 2 e 3 ações, ação bônus,
/// reação, livre, especial (custo não definido), espera e interagir.
class TurnResourceIcon extends StatelessWidget {
  const TurnResourceIcon({super.key, required this.kind, required this.available, this.size = 22});

  /// action, two, three, bonus, reaction, free, special, wait ou interact.
  final String kind;
  final bool available;
  final double size;

  /// Tipo do ícone para um custo do JSON (1/2/3, 'action', 'bonus',
  /// 'reaction', 'free'...). Null = sem custo.
  static String? kindFor(Object? cost) => switch (cost) {
        null => null,
        1 || 'action' => 'action',
        2 => 'two',
        3 => 'three',
        'bonus' || 'reaction' || 'free' || 'wait' || 'special' => cost as String,
        num() => 'special',
        _ => 'special',
      };

  @override
  Widget build(BuildContext context) {
    final (file, color) = switch (kind) {
      'reaction' => ('reaction', const Color(0xFFFFB04C)),
      'bonus' => ('bonus', const Color(0xFFFFE45C)),
      'two' => ('two', const Color(0xFF6FE38A)),
      'three' => ('three', const Color(0xFF6FE38A)),
      'free' => ('free', const Color(0xFF8FD3FF)),
      'special' => ('special', const Color(0xFFD7A6FF)),
      'wait' => ('wait', const Color(0xFFE8E0C8)),
      'interact' => ('interact', const Color(0xFFFFFFFF)),
      _ => ('one', const Color(0xFF6FE38A)),
    };
    // A ação bônus antiga é branca chapada; as outras têm contorno, então
    // são multiplicadas pela cor (mantém o relevo).
    final flat = file == 'bonus';
    return Image.asset(
      'assets/icons/cost/$file.png',
      width: size,
      height: size,
      color: available ? color : (flat ? Colors.white24 : const Color(0x55777777)),
      colorBlendMode: flat ? BlendMode.srcIn : BlendMode.modulate,
      filterQuality: FilterQuality.medium,
    );
  }
}
