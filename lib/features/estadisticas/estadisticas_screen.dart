import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/category_icons.dart';
import '../../core/utils/daily_allowance.dart';
import '../../core/utils/formatting.dart';
import '../../core/utils/month_stats.dart';
import '../../core/utils/payment_stats.dart';
import '../../core/widgets/info_hint.dart';
import '../../core/widgets/month_selector.dart';
import '../../core/widgets/month_swipe.dart';
import '../../core/widgets/section_label.dart';
import '../../core/widgets/load_error.dart';
import '../agregar_gasto/agregar_screen.dart' show showRegisterSheet;
import '../../data/local/app_database.dart';
import 'fixed_cost_section.dart';
import 'payment_stats_section.dart';
import 'wishlist_stats_section.dart';
import 'worth_it_section.dart';

class EstadisticasScreen extends ConsumerStatefulWidget {
  const EstadisticasScreen({super.key});

  @override
  ConsumerState<EstadisticasScreen> createState() => _EstadisticasScreenState();
}

class _EstadisticasScreenState extends ConsumerState<EstadisticasScreen> {
  int _touchedIndex = -1;

  /// Con true se ve el análisis completo (cifras del mes, variación, día de
  /// la semana, 6 meses y las secciones avanzadas). Se recuerda.
  bool _showMore = false;
  static const _showMoreKey = 'stats_more_analysis';

  @override
  void initState() {
    super.initState();
    _loadShowMore();
  }

  Future<void> _loadShowMore() async {
    try {
      final saved =
          await ref.read(settingsRepositoryProvider).get(_showMoreKey);
      if (mounted && saved == 'true') setState(() => _showMore = true);
    } catch (_) {
      // Sin ajustes disponibles, parte plegado.
    }
  }

  void _toggleMore() {
    setState(() => _showMore = !_showMore);
    ref
        .read(settingsRepositoryProvider)
        .set(_showMoreKey, '$_showMore')
        .catchError((_) {});
  }

  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  void _prev() {
    setState(() {
      _month = DateTime(_month.year, _month.month - 1);
      _touchedIndex = -1;
    });
  }

  void _next() {
    final next = DateTime(_month.year, _month.month + 1);
    final now = DateTime.now();
    if (!next.isAfter(DateTime(now.year, now.month))) {
      setState(() {
        _month = next;
        _touchedIndex = -1;
      });
    }
  }

  void _goToCurrentMonth() {
    final now = DateTime.now();
    setState(() {
      _month = DateTime(now.year, now.month);
      _touchedIndex = -1;
    });
  }

  bool get _isCurrentMonth {
    final now = DateTime.now();
    return _month.year == now.year && _month.month == now.month;
  }

  /// Los 6 meses que terminan en el mes que se está viendo — así el
  /// gráfico de tendencia también se mueve al navegar hacia atrás.
  List<DateTime> get _months =>
      List.generate(6, (i) => DateTime(_month.year, _month.month - (5 - i)));

