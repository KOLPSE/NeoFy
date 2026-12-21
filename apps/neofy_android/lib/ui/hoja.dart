import 'package:flutter/material.dart';

import 'tema.dart';

/// Hoja inferior con titulo y opciones, para elegir una sola cosa.
Future<T?> mostrarHoja<T>(
  BuildContext context, {
  required String titulo,
  required List<Widget> Function(BuildContext hoja) opciones,
}) => showModalBottomSheet<T>(
  context: context,
  useRootNavigator: true,
  isScrollControlled: true,
  constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
  builder: (hoja) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargen, 0, kMargen, 8),
            child: Text(titulo, style: Theme.of(hoja).textTheme.titleLarge),
          ),
          ...opciones(hoja),
        ],
      ),
    ),
  ),
);

/// Opcion de una hoja; la elegida lleva la marca verde.
class OpcionHoja extends StatelessWidget {
  const OpcionHoja({
    super.key,
    required this.texto,
    required this.onTap,
    this.detalle,
    this.icono,
    this.elegida = false,
  });
  final String texto;
  final String? detalle;
  final IconData? icono;
  final bool elegida;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return ListTile(
      selected: elegida,
      selectedColor: c.primary,
      leading: icono == null ? null : Icon(icono, color: elegida ? c.primary : c.onSurfaceVariant),
      title: Text(texto),
      subtitle: detalle == null ? null : Text(detalle!, style: TextStyle(color: c.onSurfaceVariant)),
      trailing: elegida ? Icon(Icons.check_rounded, color: c.primary) : null,
      onTap: onTap,
    );
  }
}
