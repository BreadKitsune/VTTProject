import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/sheet_file.dart';

void main() {
  test('exportar e importar ficha com imagem embutida', () async {
    final img = File('${Directory.systemTemp.path}/hub_sheet_token.png')..writeAsBytesSync(List.filled(64, 3));
    addTearDown(() => img.deleteSync());
    final c = Character(id: 'a1', name: 'Tora', owner: 'Ana', level: 3)
      ..tokenImage = img.path
      ..roleplay['backstory'] = 'Nasceu numa estação.';
    final text = SheetFile.encode(c, 'sf2e');
    final saved = <String>[];
    final r = await SheetFile.decode(text, (bytes, ext) async {
      final f = File('${Directory.systemTemp.path}/hub_import_${saved.length}$ext')..writeAsBytesSync(bytes);
      saved.add(f.path);
      return f.path;
    });
    addTearDown(() {
      for (final s in saved) {
        File(s).deleteSync();
      }
    });
    expect(r.systemId, 'sf2e');
    expect(r.character.name, 'Tora');
    expect(r.character.id, isNot('a1')); // id novo
    expect(r.character.level, 3);
    expect(r.character.roleplay['backstory'], 'Nasceu numa estação.');
    expect(File(r.character.tokenImage!).lengthSync(), 64);
    expect(() => SheetFile.decode('{"x":1}', (b, e) async => ''), throwsFormatException);
  });
}