  @override
  Widget build(BuildContext context) {
    // Si la app cruza el cambio de mes con esta pantalla en el mes en curso,
    // salta al nuevo mes en vez de quedarse en el anterior.
    ref.listen<DateTime>(currentMonthProvider, (prev, next) {
      if (prev != null && _month == prev) setState(() => _month = next);
    });

    final months = _months;
    final currentMonth = months.last;
    final prevMonth = DateTime(currentMonth.year, currentMonth.month - 1);
    final categoriesAsync = ref.watch(categoriesProvider);
    final txCurrentAsync = ref.watch(monthTransactionsProvider(currentMonth));
    final txPrevAsync = ref.watch(monthTransactionsProvider(prevMonth));
    final totalBudget = ref.watch(monthTotalBudgetProvider(currentMonth));

    return categoriesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => LoadError(e),
      data: (categories) => txCurrentAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(e),
        data: (txCurrent) => _buildContent(
          categories,
          txCurrent,
          txPrevAsync.valueOrNull ?? const [],
          months,
          totalBudget,
        ),
      ),
    );
  }

  Widget _buildContent(
    List<Category> categories,
    List<Transaction> txCurrent,
    List<Transaction> txPrev,
    List<DateTime> months,
    int totalBudget,
  ) {
    final categoriesById = {for (final c in categories) c.id: c};

    final spentByCategory = <String, int>{};
    for (final t in txCurrent) {
      spentByCategory[t.categoryId] =
          (spentByCategory[t.categoryId] ?? 0) + t.amount;
    }
    final prevSpentByCategory = <String, int>{};
    for (final t in txPrev) {
      prevSpentByCategory[t.categoryId] =
          (prevSpentByCategory[t.categoryId] ?? 0) + t.amount;
    }

    final totalCurrentMonth =
        spentByCategory.values.fold<int>(0, (a, b) => a + b);
    // RF04/RF09: `totalBudget` es el presupuesto TOTAL fijado por el
    // usuario (MonthlyBudgets), no la suma de presupuestos por categoría.

    // Ordenadas de mayor a menor gasto: la categoría que más pesa queda
    // primero tanto en la torta (sección más grande arrancando arriba) como
    // en la leyenda, en vez de un orden arbitrario de creación.
    final activeCats = categories
        .where((c) => (spentByCategory[c.id] ?? 0) > 0)
        .toList()
      ..sort((a, b) =>
          (spentByCategory[b.id] ?? 0).compareTo(spentByCategory[a.id] ?? 0));

    final now = DateTime.now();
    final isCurrentCalendarMonth =
        now.year == months.last.year && now.month == months.last.month;
    // Promedio diario y proyección solo sobre el gasto del día a día: los
    // pagos fijos y las cuotas se pagan una vez al mes.
    final pace = monthPace(
      month: months.last,
      today: now,
      transactions: txCurrent,
      templates: ref.watch(recurringTemplatesProvider).valueOrNull ?? const [],
      habitualTransactionIds:
          ref.watch(habitualTransactionIdsProvider).valueOrNull ?? const {},
    );
    // En el mes en curso, la variación compara los mismos días de ambos
    // meses: contra el mes anterior completo, todo parecería ir a la baja.
    var deltaCurrent = spentByCategory;
    var deltaPrev = prevSpentByCategory;
    if (isCurrentCalendarMonth) {
      Map<String, int> byCategory(List<Transaction> txs) {
        final result = <String, int>{};
        for (final t in upToDay(txs, now.day)) {
          result[t.categoryId] = (result[t.categoryId] ?? 0) + t.amount;
        }
        return result;
      }

      deltaCurrent = byCategory(txCurrent);
      deltaPrev = byCategory(txPrev);
    }
    final fromSavings = txCurrent
        .where((t) => !countsAgainstBudget(t))
        .fold<int>(0, (a, t) => a + t.amount);
    final hasHistory = months.any((m) =>
        ref.watch(monthTransactionsProvider(m)).valueOrNull?.isNotEmpty ??
        false);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      children: [
        MonthSelector(
          label: capitalizeMonth(_month, monthFmt),
          onPrev: _prev,
          onNext: _isCurrentMonth ? null : _next,
          onToday: _isCurrentMonth ? null : _goToCurrentMonth,
        ),
        const SizedBox(height: 20),
        // Un mes sin gastos muestra una sola invitación, no una pantalla de
        // ceros y secciones vacías.
        if (txCurrent.isEmpty) ...[
          MonthSwipe(
            month: _month,
            onPrev: _prev,
            onNext: _isCurrentMonth ? null : _next,
            child: _EmptyMonth(
              onAdd: isCurrentCalendarMonth
                  ? () => showRegisterSheet(context)
                  : null,
            ),
          ),
        ] else ...[
          const SectionLabel(
            'Gasto por categoría',
            info: 'Cómo se reparte tu gasto del mes entre categorías. Toca '
                'una porción del gráfico para resaltarla en la lista.',
          ),
          const SizedBox(height: 16),
          _PieSection(
            categories: activeCats,
            spentByCategory: spentByCategory,
            totalSpent: totalCurrentMonth,
            totalBudget: totalBudget,
            fromSavings: fromSavings,
            touchedIndex: _touchedIndex,
            onTouch: (i) => setState(() => _touchedIndex = i),
          ),
          const SizedBox(height: 20),
          // El swipe de mes va sobre la lista: el gráfico tiene sus propios
          // toques.
          MonthSwipe(
            month: _month,
            onPrev: _prev,
            onNext: _isCurrentMonth ? null : _next,
            child: _Legend(
              categories: activeCats,
              spentByCategory: spentByCategory,
              totalSpent: totalCurrentMonth,
              touchedIndex: _touchedIndex,
            ),
          ),
          const SizedBox(height: 32),
          const SectionLabel(
            'Mayores gastos del mes',
            info: 'Los 5 gastos individuales más altos del mes, de mayor a '
                'menor.',
          ),
          const SizedBox(height: 12),
          _TopTransactionsSection(
            transactions: txCurrent,
            categoriesById: categoriesById,
          ),
        ],
        // Lo básico arriba (en qué se fue la plata y los gastos más
        // grandes); el resto del análisis queda a un toque y se recuerda.
        if (txCurrent.isNotEmpty || hasHistory) ...[
          const SizedBox(height: 24),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: context.colors.ink,
              side: BorderSide(color: context.colors.rule),
              minimumSize: const Size.fromHeight(48),
            ),
            onPressed: _toggleMore,
            icon: Icon(_showMore ? Icons.expand_less : Icons.expand_more,
                size: 18),
            label: Text(_showMore ? 'Ver menos análisis' : 'Ver más análisis'),
          ),
        ],
        if (_showMore) ...[
          if (txCurrent.isNotEmpty) ...[
            const SizedBox(height: 24),
            SectionLabel(
              isCurrentCalendarMonth ? 'Mes actual' : 'Resumen del mes',
              info: 'Cifras rápidas del mes que estás viendo. Toca o pasa el '
                  'mouse sobre cada recuadro para saber qué significa.',
            ),
            const SizedBox(height: 16),
            _InsightGrid(pace: pace),
            // Sin mes anterior no hay con qué comparar.
            if (txPrev.isNotEmpty) ...[
              const SizedBox(height: 32),
              SectionLabel(
                'Variación vs. mes anterior',
                info: isCurrentCalendarMonth
                    ? 'Compara lo gastado en cada categoría entre el 1 y el '
                        '${now.day} de este mes con los mismos días del mes '
                        'anterior. Una flecha hacia arriba significa que '
                        'llevas gastado más; hacia abajo, menos.'
                    : 'Compara lo gastado en cada categoría con el mes '
                        'anterior. Una flecha hacia arriba significa que '
                        'gastaste más; hacia abajo, que gastaste menos.',
              ),
              const SizedBox(height: 12),
              _CategoryDeltaSection(
                categories: categories,
                spentByCategory: deltaCurrent,
                prevSpentByCategory: deltaPrev,
              ),
            ],
            const SizedBox(height: 32),
            const SectionLabel(
              'Gasto por día de la semana',
              info: 'Lo que gastas en promedio cada día de la semana (L = '
                  'lunes … D = domingo) en el día a día. No incluye pagos '
                  'fijos ni cuotas, que caen en el día que toque ese mes.',
            ),
            const SizedBox(height: 16),
            _WeekdaySection(
                totals: weekdayAverages(txCurrent, months.last, now)),
          ],
          // El gráfico de tendencia necesita al menos un mes con gastos.
          if (hasHistory) ...[
            const SizedBox(height: 32),
            const SectionLabel(
              'Últimos 6 meses',
              info: 'Gasto total de cada uno de los 6 meses que terminan en el '
                  'mes que estás viendo. Toca una barra para ver su monto.',
            ),
            const SizedBox(height: 16),
            _MonthBarsSection(months: months),
          ],
          PaymentStatsSection(months: months, transactions: txCurrent),
          WorthItSection(months: months, categoriesById: categoriesById),
          FixedCostSection(months: months),
          WishlistStatsSection(month: months.last),
        ],
      ],
    );
  }
}

