import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../agregar_gasto/agregar_screen.dart' show showRegisterSheet;
import '../recurrentes/recurrentes_screen.dart';

/// Clave en AppSettings de la guía "Primeros pasos". El recorrido inicial la
/// deja en [kFirstStepsPending]; pasa a [kFirstStepsDone] cuando el usuario
/// la oculta o completa todo. Sin valor (instalaciones anteriores a la guía,
/// o quien restauró un respaldo) no se muestra.
const kFirstStepsKey = 'first_steps';
const kFirstStepsPending = 'pending';
const kFirstStepsDone = 'done';

/// Lo que conviene hacer después del recorrido inicial, con su avance. Cada
/// paso se marca solo, según los datos, y lleva a la pantalla donde se hace.
class FirstStepsCard extends ConsumerWidget {
  const FirstStepsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(settingProvider(kFirstStepsKey)).valueOrNull !=
        kFirstStepsPending) {
      return const SizedBox.shrink();
    }
    final transactions = ref.watch(allTransactionsProvider).valueOrNull;
    final templates = ref.watch(recurringTemplatesProvider).valueOrNull;
    final goals = ref.watch(savingsGoalsProvider).valueOrNull;
    // Hasta saber qué está hecho no se muestra nada: evita que un paso
    // aparezca pendiente y se marque un instante después.
    if (transactions == null || templates == null || goals == null) {
      return const SizedBox.shrink();
    }
    final month = ref.watch(currentMonthProvider);
    final hasBudget = ref.watch(monthTotalBudgetProvider(month)) > 0;

    void goToTab(int index) =>
        ref.read(selectedTabProvider.notifier).state = index;
    void finish() => ref
        .read(settingsRepositoryProvider)
        .set(kFirstStepsKey, kFirstStepsDone);

    final steps = [
      (
        done: transactions.isNotEmpty,
        title: 'Registra un gasto',
        detail: 'Con el botón "+" de abajo, desde cualquier pantalla.',
        onTap: () {
          showRegisterSheet(context);
        },
      ),
      (
        done: hasBudget,
        title: 'Define tu presupuesto del mes',
        detail: 'Así sabrás cuánto te queda y cuánto puedes gastar por día.',
        onTap: () => goToTab(1),
      ),
      (
        done: templates.isNotEmpty,
        title: 'Agrega tus pagos fijos',
        detail: 'El arriendo o las suscripciones se registran solos cada mes.',
        onTap: () {
          Navigator.push(context,
              MaterialPageRoute(builder: (_) => const RecurrentesScreen()));
        },
      ),
      (
        done: goals.isNotEmpty,
        title: 'Crea una meta de ahorro',
        detail:
            'Para unas vacaciones, un fondo de emergencia o lo que quieras.',
        onTap: () => goToTab(2),
      ),
    ];
    final doneCount = steps.where((s) => s.done).length;
    if (doneCount == steps.length) {
      // Todo hecho: la guía se retira sola y no vuelve.
      WidgetsBinding.instance.addPostFrameCallback((_) => finish());
      return const SizedBox.shrink();
    }

    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 8),
      decoration: BoxDecoration(
        color: context.colors.paperDeep,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: context.colors.rule),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('Primeros pasos',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        color: context.colors.ink)),
              ),
              Text('$doneCount de ${steps.length}',
                  style:
                      TextStyle(fontSize: 12, color: context.colors.inkSoft)),
              IconButton(
                tooltip: 'Ocultar primeros pasos',
                icon:
                    Icon(Icons.close, size: 18, color: context.colors.inkSoft),
                onPressed: finish,
              ),
            ],
          ),
          for (final s in steps)
            Semantics(
              button: !s.done,
              label: s.done ? '${s.title}: listo' : null,
              excludeSemantics: s.done,
              child: InkWell(
                onTap: s.done ? null : s.onTap,
                borderRadius: BorderRadius.circular(8),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Icon(
                          s.done
                              ? Icons.check_circle
                              : Icons.radio_button_unchecked,
                          size: 20,
                          color: s.done
                              ? context.colors.green
                              : context.colors.inkSoft,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.title,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: s.done
                                      ? context.colors.inkSoft
                                      : context.colors.ink,
                                  decoration: s.done
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              if (!s.done)
                                Text(s.detail,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: context.colors.inkSoft)),
                            ],
                          ),
                        ),
                        if (!s.done)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: Icon(Icons.chevron_right,
                                size: 16, color: context.colors.inkSoft),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
