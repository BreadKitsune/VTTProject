import 'package:material_ui/material_ui.dart';

import 'settings.dart';

/// Idiomas suportados pelo app.
enum AppLanguage { pt, en }

/// Traduções simples baseadas em mapas. Para adicionar um texto novo,
/// coloque a mesma chave em [_pt] e [_en].
class AppStrings {
  AppStrings(this.language);

  final AppLanguage language;

  static const appTitle = 'Hub bizarro de Tabuleiros Virtuais de Augusto!';

  String t(String key, [Map<String, String> args = const {}]) {
    final table = language == AppLanguage.pt ? _pt : _en;
    var value = table[key] ?? _pt[key] ?? key;
    args.forEach((k, v) => value = value.replaceAll('{$k}', v));
    return value;
  }

  /// Escolhe o texto certo de um campo traduzível vindo de JSON,
  /// que pode ser uma string simples ou um mapa {"pt": "...", "en": "..."}.
  String pick(Object? field) {
    if (field == null) return '';
    if (field is String) return field;
    if (field is Map) {
      final code = language.name;
      return (field[code] ?? field['pt'] ?? field['en'] ?? field.values.first)
          .toString();
    }
    return field.toString();
  }

  static const Map<String, String> _pt = {
    'menu.start': 'Iniciar Jogo',
    'menu.join': 'Entrar em Jogo',
    'menu.quit': 'Sair',
    'menu.settings': 'Configurações',
    'menu.skip': 'Clique para pular',
    'common.back': 'Voltar',
    'common.cancel': 'Cancelar',
    'common.confirm': 'Confirmar',
    'common.save': 'Salvar',
    'common.close': 'Fechar',
    'common.comingSoon': 'Em breve',
    'settings.title': 'Configurações',
    'settings.display': 'Tela',
    'settings.windowMode': 'Modo de exibição',
    'settings.mode.windowed': 'Janela',
    'settings.mode.borderless': 'Janela em tela cheia',
    'settings.mode.fullscreen': 'Tela cheia',
    'settings.resolution': 'Tamanho da janela',
    'settings.audio': 'Áudio',
    'settings.masterVolume': 'Volume geral',
    'settings.menuVolume': 'Volume do menu',
    'settings.language': 'Idioma',
    'settings.credits': 'Créditos',
    'credits.title': 'Créditos',
    'credits.vision': 'Idealizado por',
    'credits.code': 'Programação',
    'credits.music': 'Música do menu',
    'credits.font': 'Fonte do título',
    'credits.disclaimerTitle': 'Aviso',
    'credits.disclaimer':
        'Este aplicativo não é oficial. Seu autor não possui nenhum direito sobre os sistemas de RPG e Wargames aqui presentes, que pertencem aos seus respectivos donos. Este app é um projeto de um fã dedicado, feito para uso pessoal e sem fins lucrativos.',
    'games.title': 'Escolha um sistema',
    'games.loadSaved': 'Carregar jogo salvo',
    'games.openFolder': 'Abrir pasta de jogos',
    'games.reload': 'Recarregar',
    'games.none': 'Nenhum sistema encontrado na pasta "games".',
    'games.errors': 'Arquivos com problema',
    'games.type.rpg': 'RPG de mesa',
    'games.type.vtt': 'VTT simples',
    'games.type.wargame': 'Wargame',
    'games.custom': 'Personalizado',
    'games.newCampaign': 'Nova campanha',
    'games.campaignName': 'Nome da campanha',
    'games.campaignDefault': 'Minha campanha',
    'games.typeLater':
        'Esse tipo de jogo ainda será implementado numa próxima etapa.',
    'saves.title': 'Jogos salvos',
    'saves.none': 'Nenhum jogo salvo ainda.',
    'saves.lastSaved': 'Salvo em {date}',
    'saves.missingSystem': 'Sistema "{id}" não encontrado; usando a cópia salva.',
    'saves.delete': 'Apagar',
    'saves.deleteConfirm': 'Apagar "{name}"? Isso não pode ser desfeito.',
    'campaign.autosave': 'Autosave a cada 5 min',
    'campaign.saved': 'Jogo salvo!',
    'campaign.host': 'Hostear partida',
    'campaign.attributes': 'Atributos',
    'campaign.skills': 'Perícias',
    'campaign.conditions': 'Condições',
    'campaign.rules': 'Regras',
    'campaign.dice': 'Dados',
    'campaign.roll': 'Rolar',
    'campaign.rollHint': 'Ex.: 1d20+5, 2d6, 4d6kh3',
    'campaign.tablePreview':
        'A mesa virtual (mapa, tokens, fichas e combate) chega na próxima etapa. Por enquanto, veja as regras carregadas do JSON e teste os dados.',
    'campaign.progression': 'Progressão',
    'campaign.maxLevel': 'Nível máximo',
    'campaign.actions': 'Economia de ações',
    'campaign.initiative': 'Iniciativa',
    'campaign.ranks': 'Graus de proficiência',
    'host.title': 'Hostear partida',
    'host.code': 'Código da partida',
    'host.password': 'Senha (mín. 4 caracteres)',
    'host.start': 'Abrir sala',
    'host.note':
        'Você entra como DM. A conexão multiplayer (topologia em estrela) será ligada numa próxima etapa; o código e a senha já seguem o formato final.',
    'join.title': 'Entrar em Jogo',
    'join.name': 'Seu nome',
    'join.code': 'Código da partida (8 caracteres)',
    'join.password': 'Senha',
    'join.connect': 'Conectar',
    'join.err.name': 'Escolha um nome.',
    'join.err.nameDm': '"DM" é reservado para o mestre.',
    'join.err.code': 'O código tem 8 letras ou números.',
    'join.err.password': 'A senha tem no mínimo 4 caracteres.',
    'loading.title': 'Carregando assets da partida...',
    'loading.step.connect': 'Conectando ao DM',
    'loading.step.system': 'Baixando regras do sistema',
    'loading.step.maps': 'Carregando mapas e tokens',
    'loading.step.audio': 'Preparando áudio',
    'loading.offline':
        'O multiplayer ainda não está ativo nesta versão. Essa tela já mostra como será o carregamento antes de entrar na partida do DM.',
  };