/// Cuadro de 4 cifras rápidas — inspirado en los grids de stat cards de
/// dashboards de finanzas personales (promedio diario, proyección de
/// cierre, y el quiebre recurrente/variable que solo esta app puede
/// mostrar porque ya distingue gastos recurrentes de manuales).
class _InsightGrid extends StatelessWidget {
  const _InsightGrid({required this.pace});
  final MonthPace pace;

  @override
  Widget build(BuildContext context) {
    final isCurrentMonth = pace.isCurrent;
    final tiles = [
      _StatTile(
        label: 'PROMEDIO DIARIO',
        value: currencyFmt.format(pace.dailyAverage),
        info: 'Lo que ${isCurrentMonth ? 'gastas' : 'gastaste'} por día en el '
            'día a día (comida, transporte, salidas). No incluye pagos fijos '
            'ni cuotas, que se pagan una vez al mes, ni lo pagado con ahorro.',
      ),
      _StatTile(
        label: isCurrentMonth ? 'PROYECCIÓN' : 'TOTAL DEL MES',
        value: currencyFmt.format(pace.projected),
        sub: isCurrentMonth && pace.pendingFixed > 0
            ? 'incluye ${currencyFmt.format(pace.pendingFixed)} por cargar'
            : null,
        info: isCurrentMonth
            ? 'Estimación del gasto al cierre del mes: lo ya registrado, '
                'los pagos fijos que faltan por cargar y tu promedio diario '
                'por los días que quedan. Es una referencia, no un dato '
                'exacto.'
            : 'Suma de todo lo que gastaste en este mes.',
      ),
    ];

    // Dos filas de dos tarjetas que toman el alto de su contenido (antes una
    // grilla con proporción fija, que cortaba las tarjetas con letra grande).
    Widget row(Widget a, Widget b) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: a),
              const SizedBox(width: 12),
              Expanded(child: b),
            ],
          ),
        );
    return Column(
      children: [
        row(tiles[0], tiles[1]),
        const SizedBox(height: 12),
        _Composition(pace: pace),
      ],
    );
  }
}

