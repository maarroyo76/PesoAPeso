// UX07: las pantallas principales no se desbordan con la letra del sistema
// al 200% en un teléfono típico (390x844).

import 'package:flutter_test/flutter_test.dart';

import 'package:peso_a_peso/features/estadisticas/estadisticas_screen.dart';

import 'support/main_screens.dart';

void main() {
  setUpAll(setUpMainScreens);

  for (final (name, screen) in mainScreens) {
    testWidgets('$name sin desbordes con letra al 200%', (tester) async {
      final dispose = await pumpMainScreen(tester, screen, textScale: 2.0);
      // Sin expect explícito: un desborde hace fallar el test por sí solo,
      // con el widget y la línea que lo causa en el reporte.
      await dispose();
    });
  }

  testWidgets('Estadísticas: el análisis completo se abre con un toque',
      (tester) async {
    final dispose = await pumpMainScreen(tester, const EstadisticasScreen(),
        textScale: 2.0);
    // A la vista, solo lo básico.
    expect(find.text('GASTO POR CATEGORÍA'), findsOneWidget);
    expect(find.text('PROMEDIO DIARIO'), findsNothing);

    await tester.scrollUntilVisible(find.text('Ver más análisis'), 200);
    await tester.tap(find.text('Ver más análisis'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('PROMEDIO DIARIO'), 200);
    expect(find.text('Ver menos análisis'), findsWidgets);
    await dispose();
  });
}
