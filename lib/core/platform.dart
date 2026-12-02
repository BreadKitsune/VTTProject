import 'dart:io';

import 'package:flutter/foundation.dart';

bool get isDesktop =>
    !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

bool get isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

/// Linux: HUB_SAFE_WINDOW=1 deixa a janela só com o GTK, sem o controle de
/// janela (window_manager/nativeapi). Serve para diagnosticar o desenho preso
/// num canto da janela em alguns Ubuntu.
bool get safeWindow => !kIsWeb && Platform.isLinux && Platform.environment['HUB_SAFE_WINDOW'] == '1';

/// Pode usar o controle de janela (tamanho, tela cheia...).
bool get canManageWindow => isDesktop && !safeWindow;