/// De qué está hecho el gasto del mes, en tres grupos: lo comprometido
/// (pagos fijos y cuotas), los gastos habituales y el resto del día a día.
/// Los habituales van aparte porque no son ni lo uno ni lo otro: previsibles
/// como un pago fijo, pero diarios y se pueden saltar.
class _Composition extends StatelessWidget {
  const _Composition({required this.pace});
  final MonthPace pace;

  @override
  Widget build(BuildContext context) {
    final groups = [
      (
        key: 'fixed',
        label: 'Pagos fijos y cuotas',
        amount: pace.fixed,
        color: context.colors.ink,
      ),
      (
        key: 'habitual',
        label: 'Gastos habituales',
        amount: pace.habitual,
        color: context.colors.green,
      ),
      (
        key: 'rest',
        label: 'Resto del día a día',
        amount: pace.rest,
        color: context.colors.inkSoft,
      ),
      // Sin gastos habituales, esa línea en \$0 solo estorba.
    ].where((g) => g.key != 'habitual' || g.amount > 0).toList();
    final pct = percentagesOf({for (final g in groups) g.key: g.amount});

    return InfoTooltip(
      message: 'Pagos fijos y cuotas: lo ya registrado este mes de arriendo, '
          'suscripciones y compras a plazo. Gastos habituales: los que '
          'confirmas casi a diario, como el metro o la colación. Resto: lo '
          'demás que registras a mano, la parte que más puedes ajustar.',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: context.colors.paperDeep,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.colors.rule),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('CÓMO SE COMPONE TU GASTO',
                      style: TextStyle(
                          fontSize: 10,
                          letterSpacing: 1.0,
                          color: context.colors.inkSoft)),
                ),
                const InfoIcon(size: 13),
              ],
            ),
            const SizedBox(height: 8),
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: SizedBox(
                  height: 10,
                  child: Row(
                    children: [
                      for (final g in groups)
                        if (g.amount > 0)
                          Expanded(
                              flex: g.amount,
                              child: ColoredBox(color: g.color)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            for (final g in groups)
              MergeSemantics(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                            color: g.color,
                            borderRadius: BorderRadius.circular(2)),
                      ),
                      const SizedBox(width: 8),
                      // Wrap: con letra grande el monto baja de línea.
                      Expanded(
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Text(g.label, style: const TextStyle(fontSize: 13)),
                            Text(
                                '${currencyFmt.format(g.amount)} · '
                                '${pct[g.key] ?? 0}%',
                                style:
                                    appAmountTextStyle.copyWith(fontSize: 12)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile(
      {required this.label, required this.value, this.sub, this.info});
  final String label;
  final String value;
  final String? sub;

  /// Explicación de la métrica (hover en escritorio, toque en el teléfono).
  final String? info;

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: context.colors.paperDeep,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 10,
                        letterSpacing: 1.0,
                        color: context.colors.inkSoft)),
              ),
              if (info != null) const InfoIcon(size: 13),
            ],
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value,
                style: appAmountTextStyle.copyWith(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: context.colors.ink)),
          ),
          if (sub != null) ...[
            const SizedBox(height: 2),
            Text(sub!,
                style: appAmountTextStyle.copyWith(
                    fontSize: 11, color: context.colors.inkSoft)),
          ],
        ],
      ),
    );
    return info == null ? tile : InfoTooltip(message: info!, child: tile);
  }
}

