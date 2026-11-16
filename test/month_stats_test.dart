// Promedio diario, proyección, pagos fijos pendientes y día de la semana:
// los pagos de una vez al mes no se promedian ni se proyectan por día.

import 'package:flutter_test/flutter_test.dart';
import 'package:peso_a_peso/core/utils/month_stats.dart';
import 'package:peso_a_peso/data/local/app_database.dart';

var _id = 0;
Transaction tx(int amount, DateTime date,
        {bool recurring = false, int? templateId, int? planId, int? goalId}) =>
    Transaction(
      id: ++_id,
      categoryId: 'c',
      amount: amount,
      date: date,
      note: '',
      isRecurring: recurring,
      recurringTemplateId: templateId,
      installmentPlanId: planId,
      installmentNumber: planId == null ? null : 1,
      fundedByGoalId: goalId,
    );

RecurringTemplate fixed(int amount,
        {required int lastGenerated, bool active = true, int id = 1}) =>
    RecurringTemplate(
      id: id,
      categoryId: 'c',
      amount: amount,
      note: '',
      dayOfMonth: 25,
      lastGeneratedYearMonth: lastGenerated,
      active: active,
      mode: 'auto',
    );

void main() {
  // Noviembre de 2026 tiene 30 días; el 10 es martes.
  final month = DateTime(2026, 11);
  final today = DateTime(2026, 11, 10, 15);

  group('monthPace, mes en curso', () {
    final txs = [
      tx(400000, DateTime(2026, 11, 5), recurring: true, templateId: 1),
      tx(50000, DateTime(2026, 11, 20), planId: 7), // cuota que aún no vence
      tx(30000, DateTime(2026, 11, 3)),
      tx(70000, DateTime(2026, 11, 9)),
    ];

    test('el promedio diario no incluye el arriendo ni las cuotas', () {
      final pace = monthPace(
          month: month, today: today, transactions: txs, templates: const []);
      // 100.000 del día a día en 10 días; no 550.000 / 10.
      expect(pace.dailyAverage, 10000);
      expect(pace.fixed, 450000);
      expect(pace.rest, 100000);
    });

    test('los habituales van aparte de lo fijo y cuentan en el promedio', () {
      final metro = tx(20000, DateTime(2026, 11, 6));
      final pace = monthPace(
        month: month,
        today: today,
        transactions: [...txs, metro],
        templates: const [],
        habitualTransactionIds: {metro.id},
      );
      expect(pace.fixed, 450000);
      expect(pace.habitual, 20000);
      expect(pace.rest, 100000);
      expect(pace.fixed + pace.habitual + pace.rest, pace.total);
      // 120.000 del día a día en 10 días.
      expect(pace.dailyAverage, 12000);
    });

    test('la proyección suma lo fijo una vez y proyecta solo lo variable', () {
      final pace = monthPace(
          month: month, today: today, transactions: txs, templates: const []);
      // 550.000 ya registrados + 10.000 × 20 días que quedan.
      expect(pace.projected, 750000);
      // La fórmula anterior daba 55.000 × 30 = 1.650.000.
    });

    test('la proyección cuenta los pagos fijos que aún no se cargan', () {
      final pace = monthPace(
        month: month,
        today: today,
        transactions: txs,
        templates: [
          fixed(90000, lastGenerated: 202610), // falta este mes
          fixed(400000, lastGenerated: 202611, id: 2), // ya cargado
          fixed(20000, lastGenerated: 202610, active: false, id: 3),
        ],
      );
      expect(pace.pendingFixed, 90000);
      expect(pace.projected, 840000);
    });

    test('lo pagado con ahorro no marca el ritmo, pero sí está en el total',
        () {
      final pace = monthPace(
        month: month,
        today: today,
        transactions: [
          tx(100000, DateTime(2026, 11, 2)),
          tx(600000, DateTime(2026, 11, 4), goalId: 1),
        ],
        templates: const [],
      );
      expect(pace.dailyAverage, 10000);
      expect(pace.projected, 700000 + 10000 * 20);
    });
  });

  test('monthPace, mes cerrado: la proyección es el total', () {
    final october = DateTime(2026, 10);
    final pace = monthPace(
      month: october,
      today: today,
      transactions: [
        tx(400000, DateTime(2026, 10, 5), recurring: true),
        tx(310000, DateTime(2026, 10, 12)),
      ],
      templates: [fixed(90000, lastGenerated: 202609)],
    );
    expect(pace.isCurrent, isFalse);
    expect(pace.pendingFixed, 0);
    expect(pace.projected, 710000);
    expect(pace.dailyAverage, 10000); // 310.000 en 31 días
  });

  test('upToDay deja los mismos días para comparar con el mes anterior', () {
    final prev = [
      tx(1000, DateTime(2026, 10, 3)),
      tx(2000, DateTime(2026, 10, 10)),
      tx(4000, DateTime(2026, 10, 11)),
    ];
    expect(upToDay(prev, 10).map((t) => t.amount), [1000, 2000]);
  });

  group('weekdayAverages', () {
    test('promedia por las veces que ocurrió el día y omite lo fijo', () {
      final averages = weekdayAverages([
        // Lunes 2 y lunes 9: dos lunes transcurridos.
        tx(10000, DateTime(2026, 11, 2)),
        tx(20000, DateTime(2026, 11, 9)),
        // Arriendo un jueves: no convierte al jueves en el día más caro.
        tx(400000, DateTime(2026, 11, 5), recurring: true),
        // Domingo 1 y 8: 9.000 en dos domingos.
        tx(9000, DateTime(2026, 11, 8)),
      ], month, today);
      expect(averages[0], 15000);
      expect(averages[3], 0);
      expect(averages[6], 4500);
    });

    test('en un mes cerrado cuenta todas las veces del mes', () {
      // Octubre de 2026 tiene 5 jueves.
      final averages = weekdayAverages(
          [tx(50000, DateTime(2026, 10, 1))], DateTime(2026, 10), today);
      expect(averages[3], 10000);
    });
  });
}
