import 'character.dart';

/// Talentos de arquétipo (Pathfinder 2e e Starfinder 2e): o jeito desses
/// sistemas de "multiclasse".
/// - O primeiro talento de um arquétipo é o de Dedicação (2º nível ou mais).
/// - Depois de uma Dedicação, outra só depois de dois outros talentos daquele
///   arquétipo.
/// - Os demais talentos do arquétipo pedem a Dedicação dele.
/// - Entram no lugar de um talento de classe; os com o traço Perícia também
///   podem entrar no lugar de um talento de perícia.
/// - Dedicação de multiclasse da própria classe não vale.

bool _trait(Map f, String t) => ((f['traits'] as List?) ?? const []).any((x) => '$x'.toLowerCase() == t);

bool isArchetypeFeat(Map f) => _trait(f, 'archetype');
bool isDedicationFeat(Map f) => isArchetypeFeat(f) && _trait(f, 'dedication');

/// Nome em inglês (a lista traduzida guarda o original em 'name' ou 'nameEn').
String _en(Object? name) {
  if (name is Map) return '${name['en'] ?? name.values.first}';
  return '${name ?? ''}';
}

/// Arquétipos de uma lista de talentos: cada Dedicação e os talentos dela.
class ArchetypeIndex {
  ArchetypeIndex(List<Map<String, dynamic>> feats) {
    for (final f in feats) {
      if (isDedicationFeat(f)) {
        dedications[f['id'] as String] = f;
        final n = _en(f['nameEn'] ?? f['name']).toLowerCase().trim();
        if (n.isNotEmpty) _byName[n] = f['id'] as String;
      }
    }
    // Nomes mais longos primeiro ("Beast Gunner Dedication" antes de "Gunner Dedication").
    _names = _byName.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
    for (final f in feats) {
      if (!isArchetypeFeat(f)) continue;
      final d = isDedicationFeat(f) ? f['id'] as String : dedicationOf(f);
      if (d != null) (members[d] ??= []).add(f);
    }
  }

  final Map<String, Map<String, dynamic>> dedications = {};
  final Map<String, List<Map<String, dynamic>>> members = {};
  final Map<String, String> _byName = {};
  late final List<String> _names;

  /// Dedicação exigida por um talento de arquétipo (pelo pré-requisito).
  String? dedicationOf(Map f) {
    if (isDedicationFeat(f)) return f['id'] as String?;
    final pre = _en(f['prereqEn'] ?? f['prereq']).toLowerCase();
    if (pre.isEmpty) return null;
    for (final n in _names) {
      if (pre.contains(n)) return _byName[n];
    }
    return null;
  }

  /// Dedicações que a ficha já tem.
  List<String> takenDedications(Character c) => [
        for (final f in c.feats)
          if (dedications.containsKey(f['id'])) f['id'] as String,
      ];

  /// Talentos do arquétipo [dedication] que a ficha tem, sem contar a Dedicação.
  int takenFrom(Character c, String dedication) {
    final ids = {for (final f in members[dedication] ?? const <Map<String, dynamic>>[]) f['id']};
    return c.feats.where((f) => f['id'] != dedication && ids.contains(f['id'])).length;
  }

  /// Pode pegar [f]? Devolve o motivo do bloqueio (chave de texto) ou null.
  String? blockReason(Character c, Map f, {required String className}) {
    if (!isArchetypeFeat(f)) return null;
    if (isDedicationFeat(f)) {
      // Multiclasse da própria classe.
      if (_trait(f, 'multiclass') && className.isNotEmpty) {
        final n = _en(f['nameEn'] ?? f['name']).toLowerCase();
        if (n.startsWith(className.toLowerCase())) return 'arch.ownClass';
      }
      for (final d in takenDedications(c)) {
        if (d != f['id'] && takenFrom(c, d) < 2) return 'arch.needTwo';
      }
      return null;
    }
    final d = dedicationOf(f);
    if (d != null && !takenDedications(c).contains(d)) return 'arch.needDedication';
    return null;
  }
}
