// RF51: Resumen separa gastado, ahorrado y disponible, y los aportes a metas
// salen del presupuesto. RF38: cuánto se puede gastar hoy.

import 'dart:ffi';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqlite3/open.dart';
import 'package:peso_a_peso/core/providers/app_providers.dart';
import 'package:peso_a_peso/core/theme/app_theme.dart';
import 'package:peso_a_peso/core/utils/daily_allowance.dart';
import 'package:peso_a_peso/core/utils/formatting.dart';
import 'package:peso_a_peso/data/local/app_database.dart';
import 'package:peso_a_peso/features/resumen/resumen_screen.dart';

void main() {
  setUpAll(() async {
    open.overrideFor(
        OperatingSystem.linux, () => DynamicLibrary.open('libsqlite3.so.0'));
    await initializeDateFormatting('es_CL', null);
  });

  test('disponible = presupuesto − gastos − aportes', () {
    expect(
        availableThisMonth(budget: 500000, spent: 400000, saved: 50000), 50000);
    expect(availableThisMonth(budget: 500000, spent: 480000, saved: 50000),
        -30000);
  });

  group('dailyAllowance', () {
    test('reparte lo disponible entre los días que quedan, incluido hoy', () {
      // 31 de octubre: queda solo hoy.
      expect(dailyAllowance(available: 31000, today: DateTime(2026, 10, 31)),
          31000);
      // 1 de octubre: quedan 31 días.
      expect(
          dailyAllowance(available: 31000, today: DateTime(2026, 10, 1)), 1000);
      // 27 de octubre: quedan 5 días (27 al 31).
      expect(dailyAllowance(available: 50000, today: DateTime(2026, 10, 27)),
          10000);
      // Febrero no bisiesto.
      expect(
          dailyAllowance(available: 28000, today: DateTime(2027, 2, 1)), 1000);
    });

    test('con el presupuesto agotado o excedido es 0', () {
      final today = DateTime(2026, 10, 15);
      expect(dailyAllowance(available: 0, today: today), 0);
      expect(dailyAllowance(available: -5000, today: today), 0);
    });
  });

  group('tarjeta del total en Resumen', () {
    final now = DateTime.now();
    final month = DateTime(now.year, now.month);

    Future<void> pump(WidgetTester tester,
        {required int spent,
        required int saved,
        int budget = 500000,
        List<RecurringTemplate> templates = const []}) async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      const category = Category(
          id: 'ocio',
          name: 'Ocio',
          colorValue: 0xFF6B3F5C,
          iconKey: 'theaters',
          archived: false,
          essential: false);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          // RF62: sin deseos; la base real dejaría timers de sus streams.
          wishlistProvider
              .overrideWith((ref) => Stream.value(<WishlistItem>[])),
          essentialChangesProvider
              .overrideWith((ref) => Stream.value(<CategoryEssentialChange>[])),
          settingProvider.overrideWith((ref, key) => Stream.value(null)),
          paymentMethodsProvider
              .overrideWith((ref) => Stream.value(<PaymentMethod>[])),
          categoriesProvider.overrideWith((ref) => Stream.value([category])),
          monthTransactionsProvider.overrideWith((ref, m) => Stream.value([
                if (m == month)
                  Transaction(
                    id: 1,
                    categoryId: 'ocio',
                    amount: spent,
                    date: DateTime(month.year, month.month, 1, 12),
                    note: '',
                    isRecurring: false,
                  ),
              ])),
          categoryBudgetsProvider
              .overrideWith((ref) => Stream.value(<CategoryBudget>[])),
          monthlyBudgetsProvider.overrideWith((ref) => Stream.value([
                if (budget > 0)
                  MonthlyBudget(
                      year: month.year, month: month.month, amount: budget),
              ])),
          monthlyAdjustmentsProvider
              .overrideWith((ref) => Stream.value(<MonthlyAdjustment>[])),
          monthContributedProvider
              .overrideWith((ref, m) => Stream.value(m == month ? saved : 0)),
          recurringTemplatesProvider
              .overrideWith((ref) => Stream.value(templates)),
        ],
        child: const MaterialApp(home: Scaffold(body: ResumenScreen())),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('muestra gastado, ahorrado, disponible y el monto de hoy',
        (tester) async {
      await pump(tester, spent: 400000, saved: 50000);
      // A la vista, una sola respuesta: cuánto queda. El desglose se abre.
      expect(find.text('TE QUEDAN ESTE MES'), findsOneWidget);
      expect(find.text('Gastado'), findsNothing);
      await tester.tap(find.text('Ver desglose'));
      await tester.pump();
      expect(find.text('Gastado'), findsOneWidget);
      expect(find.text('Ahorrado'), findsOneWidget);
      expect(find.text('Disponible'), findsOneWidget);
      // El ejemplo de I2: quedan $50.000 libres, no $100.000.
      expect(find.text(currencyFmt.format(50000)), findsWidgets);
      expect(find.text(currencyFmt.format(100000)), findsNothing);
      expect(find.text('PUEDES GASTAR HOY'), findsOneWidget);
      final perDay = dailyAllowance(available: 50000, today: DateTime.now());
      expect(find.text(currencyFmt.format(perDay)), findsWidgets);
    });

    testWidgets('excedido: hoy muestra \$0 y el desglose el monto excedido',
        (tester) async {
      await pump(tester, spent: 480000, saved: 50000);
      expect(find.text('TE PASASTE POR'), findsOneWidget);
      expect(find.text(currencyFmt.format(30000)), findsOneWidget);
      await tester.tap(find.text('Ver desglose'));
      await tester.pump();
      expect(find.text('Excedido'), findsOneWidget);
      expect(find.text(currencyFmt.format(30000)), findsNWidgets(2));
      expect(find.text(currencyFmt.format(0)), findsOneWidget);
      expect(
          find.text('Ya usaste todo el presupuesto del mes'), findsOneWidget);
    });

    testWidgets('los pagos fijos que faltan se apartan del monto de hoy',
        (tester) async {
      final prev = DateTime(month.year, month.month - 1);
      await pump(tester, spent: 400000, saved: 0, templates: [
        RecurringTemplate(
          id: 1,
          categoryId: 'ocio',
          amount: 40000,
          note: 'Internet',
          dayOfMonth: 28,
          lastGeneratedYearMonth: prev.year * 100 + prev.month,
          active: true,
          mode: 'auto',
        ),
      ]);
      // Quedan \$100.000, pero \$40.000 ya tienen destino.
      expect(find.text(currencyFmt.format(100000)), findsOneWidget);
      expect(find.textContaining('Aún faltan por cargar'), findsOneWidget);
      final perDay = dailyAllowance(available: 60000, today: DateTime.now());
      expect(find.text(currencyFmt.format(perDay)), findsOneWidget);
    });

    testWidgets('sin presupuesto: ofrece definirlo y no marca nada excedido',
        (tester) async {
      await pump(tester, spent: 12000, saved: 0, budget: 0);
      expect(find.text('Definir presupuesto'), findsOneWidget);
      expect(find.textContaining('presupuestado'), findsNothing);
      expect(find.text('Excedido'), findsNothing);
      expect(find.text('PUEDES GASTAR HOY'), findsNothing);
      // La categoría tampoco tiene presupuesto: no va en rojo.
      expect(find.text('Sin presupuesto'), findsOneWidget);
      final context = tester.element(find.text('Sin presupuesto'));
      final rust = context.colors.rust;
      final amounts =
          tester.widgetList<Text>(find.text(currencyFmt.format(12000)));
      expect(amounts.any((t) => t.style?.color == rust), isFalse);

      await tester.tap(find.text('Definir presupuesto'));
      final container = ProviderScope.containerOf(context);
      expect(container.read(selectedTabProvider), 1);
    });
  });
}
