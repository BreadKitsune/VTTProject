/// Os três tipos de lógica de jogo que o hub conhece.
enum GameType { rpg, vtt, wargame }

/// De onde o sistema foi carregado.
enum GameSource { bundled, userFolder }

/// Um sistema de jogo definido por JSON (ver `games/README.md`).
///
/// O modelo guarda o JSON completo em [raw] para que as próximas etapas
/// (fichas, combate, wargames) leiam os campos de que precisam sem que
/// este arquivo tenha de conhecer tudo.
class GameSystem {
  GameSystem({
    required this.id,
    required this.type,
    required this.name,
    required this.shortName,
    required this.description,
    required this.version,
    required this.raw,
    required this.source,
    required this.origin,
  });

  static const supportedSchemaVersion = 1;

  final String id;
  final GameType type;

  /// Campos traduzíveis: String ou {"pt": ..., "en": ...}.
  final Object name;
  final String shortName;
  final Object? description;
  final String version;
  final Map<String, dynamic> raw;
  final GameSource source;

  /// Regras no original, sem tradução (o mestre manda isto no multiplayer;
  /// cada jogador aplica a própria tradução).
  Map<String, dynamic>? original;

  /// Caminho do arquivo ou do asset (para mensagens de erro e depuração).
  final String origin;

  String? get publisher => raw['publisher'] as String?;
  String? get license => raw['license'] as String?;
  String? get accentColor => (raw['theme'] as Map?)?['color'] as String?;

  List<Map<String, dynamic>> listOf(String key) =>
      ((raw[key] as List?) ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();

  Map<String, dynamic> mapOf(String key) =>
      Map<String, dynamic>.from((raw[key] as Map?) ?? const {});

  List<Map<String, dynamic>> get attributes => listOf('attributes');
  List<Map<String, dynamic>> get skills => listOf('skills');
  List<Map<String, dynamic>> get conditions => listOf('conditions');
  Map<String, dynamic> get dice => mapOf('dice');
  Map<String, dynamic> get progression => mapOf('progression');
  Map<String, dynamic> get combat => mapOf('combat');
  Map<String, dynamic> get proficiency => mapOf('proficiency');

  /// Lê e valida um JSON de sistema. Lança [GameSystemFormatException]
  /// com uma mensagem legível quando algo obrigatório falta.
  factory GameSystem.fromJson(
    Map<String, dynamic> json, {
    required GameSource source,
    required String origin,
  }) {
    String req(String key) {
      final v = json[key];
      if (v is String && v.trim().isNotEmpty) return v.trim();
      throw GameSystemFormatException(origin, 'campo "$key" ausente ou vazio');
    }

    final schema = json['schemaVersion'];
    if (schema is! int) {
      throw GameSystemFormatException(origin, 'campo "schemaVersion" ausente');
    }
    if (schema > supportedSchemaVersion) {
      throw GameSystemFormatException(origin,
          'schemaVersion $schema é mais novo que o suportado ($supportedSchemaVersion)');
    }

    final id = req('id');
    if (!RegExp(r'^[a-z0-9_\-]+$').hasMatch(id)) {
      throw GameSystemFormatException(
          origin, 'id "$id" deve ter só letras minúsculas, números, - ou _');
    }

    final typeName = req('type');
    final type = GameType.values.where((t) => t.name == typeName).firstOrNull;
    if (type == null) {
      throw GameSystemFormatException(
          origin, 'type "$typeName" inválido (use rpg, vtt ou wargame)');
    }

    final name = json['name'];
    if (name is! String && name is! Map) {
      throw GameSystemFormatException(origin, 'campo "name" ausente');
    }

    if (type == GameType.rpg) {
      for (final key in ['attributes', 'dice']) {
        if (json[key] == null) {
          throw GameSystemFormatException(
              origin, 'sistemas de RPG precisam do campo "$key"');
        }
      }
    }

    return GameSystem(
      id: id,
      type: type,
      name: name as Object,
      shortName: (json['shortName'] as String?) ?? id,
      description: json['description'],
      version: (json['version'] ?? '1.0').toString(),
      raw: json,
      source: source,
      origin: origin,
    );
  }
}

class GameSystemFormatException implements Exception {
  GameSystemFormatException(this.origin, this.message);

  final String origin;
  final String message;

  @override
  String toString() => '$origin: $message';
}