  static const Map<String, String> _en = {
    'menu.start': 'Start Game',
    'menu.join': 'Join Game',
    'menu.quit': 'Quit',
    'menu.settings': 'Settings',
    'menu.skip': 'Click to skip',
    'common.back': 'Back',
    'common.cancel': 'Cancel',
    'common.confirm': 'Confirm',
    'common.save': 'Save',
    'common.close': 'Close',
    'common.comingSoon': 'Coming soon',
    'settings.title': 'Settings',
    'settings.display': 'Display',
    'settings.windowMode': 'Display mode',
    'settings.mode.windowed': 'Windowed',
    'settings.mode.borderless': 'Borderless fullscreen',
    'settings.mode.fullscreen': 'Fullscreen',
    'settings.resolution': 'Window size',
    'settings.audio': 'Audio',
    'settings.masterVolume': 'Master volume',
    'settings.menuVolume': 'Menu volume',
    'settings.language': 'Language',
    'settings.credits': 'Credits',
    'credits.title': 'Credits',
    'credits.vision': 'Envisioned by',
    'credits.code': 'Programming',
    'credits.music': 'Menu music',
    'credits.font': 'Title font',
    'credits.disclaimerTitle': 'Disclaimer',
    'credits.disclaimer':
        'This is an unofficial app. Its author holds no rights to the RPG and Wargame systems featured here, which belong to their respective owners. This app is a project by a dedicated fan, made for personal, non-commercial use.',
    'games.title': 'Choose a system',
    'games.loadSaved': 'Load saved game',
    'games.openFolder': 'Open games folder',
    'games.reload': 'Reload',
    'games.none': 'No systems found in the "games" folder.',
    'games.errors': 'Files with problems',
    'games.type.rpg': 'Tabletop RPG',
    'games.type.vtt': 'Simple VTT',
    'games.type.wargame': 'Wargame',
    'games.custom': 'Custom',
    'games.newCampaign': 'New campaign',
    'games.campaignName': 'Campaign name',
    'games.campaignDefault': 'My campaign',
    'games.typeLater': 'This game type will be implemented in a later stage.',
    'saves.title': 'Saved games',
    'saves.none': 'No saved games yet.',
    'saves.lastSaved': 'Saved {date}',
    'saves.missingSystem': 'System "{id}" not found; using the saved copy.',
    'saves.delete': 'Delete',
    'saves.deleteConfirm': 'Delete "{name}"? This cannot be undone.',
    'campaign.autosave': 'Autosave every 5 min',
    'campaign.saved': 'Game saved!',
    'campaign.host': 'Host game',
    'campaign.attributes': 'Attributes',
    'campaign.skills': 'Skills',
    'campaign.conditions': 'Conditions',
    'campaign.rules': 'Rules',
    'campaign.dice': 'Dice',
    'campaign.roll': 'Roll',
    'campaign.rollHint': 'e.g. 1d20+5, 2d6, 4d6kh3',
    'campaign.tablePreview':
        'The virtual table (map, tokens, sheets and combat) arrives in the next stage. For now, browse the rules loaded from JSON and try the dice.',
    'campaign.progression': 'Progression',
    'campaign.maxLevel': 'Max level',
    'campaign.actions': 'Action economy',
    'campaign.initiative': 'Initiative',
    'campaign.ranks': 'Proficiency ranks',
    'host.title': 'Host game',
    'host.code': 'Game code',
    'host.password': 'Password (min. 4 characters)',
    'host.start': 'Open room',
    'host.note':
        'You join as the DM. Multiplayer (star topology) will be switched on in a later stage; the code and password already use the final format.',
    'join.title': 'Join Game',
    'join.name': 'Your name',
    'join.code': 'Game code (8 characters)',
    'join.password': 'Password',
    'join.connect': 'Connect',
    'join.err.name': 'Pick a name.',
    'join.err.nameDm': '"DM" is reserved for the game master.',
    'join.err.code': 'The code has 8 letters or digits.',
    'join.err.password': 'The password has at least 4 characters.',
    'loading.title': 'Loading game assets...',
    'loading.step.connect': 'Connecting to the DM',
    'loading.step.system': 'Downloading system rules',
    'loading.step.maps': 'Loading maps and tokens',
    'loading.step.audio': 'Preparing audio',
    'loading.offline':
        'Multiplayer is not active in this version yet. This screen shows how loading will look before joining the DM\'s game.',
  };
}

extension AppStringsContext on BuildContext {
  AppStrings get strings => AppStrings(AppSettingsScope.of(this).language);
  String tr(String key, [Map<String, String> args = const {}]) =>
      strings.t(key, args);
}