/// Mes sin gastos: explica qué va a aparecer aquí y, en el mes en curso,
/// invita a registrar el primero.
class _EmptyMonth extends StatelessWidget {
  const _EmptyMonth({required this.onAdd});

  /// null en un mes pasado: ahí no se invita a registrar.
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.colors.paperDeep,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.bar_chart_outlined, color: context.colors.inkSoft),
          const SizedBox(height: 8),
          Text('Sin gastos registrados este mes.',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: context.colors.ink)),
          if (onAdd != null) ...[
            const SizedBox(height: 4),
            Text(
              'Cuando registres gastos verás aquí en qué se va tu plata, '
              'qué días gastas más y cómo vas respecto del mes anterior.',
              style: TextStyle(fontSize: 13, color: context.colors.inkSoft),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style:
                  FilledButton.styleFrom(backgroundColor: context.colors.ink),
              onPressed: onAdd,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Registrar un gasto'),
            ),
          ],
        ],
      ),
    );
  }
}

class _PieSection extends StatelessWidget {
  const _PieSection({
    required this.categories,
    required this.spentByCategory,
    required this.totalSpent,
    required this.totalBudget,
    required this.fromSavings,
    required this.touchedIndex,
    required this.onTouch,
  });

  final List<Category> categories;
  final Map<String, int> spentByCategory;
  final int totalSpent;
  final int totalBudget;

