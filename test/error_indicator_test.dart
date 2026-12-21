import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/core/error_log.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/ui/widgets/error_indicator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('registro guarda as últimas linhas e conta os erros', () {
    final log = ErrorLog.instance..clear();
    for (var i = 0; i < 150; i++) {
      log.add('linha $i');
    }
    expect(log.tail().length, 100);
    expect(log.tail().last, endsWith('linha 149'));
    expect(log.pending.value, 0);
    log.report(StateError('falhou ao salvar'), StackTrace.current, context: 'salvando');
    expect(log.pending.value, 1);
    expect(log.tail().any((l) => l.contains('ERRO (salvando): Bad state: falhou ao salvar')), isTrue);
    log.dismiss();
    expect(log.pending.value, 0);
    log.clear();
  });

  testWidgets('triângulo aparece com erro, abre o aviso, o "?" e dispensa', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final log = ErrorLog.instance..clear();
    addTearDown(log.clear);
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        navigatorKey: nav,
        home: const Scaffold(body: Text('tela')),
        builder: (context, child) => Stack(children: [
          Positioned.fill(child: child!),
          ErrorIndicator(navigatorKey: nav),
        ]),
      ),
    ));
    expect(find.byKey(const ValueKey('error-indicator')), findsNothing);

    log.report(Exception('arquivo bloqueado'), null);
    await tester.pump();
    final tri = find.byKey(const ValueKey('error-indicator'));
    expect(tri, findsOneWidget);
    // Canto inferior esquerdo.
    final r = tester.getRect(tri);
    expect(r.left, lessThan(40));
    expect(r.bottom, greaterThan(tester.view.physicalSize.height / tester.view.devicePixelRatio - 60));

    await tester.tap(tri);
    await tester.pumpAndSettle();
    expect(find.text('Um erro foi detectado'), findsOneWidget);
    expect(find.textContaining('arquivo bloqueado'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('error-help')));
    await tester.pumpAndSettle();
    expect(find.text('Possíveis erros frequentes'), findsWidgets);
    expect(find.text('Antivírus bloqueando arquivos'), findsOneWidget);
    await tester.tap(find.text('Fechar').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Dispensar aviso'));
    await tester.pumpAndSettle();
    expect(find.text('Um erro foi detectado'), findsNothing);
    expect(find.byKey(const ValueKey('error-indicator')), findsNothing);
  });
}
