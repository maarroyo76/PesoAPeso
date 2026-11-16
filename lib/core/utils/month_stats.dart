/// Cifras de Estadísticas y Resumen que dependen de separar lo que se paga
/// una vez al mes (pagos fijos y cuotas) del gasto del día a día. Todo es
/// puro: recibe los datos ya leídos.
///
/// La regla común: un promedio diario o una proyección solo tiene sentido
/// sobre el gasto variable. El arriendo pagado el día 5 no es "gasto por
/// día", y multiplicarlo por los días del mes proyecta pagarlo varias veces.
library;

import '../../data/local/app_database.dart';
import 'habitual.dart';
import 'projection.dart';

/// Gasto comprometido: pago fijo mensual (RF12) o cuota (RF34).
bool isFixedExpense(Transaction t) =>
    isRecurringExpense(t) || isInstallmentExpense(t);

/// Gasto del día a día: ni pago fijo, ni cuota, ni pagado con el ahorro de
/// una meta (esos son compras puntuales que no marcan el ritmo del mes).
bool isDailyExpense(Transaction t) => isVariableExpense(t);

int _sum(Iterable<Transaction> txs) => txs.fold(0, (s, t) => s + t.amount);

int daysInMonth(DateTime month) => DateTime(month.year, month.month + 1, 0).day;

/// Los gastos fechados hasta el día [day] del mes, inclusive. Sirve para
/// comparar un mes en curso con los mismos días del anterior, y para dejar
/// fuera las cuotas de este mes que aún no vencen.
List<Transaction> upToDay(Iterable<Transaction> transactions, int day) =>
    transactions.where((t) => t.date.day <= day).toList(growable: false);

/// Pagos fijos activos que todavía no se cargan en [month], visto desde
/// [today]: los que el catch-up (RF12) va a registrar cuando llegue su día.
/// 0 si [month] no es el mes en curso.
int pendingFixedPayments(
    Iterable<RecurringTemplate> templates, DateTime month, DateTime today) {
  final m = monthOf(month);
  if (m != monthOf(today)) return 0;
  final ym = m.year * 100 + m.month;
  return templates
      .where((t) => t.active && !isHabitual(t) && t.lastGeneratedYearMonth < ym)
      .fold(0, (s, t) => s + t.amount);
}

/// Ritmo de gasto de un mes.
class MonthPace {
  const MonthPace({
    required this.total,
    required this.fixed,
    required this.habitual,
    required this.pendingFixed,
    required this.dailyAverage,
    required this.projected,
    required this.isCurrent,
  });

  /// Todo lo registrado en el mes.
  final int total;

  /// De [total], lo que viene de pagos fijos y cuotas.
  final int fixed;

  /// De [total], los gastos habituales confirmados (RF47): previsibles como
  /// un pago fijo, pero del día a día y se pueden saltar. Por eso van aparte
  /// de [fixed] y sí entran en [dailyAverage].
  final int habitual;

  /// Pagos fijos del mes que aún no se cargan (solo en el mes en curso).
  final int pendingFixed;

  /// Gasto del día a día por día transcurrido (o por día del mes, si ya
  /// cerró).
  final int dailyAverage;

  /// Gasto estimado al cierre: lo ya registrado, los pagos fijos que faltan
  /// y el ritmo diario por los días que quedan. En un mes cerrado, [total].
  final int projected;
  final bool isCurrent;

  /// Lo que no es fijo ni habitual: el resto del día a día.
  int get rest => total - fixed - habitual;
}

/// Ritmo de [month] visto desde [today], con [transactions] del mes.
MonthPace monthPace({
  required DateTime month,
  required DateTime today,
  required List<Transaction> transactions,
  required Iterable<RecurringTemplate> templates,
  Set<int> habitualTransactionIds = const {},
}) {
  final m = monthOf(month);
  final isCurrent = m == monthOf(today);
  final days = daysInMonth(m);
  final elapsed = isCurrent ? today.day : days;
  final total = _sum(transactions);
  final fixed = _sum(transactions.where(isFixedExpense));
  // Solo lo ya ocurrido marca el ritmo: un gasto con fecha futura no.
  final daily = _sum(upToDay(transactions, elapsed).where(isDailyExpense));
  final average = (daily / elapsed).round();
  final pending = pendingFixedPayments(templates, m, today);
  return MonthPace(
    total: total,
    fixed: fixed,
    habitual: _sum(transactions.where(
        (t) => habitualTransactionIds.contains(t.id) && !isFixedExpense(t))),
    pendingFixed: pending,
    dailyAverage: average,
    projected: isCurrent ? total + pending + average * (days - elapsed) : total,
    isCurrent: isCurrent,
  );
}

/// Gasto del día a día promedio por día de la semana (índice 0 = lunes).
/// Promedia sobre las veces que ese día ocurrió en el mes —hasta [today] si
/// es el mes en curso—: sumar daría más a los días que caen cinco veces, y
/// un pago fijo cae en el día de la semana que toque ese mes.
List<int> weekdayAverages(
    Iterable<Transaction> transactions, DateTime month, DateTime today) {
  final m = monthOf(month);
  final lastDay = m == monthOf(today) ? today.day : daysInMonth(m);
  final sums = List<int>.filled(7, 0);
  final counts = List<int>.filled(7, 0);
  for (var d = 1; d <= lastDay; d++) {
    counts[DateTime(m.year, m.month, d).weekday - 1]++;
  }
  for (final t in transactions) {
    if (t.date.day > lastDay || !isDailyExpense(t)) continue;
    sums[t.date.weekday - 1] += t.amount;
  }
  return [
    for (var i = 0; i < 7; i++)
      counts[i] == 0 ? 0 : (sums[i] / counts[i]).round(),
  ];
}
