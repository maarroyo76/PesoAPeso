// UX: tooltips informativos, atajo "volver al mes actual" y swipe de meses
// en Resumen.

import 'dart:ffi';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqlite3/open.dart';
import 'package:peso_a_peso/core/providers/app_providers.dart';
import 'package:peso_a_peso/core/utils/formatting.dart';
import 'package:peso_a_peso/core/widgets/info_hint.dart';
import 'package:peso_a_peso/core/widgets/load_error.dart';
import 'package:peso_a_peso/core/widgets/section_label.dart';
import 'package:peso_a_peso/data/local/app_database.dart';
import 'package:peso_a_peso/features/ajustes/ajustes_screen.dart';
import 'package:peso_a_peso/features/estadisticas/estadisticas_screen.dart';
import 'package:peso_a_peso/features/agregar_gasto/agregar_screen.dart';
import 'package:peso_a_peso/features/presupuestos/presupuestos_screen.dart';
import 'package:peso_a_peso/features/resumen/resumen_screen.dart';

void main() {
  setUpAll(() async {
    open.overrideFor(
        OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    await initializeDateFormatting('es_CL', null);
  });

  Widget app(Widget screen, AppDatabase db) {
    const category = Category(
        id: 'ocio',
        name: 'Ocio',
        colorValue: 0xFF6B3F5C,
        iconKey: 'theaters',
        archived: false,
        essential: false);
    return ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        // RF62: sin deseos; la base real dejaría timers de sus streams.
        wishlistProvider.overrideWith((ref) => Stream.value(<WishlistItem>[])),
        essentialChangesProvider
            .overrideWith((ref) => Stream.value(<CategoryEssentialChange>[])),
        habitualTransactionIdsProvider
            .overrideWith((ref) => Stream.value(<int>{})),
        settingProvider.overrideWith((ref, key) => Stream.value(null)),
        paymentMethodsProvider
            .overrideWith((ref) => Stream.value(<PaymentMethod>[])),
        categoriesProvider.overrideWith((ref) => Stream.value([category])),
        monthTransactionsProvider
            .overrideWith((ref, month) => Stream.value(<Transaction>[])),
        // Estadísticas sin gastos es corta: se construyen también sus
        // secciones finales, que leen todos los gastos.
        allTransactionsProvider
            .overrideWith((ref) => Stream.value(<Transaction>[])),
        installmentTransactionsProvider
            .overrideWith((ref) => Stream.value(<Transaction>[])),
        installmentPlansProvider
            .overrideWith((ref) => Stream.value(<InstallmentPlan>[])),
        categoryBudgetsProvider
            .overrideWith((ref) => Stream.value(<CategoryBudget>[])),
        monthlyBudgetsProvider
            .overrideWith((ref) => Stream.value(<MonthlyBudget>[])),
        monthlyAdjustmentsProvider
            .overrideWith((ref) => Stream.value(<MonthlyAdjustment>[])),
        monthContributedProvider.overrideWith((ref, month) => Stream.value(0)),
        quickExpenseTemplatesProvider
            .overrideWith((ref) => Stream.value(<QuickExpenseTemplate>[])),
        recurringTemplatesProvider
            .overrideWith((ref) => Stream.value(<RecurringTemplate>[])),
      ],
      child: MaterialApp(home: Scaffold(body: screen)),
    );
  }

  testWidgets('InfoTooltip muestra la explicación al tocar', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Center(
          child:
              InfoTooltip(message: 'Explicación de prueba', child: Text('X')),
        ),
      ),
    ));
    expect(find.text('Explicación de prueba'), findsNothing);
    await tester.tap(find.text('X'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Explicación de prueba'), findsOneWidget);
  });

  testWidgets('LoadError muestra un mensaje para el usuario, no el error',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: LoadError(StateError('SqliteException(1)'))),
    ));
    expect(find.text('No se pudieron cargar estos datos.'), findsOneWidget);
    expect(find.textContaining('Sqlite'), findsNothing);
  });

  testWidgets('SectionLabel con info muestra el ícono; sin info no',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: Column(children: [
          SectionLabel('Con info', info: 'Algo'),
          SectionLabel('Sin info'),
        ]),
      ),
    ));
    expect(find.byIcon(Icons.info_outline), findsOneWidget);
  });

  testWidgets('el swipe sobre el gasto del mes cambia de mes', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(app(const ResumenScreen(), db));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    final current = capitalizeMonth(DateTime(now.year, now.month), monthFmt);
    final prev = capitalizeMonth(DateTime(now.year, now.month - 1), monthFmt);

    expect(find.text(current), findsOneWidget);
    expect(find.text('Volver al mes actual'), findsOneWidget);
    // El atajo existe pero está oculto (opacidad 0) en el mes actual.
    expect(
        tester
            .widget<AnimatedOpacity>(find.ancestor(
                of: find.text('Volver al mes actual'),
                matching: find.byType(AnimatedOpacity)))
            .opacity,
        0);

    // Swipe a la derecha: mes anterior.
    await tester.fling(find.text('GASTO DEL MES'), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text(prev), findsOneWidget);
    expect(
        tester
            .widget<AnimatedOpacity>(find.ancestor(
                of: find.text('Volver al mes actual'),
                matching: find.byType(AnimatedOpacity)))
            .opacity,
        1);

    // Swipe a la izquierda: vuelve al mes actual.
    await tester.fling(find.text('GASTO DEL MES'), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text(current), findsOneWidget);

    // En el mes actual no se puede avanzar más.
    await tester.fling(find.text('GASTO DEL MES'), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text(current), findsOneWidget);

    // "Volver al mes actual" desde un mes pasado.
    await tester.fling(find.text('GASTO DEL MES'), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    await tester.fling(find.text('GASTO DEL MES'), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Volver al mes actual'));
    await tester.pumpAndSettle();
    expect(find.text(current), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('la pista de swipe sale una vez y no vuelve tras usarla',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(app(const ResumenScreen(), db));
    await tester.pumpAndSettle();
    expect(find.text('Desliza para cambiar de mes'), findsOneWidget);

    // Al primer swipe se oculta y queda registrada como vista.
    await tester.fling(find.text('GASTO DEL MES'), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Desliza para cambiar de mes'), findsNothing);
    expect(await db.getSetting('swipe_month_hint_seen'), 'true');

    // Una pantalla nueva (otra sesión) ya no la muestra.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(const ResumenScreen(), db));
    await tester.pumpAndSettle();
    expect(find.text('Desliza para cambiar de mes'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('la pista se oculta sola a los 8 segundos', (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(app(const ResumenScreen(), db));
    await tester.pumpAndSettle();
    expect(find.text('Desliza para cambiar de mes'), findsOneWidget);

    await tester.pump(const Duration(seconds: 9));
    await tester.pumpAndSettle();
    expect(find.text('Desliza para cambiar de mes'), findsNothing);
    expect(await db.getSetting('swipe_month_hint_seen'), 'true');

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Estadísticas: el swipe sobre la tarjeta del mes cambia de mes',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(app(const EstadisticasScreen(), db));
    await tester.pumpAndSettle();

    final now = DateTime.now();
    final current = capitalizeMonth(DateTime(now.year, now.month), monthFmt);
    final prev = capitalizeMonth(DateTime(now.year, now.month - 1), monthFmt);
    expect(find.text(current), findsOneWidget);

    // Sin gastos: una sola invitación, sin recuadros en \$0 ni secciones
    // vacías.
    expect(find.text('Registrar un gasto'), findsOneWidget);
    expect(find.text('PROMEDIO DIARIO'), findsNothing);
    expect(find.text('VARIACIÓN VS. MES ANTERIOR'), findsNothing);
    expect(find.text('ÚLTIMOS 6 MESES'), findsNothing);

    const empty = 'Sin gastos registrados este mes.';
    await tester.fling(find.text(empty), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text(prev), findsOneWidget);
    // En un mes pasado no se invita a registrar.
    expect(find.text('Registrar un gasto'), findsNothing);

    await tester.fling(find.text(empty), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text(current), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Resumen vacío en el mes actual abre el registro (UX10, UX04)',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(app(const ResumenScreen(), db));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Registrar un gasto'));
    // El desplazamiento se aplica en el cuadro siguiente.
    await tester.pump();
    await tester.tap(find.text('Registrar un gasto'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(AgregarScreen), findsOneWidget,
        reason: 'se abre la hoja de registro sobre Resumen');
    await tester.tap(find.byTooltip('Cerrar'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    // En un mes pasado no se invita a registrar.
    await tester.fling(find.text('GASTO DEL MES'), const Offset(300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('Registrar un gasto'), findsNothing);
    expect(find.text('Sin gastos registrados este mes.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('sin monto, el error sale junto al campo y no en un aviso',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(app(const AgregarScreen(), db));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Registrar gasto'));
    await tester.pump();
    await tester.tap(find.text('Registrar gasto'));
    await tester.pump();
    expect(find.text('Ingresa un monto mayor a 0'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);

    // Al escribir, el error desaparece.
    await tester.enterText(find.byType(TextField).first, '1500');
    await tester.pump();
    expect(find.text('Ingresa un monto mayor a 0'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('Presupuestos: sin presupuesto no hay rojo y el diálogo guía',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(app(const PresupuestosScreen(), db));
    await tester.pumpAndSettle();

    expect(find.text('Sin presupuesto · toca para definirlo'), findsOneWidget);
    expect(find.textContaining('Excedido'), findsNothing);

    await tester.tap(find.text('Ocio'));
    await tester.pumpAndSettle();
    expect(find.text('Presupuesto – Ocio'), findsOneWidget);
    expect(find.textContaining('desde este mes en adelante'), findsOneWidget);

    // Vacío: avisa en vez de no hacer nada.
    await tester.tap(find.text('Guardar'));
    await tester.pump();
    expect(find.text('Ingresa un monto, o 0 para quitarlo'), findsOneWidget);
    expect(find.text('Presupuesto – Ocio'), findsOneWidget);

    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });

  testWidgets('"Más" muestra cada sección con su nombre (UX05)',
      (tester) async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(app(const AjustesScreen(), db));
    await tester.pumpAndSettle();
    // Sin tarjeta de crédito ni compras en cuotas, esa entrada no aparece.
    expect(find.text('Compras en cuotas'), findsNothing);
    expect(find.text('HERRAMIENTAS'), findsOneWidget);
    expect(find.text('CONFIGURACIÓN'), findsOneWidget);
    expect(find.text('Simular una compra'), findsOneWidget);
    expect(find.text('Categorías'), findsOneWidget);
    expect(find.text('Gastos recurrentes'), findsOneWidget);
    // La lista es más larga que la pantalla del test.
    await tester.scrollUntilVisible(find.text('Respaldo'), 200);
    expect(find.text('Respaldo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await db.close();
  });
}
