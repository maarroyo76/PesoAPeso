import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../data/local/app_database.dart';
import '../../core/widgets/section_label.dart';
import '../categorias/categorias_screen.dart';
import '../cuotas/cuotas_screen.dart';
import '../lista_espera/lista_espera_screen.dart';
import '../metodos_pago/payment_methods_screen.dart';
import '../recurrentes/recurrentes_screen.dart';
import '../respaldo/respaldo_screen.dart';
import '../simulador/simulador_screen.dart';

/// UX05: todo lo que no es una pestaña, con nombre visible (antes eran tres
/// íconos sin texto en la barra superior). Se llama "Más" y no "Ajustes"
/// porque la mitad son herramientas de uso frecuente —simular una compra, la
/// lista de espera, las cuotas, los recurrentes— que nadie busca en una
/// pantalla de configuración.
class AjustesScreen extends ConsumerWidget {
  const AjustesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Las cuotas solo tienen sentido con una tarjeta de crédito o con alguna
    // compra en cuotas ya registrada; antes de eso, la entrada solo confunde.
    final hasCredit =
        (ref.watch(paymentMethodsProvider).valueOrNull ?? const [])
            .any((m) => m.kind == kPaymentKindCredit);
    final hasPlans =
        ref.watch(installmentPlansProvider).valueOrNull?.isNotEmpty ?? false;
    final showInstallments = hasCredit || hasPlans;
    return Scaffold(
      backgroundColor: context.colors.paper,
      appBar: AppBar(title: const Text('Más')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          const _GroupLabel('Herramientas'),
          const _SettingsTile(
            icon: Icons.calculate_outlined,
            title: 'Simular una compra',
            subtitle: 'Mira cómo quedan tus próximos meses antes de comprar',
            screen: SimuladorScreen(),
          ),
          const Divider(height: 1, indent: 72),
          const _SettingsTile(
            icon: Icons.hourglass_empty,
            title: 'Lista de espera',
            subtitle: 'Compras que decidiste pensar antes de hacer',
            screen: ListaEsperaScreen(),
          ),
          const Divider(height: 1, indent: 72),
          const _SettingsTile(
            icon: Icons.event_repeat_outlined,
            title: 'Gastos recurrentes',
            subtitle: 'Arriendo, suscripciones y otros pagos mensuales',
            screen: RecurrentesScreen(),
          ),
          if (showInstallments) ...const [
            Divider(height: 1, indent: 72),
            _SettingsTile(
              icon: Icons.calendar_view_month_outlined,
              title: 'Compras en cuotas',
              subtitle: 'Cuotas pagadas y pendientes de cada compra',
              screen: CuotasScreen(),
            ),
          ],
          const SizedBox(height: 16),
          const _GroupLabel('Configuración'),
          const _SettingsTile(
            icon: Icons.sell_outlined,
            title: 'Categorías',
            subtitle: 'Crear, editar y elegir ícono y color',
            screen: CategoriasScreen(),
          ),
          const Divider(height: 1, indent: 72),
          const _SettingsTile(
            icon: Icons.credit_card,
            title: 'Métodos de pago',
            subtitle: 'Efectivo, débito y tarjetas de crédito',
            screen: PaymentMethodsScreen(),
          ),
          const Divider(height: 1, indent: 72),
          const _SettingsTile(
            icon: Icons.backup_outlined,
            title: 'Respaldo',
            subtitle: 'Guardar o restaurar tus datos en un archivo',
            screen: RespaldoScreen(),
          ),
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
        child: SectionLabel(text),
      );
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.screen,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget screen;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      leading: Icon(icon, color: context.colors.ink),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: Text(subtitle,
          style: TextStyle(fontSize: 12, color: context.colors.inkSoft)),
      trailing: Icon(Icons.chevron_right, color: context.colors.inkSoft),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => screen),
      ),
    );
  }
}
