/// O que cada jogador recebe da campanha do mestre. Tudo que é só do mestre
/// fica de fora antes de sair pela rede (o jogador nunca recebe esses dados):
///
/// - `dmNotebook`: anotações escondidas do mestre;
/// - `notebook.players`: cada jogador recebe só as próprias anotações;
/// - `rollLog`: rolagens ocultas do mestre (`hidden: true`);
/// - `quests.items`: objetivos secretos (`secret: true`).
///
/// Devolve a própria [campaign] quando nada muda (o envio reaproveita o JSON
/// já codificado); senão, uma cópia rasa só com as partes trocadas.
Map<String, dynamic> playerCampaignView(Map<String, dynamic> campaign, String player) {
  Map<String, dynamic>? out;
  Map<String, dynamic> copy() => out ??= Map<String, dynamic>.of(campaign);

  if (campaign.containsKey('dmNotebook')) copy().remove('dmNotebook');

  final notebook = campaign['notebook'];
  if (notebook is Map) {
    final players = notebook['players'];
    if (players is Map && (players.length > 1 || (players.isNotEmpty && !players.containsKey(player)))) {
      copy()['notebook'] = {
        ...Map<String, dynamic>.from(notebook),
        'players': {if (players[player] != null) player: players[player]},
      };
    }
  }

  for (final key in const ['rollLog', 'chat']) {
    final log = campaign[key];
    if (log is List && log.any(_hiddenRoll)) {
      copy()[key] = [for (final e in log) if (!_hiddenRoll(e)) e];
    }
  }

  final quests = campaign['quests'];
  if (quests is Map) {
    final items = quests['items'];
    if (items is List && items.any(_secret)) {
      final visible = [for (final q in items) if (!_secret(q)) q];
      final shown = quests['shown'];
      copy()['quests'] = {
        ...Map<String, dynamic>.from(quests),
        'items': visible,
        // Objetivo secreto não aparece na tela de ninguém.
        if (shown != null && !visible.any((q) => q is Map && q['id'] == shown)) 'shown': null,
      };
    }
  }
  return out ?? campaign;
}

bool _hiddenRoll(Object? e) => e is Map && e['hidden'] == true;
bool _secret(Object? q) => q is Map && q['secret'] == true;
