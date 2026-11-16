// Smoke test: la app arranca, muestra el onboarding (RF23) en una
// instalación nueva, y al terminarlo se ve el shell principal.
//
// Usa una base en memoria (igual que los otros tests) en vez de la conexión
// real: AppDatabase() de producción abre un isolate de background + usa
// path_provider, que no tienen plugin real en flutter test y cuelgan
// `_StartupGate` para siempre — antes esto era invisible porque el test no
// esperaba ninguna resolución async.

import 'dart:ffi';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqlite3/open.dart';

import 'package:peso_a_peso/core/providers/app_providers.dart';
import 'package:peso_a_peso/data/local/app_database.dart';
import 'package:peso_a_peso/main.dart';

void main() {
  setUpAll(() async {
    open.overrideFor(
        OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    // main() normalmente inicializa esto antes de runApp(); el test se
    // salta main(), así que hay que hacerlo a mano o cualquier pantalla que
    // formatee fechas en es_CL (Resumen, Presupuestos, Estadísticas) explota.
    await initializeDateFormatting('es_CL', null);
  });

  testWidgets(
      'la app arranca con el onboarding y al terminarlo muestra el shell',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(
            AppDatabase.forTesting(NativeDatabase.memory()),
          ),
        ],
        child: const GastoAManoApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Instalación nueva: primero la bienvenida, no el shell.
    expect(find.text('Empezar'), findsOneWidget);
    expect(find.text('Restaurar respaldo'), findsOneWidget);
    expect(find.text('Registrar'), findsNothing);

    await tester.tap(find.text('Empezar'));
    await tester.pumpAndSettle();
    expect(find.text('PASO 1 DE 3'), findsOneWidget);

    // Continuar sin monto no avanza: pide un monto o "Aún no sé".
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();
    expect(find.text('PASO 1 DE 3'), findsOneWidget);
    await tester.tap(find.text('Aún no sé'));
    await tester.pumpAndSettle();

    expect(find.text('Tus categorías'), findsOneWidget);
    await tester.tap(find.text('Continuar'));
    await tester.pumpAndSettle();

    expect(find.text('Tu primer gasto'), findsOneWidget);
    // Formulario compacto: sin fecha, método de pago ni recurrencia.
    expect(find.text('Pagado con'), findsNothing);
    expect(find.text('Fecha'), findsNothing);
    expect(find.text('Gasto recurrente'), findsNothing);
    await tester.tap(find.text('Lo hago después'));
    await tester.pumpAndSettle();

    // UX04: el shell con el botón central de registro.
    expect(find.text('Registrar'), findsOneWidget);

    // Tras el recorrido, Resumen guía los primeros pasos; nada está hecho
    // todavía ("Aún no sé" y "Lo hago después").
    expect(find.text('Primeros pasos'), findsOneWidget);
    expect(find.text('0 de 4'), findsOneWidget);
    expect(find.text('Define tu presupuesto del mes'), findsOneWidget);

    // Un paso lleva a su pantalla: el presupuesto está en la segunda pestaña.
    await tester.tap(find.text('Define tu presupuesto del mes'));
    await tester.pumpAndSettle();
    expect(find.text('PRESUPUESTO TOTAL'), findsOneWidget);
    await tester.tap(find.text('Resumen'));
    await tester.pumpAndSettle();

    // Se puede ocultar, y no vuelve.
    await tester.tap(find.byTooltip('Ocultar primeros pasos'));
    await tester.pumpAndSettle();
    expect(find.text('Primeros pasos'), findsNothing);

    // Desmontar el árbol DENTRO del test (no dejárselo al teardown
    // automático): así los timers de limpieza de drift que dispara la
    // cancelación de las suscripciones de los StreamProvider (uno por tab
    // del IndexedStack) alcanzan a dispararse con el pump siguiente, en vez
    // de quedar pendientes cuando flutter_test verifica al final.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  });
}
