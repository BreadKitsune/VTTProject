import 'package:material_ui/material_ui.dart';

/// Ícones das tradições mágicas e dos tipos de criatura (José, 31/12), no
/// mesmo estilo dos ícones de dano: disco escuro com o desenho, ao lado do
/// nome. Arquivos em `assets/icons/traditions/` e `assets/icons/ctypes/`.

const _traditions = {'arcane', 'divine', 'occult', 'primal', 'elemental'};

/// Nomes em português e variantes → tradição.
const _traditionWords = {
  'arcana': 'arcane', 'arcano': 'arcane', 'divina': 'divine', 'divino': 'divine',
  'oculta': 'occult', 'oculto': 'occult', 'primordial': 'primal',
};

/// Tipo de criatura com ícone. Os tipos sem desenho próprio usam o mais
/// próximo (robô e tecnológico usam o de robô; peticionário, o astral).
const _creatureIcons = {
  'aberration': 'aberration', 'animal': 'animal', 'astral': 'astral', 'beast': 'beast',
  'celestial': 'celestial', 'construct': 'construct', 'dragon': 'dragon', 'elemental': 'elemental',
  'ethereal': 'ethereal', 'fey': 'fey', 'fiend': 'fiend', 'fungus': 'fungus', 'giant': 'giant',
  'humanoid': 'humanoid', 'monitor': 'monitor', 'monstrosity': 'monstrosity', 'ooze': 'ooze',
  'plant': 'plant', 'robot': 'robot', 'tech': 'robot', 'undead': 'undead', 'petitioner': 'astral',
};

/// Nomes em português → tipo.
const _creatureWords = {
  'aberração': 'aberration', 'animal': 'animal', 'astral': 'astral', 'fera': 'beast',
  'celestial': 'celestial', 'constructo': 'construct', 'dragão': 'dragon', 'elemental': 'elemental',
  'etéreo': 'ethereal', 'fada': 'fey', 'feérico': 'fey', 'corruptor': 'fiend', 'ínfero': 'fiend', 'fungo': 'fungus',
  'gigante': 'giant', 'humanoide': 'humanoid', 'monitor': 'monitor', 'monstruosidade': 'monstrosity',
  'gosma': 'ooze', 'limo': 'ooze', 'planta': 'plant', 'robô': 'robot', 'tecnológico': 'robot', 'morto-vivo': 'undead',
  'peticionário': 'petitioner',
};

String _key(String? s) => (s ?? '').trim().toLowerCase();

/// Caminho do ícone da tradição (id ou nome em PT/EN), ou null.
String? traditionIconAsset(String? tradition) {
  final t = _key(tradition);
  final id = _traditions.contains(t) ? t : _traditionWords[t];
  return id == null ? null : 'assets/icons/traditions/$id.png';
}

/// Caminho do ícone do tipo de criatura (id ou nome em PT/EN), ou null.
String? creatureTypeIconAsset(String? type) {
  final t = _key(type);
  final id = _creatureIcons[t] ?? _creatureIcons[_creatureWords[t]];
  return id == null ? null : 'assets/icons/ctypes/$id.png';
}

/// Ícone de um traço que seja tradição ou tipo de criatura, ou null.
String? traitIconAsset(String? trait) => traditionIconAsset(trait) ?? creatureTypeIconAsset(trait);

/// O ícone sozinho, num disco escuro (como [DamageTypeIcon]).
class TraitIcon extends StatelessWidget {
  const TraitIcon(this.trait, {super.key, this.size = 16, this.tooltip});
  final String? trait;
  final double size;

  /// Texto da dica (padrão: o próprio traço).
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final asset = traitIconAsset(trait);
    if (asset == null) return const SizedBox.shrink();
    return Tooltip(
      message: tooltip ?? trait!,
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.1),
        decoration: const BoxDecoration(color: Color(0xCC1A1A24), shape: BoxShape.circle),
        child: Image.asset(asset, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => const SizedBox.shrink()),
      ),
    );
  }
}