  /// De [totalSpent], lo pagado con el ahorro de metas (RF52).
  final int fromSavings;
  final int touchedIndex;
  final ValueChanged<int> onTouch;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 230,
      child: Stack(
        alignment: Alignment.center,
        children: [
          PieChart(
            PieChartData(
              pieTouchData: PieTouchData(
                touchCallback: (event, response) {
                  if (response == null ||
                      response.touchedSection == null ||
                      event is FlPointerExitEvent) {
                    onTouch(-1);
                  } else {
                    onTouch(response.touchedSection!.touchedSectionIndex);
                  }
                },
              ),
              borderData: FlBorderData(show: false),
              sectionsSpace: 2,
              centerSpaceRadius: 68,
              sections: List.generate(categories.length, (i) {
                final cat = categories[i];
                final spent = spentByCategory[cat.id] ?? 0;
                final isTouched = i == touchedIndex;
                return PieChartSectionData(
                  value: spent.toDouble(),
                  color: context.colors.category(cat.colorValue),
                  radius: isTouched ? 52 : 42,
                  showTitle: false,
                );
              }),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('GASTADO',
                  style: TextStyle(
                      fontSize: 10,
                      letterSpacing: 1.2,
                      color: context.colors.inkSoft)),
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    currencyFmt.format(totalSpent),
                    style: appAmountTextStyle.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: context.colors.ink),
                  ),
                ),
              ),
              // La torta cuenta todo lo gastado, también lo pagado con
              // ahorro, que no sale del presupuesto: ahí no se compara.
              if (fromSavings > 0)
                Text(
                  'incl. ${currencyFmt.format(fromSavings)} de ahorro',
                  style: TextStyle(fontSize: 11, color: context.colors.inkSoft),
                )
              else if (totalBudget > 0)
                Text(
                  'de ${currencyFmt.format(totalBudget)}',
                  style: TextStyle(fontSize: 11, color: context.colors.inkSoft),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.categories,
    required this.spentByCategory,
    required this.totalSpent,
    required this.touchedIndex,
  });

  final List<Category> categories;
  final Map<String, int> spentByCategory;
  final int totalSpent;
  final int touchedIndex;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(categories.length, (i) {
        final cat = categories[i];
        final spent = spentByCategory[cat.id] ?? 0;
        final pct = totalSpent > 0 ? (spent / totalSpent * 100).round() : 0;
        final isHighlighted = touchedIndex == -1 || touchedIndex == i;

        return AnimatedOpacity(
          duration: const Duration(milliseconds: 150),
          opacity: isHighlighted ? 1.0 : 0.35,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(
              children: [
                Container(
                  width: 3,
                  height: 16,
                  margin: const EdgeInsets.only(right: 8),
                  decoration: BoxDecoration(
                    color: context.colors.category(cat.colorValue),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Icon(iconForCategory(cat),
                    size: 15, color: context.colors.inkSoft),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(cat.name,
                      style:
                          TextStyle(fontSize: 13, color: context.colors.ink)),
                ),
                Text('$pct%',
                    style:
                        TextStyle(fontSize: 12, color: context.colors.inkSoft)),
                const SizedBox(width: 12),
                Text(
                  currencyFmt.format(spent),
                  style: appAmountTextStyle.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: context.colors.ink),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// Compara el gasto de cada categoría con el mes anterior — el mismo tipo
/// de vista que ofrecen las plantillas de presupuesto y apps revisadas
/// (Copilot, Monarch, Spendee) para mostrar si un rubro está subiendo o
/// bajando, no solo cuánto se gastó.
class _CategoryDeltaSection extends StatelessWidget {
  const _CategoryDeltaSection({
    required this.categories,
    required this.spentByCategory,
    required this.prevSpentByCategory,
  });

  final List<Category> categories;
  final Map<String, int> spentByCategory;
  final Map<String, int> prevSpentByCategory;

  @override
  Widget build(BuildContext context) {
    final relevant = categories
        .where((c) =>
            (spentByCategory[c.id] ?? 0) > 0 ||
            (prevSpentByCategory[c.id] ?? 0) > 0)
        .toList()
      ..sort((a, b) =>
          (spentByCategory[b.id] ?? 0).compareTo(spentByCategory[a.id] ?? 0));

    if (relevant.isEmpty) {
      return Text(
        'Sin datos suficientes para comparar con el mes anterior.',
        style: TextStyle(color: context.colors.inkSoft, fontSize: 12),
      );
    }

    return Column(
      children: relevant.map((c) {
        final curr = spentByCategory[c.id] ?? 0;
        final prev = prevSpentByCategory[c.id] ?? 0;
        final color = context.colors.category(c.colorValue);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 28,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Icon(iconForCategory(c), size: 15, color: context.colors.inkSoft),
              const SizedBox(width: 8),
              Expanded(
                child: Text(c.name,
                    style: TextStyle(fontSize: 13, color: context.colors.ink)),
              ),
              Text(
                currencyFmt.format(curr),
                style: appAmountTextStyle.copyWith(
                    fontSize: 12, color: context.colors.inkSoft),
              ),
              const SizedBox(width: 8),
              _DeltaLabel(curr: curr, prev: prev),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _DeltaLabel extends StatelessWidget {
  const _DeltaLabel({required this.curr, required this.prev});
  final int curr;
  final int prev;

  @override
  Widget build(BuildContext context) {
    if (prev == 0) {
      return Text('Nuevo',
          style: TextStyle(fontSize: 11, color: context.colors.inkSoft));
    }
    final diff = curr - prev;
    if (diff == 0) {
      return Text('Igual',
          style: TextStyle(fontSize: 11, color: context.colors.inkSoft));
    }
    final pct = (diff.abs() / prev * 100).round();
    final isDown = diff < 0;
    final color = isDown ? context.colors.green : context.colors.rust;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(isDown ? Icons.arrow_downward : Icons.arrow_upward,
            size: 12, color: color),
        const SizedBox(width: 2),
        Text('$pct%',
            style: TextStyle(
                fontSize: 12, fontWeight: FontWeight.w600, color: color)),
      ],
    );
  }
}

/// En qué días de la semana se concentra el gasto — patrón citado en varias
/// apps de gasto (fines de semana vs. días de semana suelen tener perfiles
/// muy distintos). Mismo estilo visual que `_MonthBarsSection` para no
/// introducir un tercer lenguaje de gráfico en la misma pantalla.
class _WeekdaySection extends StatelessWidget {
  const _WeekdaySection({required this.totals});

  /// Promedio por día de la semana, lunes primero.
  final List<int> totals;

  static const _labels = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

  @override
  Widget build(BuildContext context) {
    final maxVal = totals.reduce((a, b) => a > b ? a : b);
    final maxIndex = maxVal > 0 ? totals.indexOf(maxVal) : -1;

    return Container(
      height: 160,
      padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
      decoration: BoxDecoration(
        color: context.colors.paperDeep,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.rule),
      ),
      child: BarChart(
        BarChartData(
          maxY: maxVal > 0 ? maxVal * 1.25 : 100,
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => context.colors.ink,
              getTooltipItem: (group, _, rod, __) => BarTooltipItem(
                currencyFmt.format(rod.toY.round()),
                TextStyle(
                    color: context.colors.paper,
                    fontSize: 11,
                    fontWeight: FontWeight.w600),
              ),
            ),
          ),
          titlesData: FlTitlesData(
            show: true,
            leftTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 20,
                getTitlesWidget: (value, _) {
                  final i = value.toInt();
                  if (i < 0 || i >= _labels.length) return const SizedBox();
                  return Text(_labels[i],
                      style: TextStyle(
                          fontSize: 11, color: context.colors.inkSoft));
                },
              ),
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: context.colors.rule, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          barGroups: List.generate(7, (i) {
            final isMax = i == maxIndex;
            return BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: totals[i].toDouble(),
                  color: isMax ? context.colors.green : context.colors.rule,
                  width: 22,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}

/// Los gastos individuales más grandes del mes — "biggest expense
/// identification", una de las vistas más citadas en las apps revisadas
/// para detectar de un vistazo qué movimiento puntual pesó más.
class _TopTransactionsSection extends StatelessWidget {
  const _TopTransactionsSection({
    required this.transactions,
    required this.categoriesById,
  });

  final List<Transaction> transactions;
  final Map<String, Category> categoriesById;

  @override
  Widget build(BuildContext context) {
    if (transactions.isEmpty) {
      return Text('Sin gastos registrados este mes.',
          style: TextStyle(color: context.colors.inkSoft, fontSize: 12));
    }
    final top = [...transactions]..sort((a, b) => b.amount.compareTo(a.amount));

    return Column(
      children: top.take(5).map((t) {
        final cat = categoriesById[t.categoryId];
        final color = cat != null
            ? context.colors.category(cat.colorValue)
            : context.colors.inkSoft;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Container(
                width: 3,
                height: 32,
                margin: const EdgeInsets.only(right: 10),
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: color.withAlpha(30),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: cat != null
                    ? Icon(iconForCategory(cat), size: 16, color: color)
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.note.isNotEmpty ? t.note : (cat?.name ?? '—'),
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      DateFormat('d MMM', 'es_CL').format(t.date),
                      style: TextStyle(
                          fontSize: 11, color: context.colors.inkSoft),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                currencyFmt.format(t.amount),
                style: appAmountTextStyle.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: context.colors.ink),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}

class _MonthBarsSection extends ConsumerWidget {
  const _MonthBarsSection({required this.months});
  final List<DateTime> months;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final txPerMonth =
        months.map((m) => ref.watch(monthTransactionsProvider(m))).toList();

    // Construcción segura: índice fijo, no depende del orden de ejecución
    final totals = List.generate(
      months.length,
      (i) => txPerMonth[i].maybeWhen(
        data: (txs) => txs.fold<int>(0, (a, t) => a + t.amount),
        orElse: () => 0,
      ),
    );

    final maxVal = totals.isEmpty
        ? 1.0
        : totals.reduce((a, b) => a > b ? a : b).toDouble();

    return Container(
      height: 200,
      padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
      decoration: BoxDecoration(
        color: context.colors.paperDeep,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.colors.rule),
      ),
      child: BarChart(
        BarChartData(
          maxY: maxVal > 0 ? maxVal * 1.25 : 100,
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => context.colors.ink,
              getTooltipItem: (group, _, rod, __) => BarTooltipItem(
                currencyFmt.format(rod.toY.round()),
                TextStyle(
                    color: context.colors.paper,
                    fontSize: 11,
                    fontWeight: FontWeight.w600),
              ),
            ),
          ),
          titlesData: FlTitlesData(
            show: true,
            leftTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 22,
                getTitlesWidget: (value, _) {
                  final i = value.toInt();
                  if (i < 0 || i >= months.length) return const SizedBox();
                  final label = monthShortFmt.format(months[i]);
                  final cap = label[0].toUpperCase() +
                      label.substring(1, label.length.clamp(1, 3));
                  return Text(cap,
                      style: TextStyle(
                          fontSize: 11, color: context.colors.inkSoft));
                },
              ),
            ),
          ),
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: context.colors.rule, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          barGroups: List.generate(months.length, (i) {
            final isLast = i == months.length - 1;
            return BarChartGroupData(
              x: i,
              barRods: [
                BarChartRodData(
                  toY: totals[i].toDouble(),
                  color: isLast ? context.colors.green : context.colors.rule,
                  width: 28,
                  borderRadius:
                      const BorderRadius.vertical(top: Radius.circular(4)),
                ),
              ],
            );
          }),
        ),
      ),
    );
  }
}
