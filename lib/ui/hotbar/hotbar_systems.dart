import 'hotbar_skin.dart';
import 'pf2e_hotbar.dart';
import 'sf2e_hotbar.dart';

/// Hotbar de cada sistema. Sistema novo ganha o próprio arquivo com a
/// aparência e as regras de modo dele, registrado aqui.
HotbarSkin hotbarSkinFor(String systemId) => switch (systemId) {
      'pf2e' => pf2eHotbarSkin,
      'sf2e' => sf2eHotbarSkin,
      _ => HotbarSkin.hub,
    };
