import 'package:flutter/material.dart';
import 'package:neofy_core/podcasts.dart';

import '../core/idioma.dart';
import '../core/motor.dart';
import '../core/web_api.dart';
import 'app.dart';
import 'descargas.dart';
import 'hoja.dart';
import 'menu.dart';
import 'widgets.dart';

const kSaltoAtras = Duration(seconds: -15);
const kSaltoAdelante = Duration(seconds: 30);
const kVelocidades = [0.8, 1.0, 1.2, 1.5, 1.7, 2.0];

String etiquetaVelocidad(double v) => '${v == v.roundToDouble() ? v.round() : '$v'.replaceAll('.', ',')}×';

/// «Quedan 32 min», «Escuchado» o nada si no se ha empezado.
String? estadoDelEpisodio(ProgresoEpisodio? p) => switch (p) {
  null => null,
  _ when p.escuchado => tr('Escuchado'),
  _ when p.empezado => tr('Quedan {t}', {'t': duracionDeEpisodio(p.quedaMs < 60000 ? 60000 : p.quedaMs)}),
  _ => null,
};

/// Un episodio abierto suelto sigue al acabar con los de su programa. Sin
/// Premium lo completa la cola de YouTube; con Premium, el programa entero.
Future<void> reproducirEpisodio(Servicios s, Item e) async {
  if (!s.motor.sinPremium && !(s.motor.descargado?.call(e.uri) ?? false)) {
    String? programa;
    try {
      programa = await s.api.programaDeEpisodio(e.uri).timeout(const Duration(seconds: 3));
    } catch (_) {
      // Sin saber el programa suena solo.
    }
    if (programa != null) {
      return s.motor.reproducirContexto(
        programa,
        desde: e.comoPista,
        nombre: e.subtitulo.isEmpty ? null : e.subtitulo,
      );
    }
  }
  await s.motor.reproducirPistas([e.uri], primera: e.comoPista);
}

/// Lo que se lleva escuchado, de 0 a 1.
class BarraEpisodio extends StatelessWidget {
  const BarraEpisodio(this.fraccion, {super.key});
  final double fraccion;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: fraccion.clamp(0, 1),
    minHeight: 3,
    borderRadius: BorderRadius.circular(2),
    backgroundColor: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.16),
  );
}

/// Flecha circular con los segundos dentro, igual que en escritorio.
class IconoSalto extends StatelessWidget {
  const IconoSalto(this.cuanto, {super.key, this.tam = 40});
  final Duration cuanto;
  final double tam;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: tam,
    child: Stack(
      alignment: Alignment.center,
      children: [
        Transform.flip(flipX: !cuanto.isNegative, child: Icon(Icons.replay_rounded, size: tam)),
        Padding(
          padding: EdgeInsets.only(top: tam * 0.14),
          child: Text(
            '${cuanto.inSeconds.abs()}',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: tam * 0.3,
              height: 1,
              fontWeight: FontWeight.w800,
              color: IconTheme.of(context).color,
            ),
          ),
        ),
      ],
    ),
  );
}

Future<void> elegirVelocidad(BuildContext context) async {
  final s = ServiciosScope.de(context);
  final v = await mostrarHoja<double>(
    context,
    titulo: tr('Velocidad'),
    opciones: (hoja) => [
      for (final v in kVelocidades)
        OpcionHoja(
          texto: etiquetaVelocidad(v),
          elegida: v == s.ajustes.velocidad,
          onTap: () => Navigator.pop(hoja, v),
        ),
    ],
  );
  if (v == null) return;
  await s.ajustes.fijarPodcasts(velocidad: v);
  await s.motor.fijarVelocidad(v);
}

/// Fila de episodio: fecha, lo que dura o lo que queda y una barra si está a
/// medias.
class FilaEpisodio extends StatelessWidget {
  const FilaEpisodio({super.key, required this.pista, required this.onTap});
  final Item pista;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = ServiciosScope.de(context);
    final motor = s.motor;
    final d = s.descargas;
    return ListenableBuilder(
      listenable: Listenable.merge([motor, s.cambiosDeProgreso, ?d]),
      builder: (context, _) {
        final p = s.progreso?.de(pista.uri);
        return FilaItem.deItem(
          pista,
          conTipo: false,
          detalle: [
            if (pista.fecha.isNotEmpty) pista.fecha.split('T').first.split('-').reversed.join('/'),
            estadoDelEpisodio(p) ?? duracionDeEpisodio(pista.duracionMs),
          ].where((t) => t.isNotEmpty).join(' • '),
          progreso: p != null && p.empezado ? p.fraccion : null,
          activa: motor.pista?.uri == pista.uri,
          sonando: motor.estado == EstadoReproduccion.sonando,
          onTap: onTap,
          onLongPress: () => mostrarMenu(context, pista),
          derecha: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Descargarlo está en el menú: aquí solo se ve si baja o ya está.
              if (d != null && (d.enCurso(pista.uri) != null || d.tiene(pista.uri))) BotonDescarga(item: pista, tam: 22),
              IconButton(
                tooltip: tr('Más opciones'),
                icon: Icon(Icons.more_vert_rounded, color: Theme.of(context).colorScheme.onSurfaceVariant),
                onPressed: () => mostrarMenu(context, pista),
              ),
            ],
          ),
        );
      },
    );
  }
}
