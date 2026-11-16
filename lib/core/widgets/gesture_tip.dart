import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Renglón que nombra un gesto que no se ve en pantalla (mantener presionado,
/// deslizar una fila). Sin él, editar un acceso rápido o eliminar deslizando
/// solo se descubre por accidente.
class GestureTip extends StatelessWidget {
  const GestureTip(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(Icons.touch_app_outlined,
              size: 14, color: context.colors.inkSoft),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text,
              style: TextStyle(fontSize: 12, color: context.colors.inkSoft)),
        ),
      ],
    );
  }
}
