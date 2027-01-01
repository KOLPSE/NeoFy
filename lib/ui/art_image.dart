import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/art_cache.dart';
import '../core/carga_visible.dart';
import '../core/settings.dart';
import '../core/temas.dart';

class ArtImage extends StatefulWidget {
  const ArtImage({
    super.key,
    required this.url,
    this.urlGrande,
    required this.size,
    this.ancho,
    this.radius,
    this.fit = BoxFit.cover,
  });

  final String? url;

  final String? urlGrande;

  final double size;

  final double? ancho;

  final double? radius;

  final BoxFit fit;

  static const int _escalonPequeno = 64;

  /// Miniaturas (rail, filas, tiles de 40) comparten cubeta para que el
  /// `imageCache` acierte al plegar el sidebar: 28, 32 y 40 no son claves
  /// distintas. Las de 56+ (now playing, cabeceras) se quedan en su tamaño.
  @visibleForTesting
  static int pixelsDeCache(double logico, double dpr) {
    final crudo = (logico * dpr).round().clamp(1, 1920);
    if (logico <= 48) {
      return (ArtImage._escalonPequeno * dpr)
          .round()
          .clamp(ArtImage._escalonPequeno, 256);
    }
    if (logico <= 64) {
      return crudo.clamp(1, 256);
    }
    return (((crudo + 31) ~/ 64) * 64).clamp(128, 512);
  }

  @override
  State<ArtImage> createState() => _ArtImageState();
}

class _ArtImageState extends State<ArtImage> {
  File? _fichero;
  String? _elegida;

  /// Dirección de la que salió [_fichero]: puede ser la del otro tamaño.
  String? _urlDelFichero;

  /// Sin esto, un fallo de red de un instante dejaba la nota musical puesta
  /// hasta cambiar de pantalla.
  static const _esperas = [2, 5, 15, 40, 120];
  int _intentos = 0;
  Timer? _reintento;
  int _peticion = 0;

  String? _urlPara(double dpr) {
    final pixeles = (widget.ancho ?? widget.size) * dpr;
    if (pixeles <= ArtImage._escalonPequeno) return widget.url ?? widget.urlGrande;
    return widget.urlGrande ?? widget.url;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(ArtImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.urlGrande != widget.urlGrande ||
        oldWidget.size != widget.size ||
        oldWidget.ancho != widget.ancho) {
      _resolve();
    }
  }

  void _olvidar() {
    CargaVisible.termina(this);
    _reintento?.cancel();
    _reintento = null;
    _intentos = 0;
    _peticion++;
    _fichero = null;
    _urlDelFichero = null;
  }

  void _resolve() {
    if (modoRendimiento.value) {
      _elegida = null;
      _olvidar();
      return;
    }
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final url = _urlPara(dpr);
    if (url == _elegida) return;
    _elegida = url;
    _olvidar();
    if (url == null) return;
    CargaVisible.empieza(this);
    // Si el jpeg ya está en disco se pinta en el primer frame. Al plegar el
    // rail, esperar un microtask parecía volver a bajar las carátulas.
    _fichero = ArtCache.ficheroSiEstaEnDisco(url);
    _urlDelFichero = url;
    if (_fichero == null) unawaited(_pedir(url));
  }

  Future<void> _pedir(String url) async {
    final peticion = ++_peticion;
    final fichero = await ArtCache.file(url);
    if (!mounted || peticion != _peticion) return;
    if (fichero == null) {
      _reintentar();
      return;
    }
    setState(() {
      _fichero = fichero;
      _urlDelFichero = url;
    });
  }

  void _reintentar() {
    CargaVisible.termina(this);
    if (_intentos >= _esperas.length) return;
    _reintento?.cancel();
    _reintento = Timer(Duration(seconds: _esperas[_intentos++]), () {
      final elegida = _elegida;
      if (!mounted || elegida == null) return;
      // Alterna con el otro tamaño, por si el que falla es solo ese.
      final otra = elegida == widget.url ? widget.urlGrande : widget.url;
      unawaited(_pedir(_intentos.isEven ? otra ?? elegida : elegida));
    });
  }

  /// El archivo está dañado o lo ha borrado la limpieza: se quita también de
  /// la memoria de imágenes, que si no repetiría el fallo, y se vuelve a bajar.
  void _alFallar(File fichero, ImageProvider imagen) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final url = _urlDelFichero;
      if (!mounted || url == null || _fichero?.path != fichero.path) return;
      _fichero = null;
      await imagen.evict();
      await ArtCache.evict(url);
      if (!mounted || _fichero != null) return;
      if (_intentos == 0) {
        _intentos = 1;
        unawaited(_pedir(url));
      } else {
        _reintentar();
      }
    });
  }

  @override
  void initState() {
    super.initState();
    modoRendimiento.addListener(_alCambiarElModo);
  }

  @override
  void dispose() {
    CargaVisible.termina(this);
    _reintento?.cancel();
    modoRendimiento.removeListener(_alCambiarElModo);
    super.dispose();
  }

  void _alCambiarElModo() {
    if (!mounted) return;
    setState(_resolve);
  }

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1.0;
    final ancho = widget.ancho ?? widget.size;
    final alto = widget.size;
    final cacheW = ArtImage.pixelsDeCache(ancho, dpr);
    final cacheH = ArtImage.pixelsDeCache(alto, dpr);
    final cuadrada = (ancho - alto).abs() < 0.5;

    final radio = widget.radius ??
        EstiloNeoFy.de(context).radioDeCaratula(widget.size);

    return ClipRRect(
      borderRadius: BorderRadius.circular(radio),
      child: SizedBox(
        width: ancho,
        height: alto,
        child: _cuerpo(context, cacheW, cuadrada ? cacheH : null),
      ),
    );
  }

  Widget _cuerpo(BuildContext context, int cacheW, int? cacheH) {
    final local = _fichero;
    return local == null
        ? _placeholder(context)
        : _imagen(context, local, cacheW, cacheH);
  }

  Widget _imagen(
    BuildContext context,
    File fichero,
    int cacheW,
    int? cacheH,
  ) {
    final ancho = widget.ancho ?? widget.size;
    final alto = widget.size;
    return Image.file(
      fichero,
      width: ancho,
      height: alto,
      fit: widget.fit,
      cacheWidth: cacheW,
      cacheHeight: cacheH,
      gaplessPlayback: true,
      frameBuilder: !CargaVisible.activa
          ? null
          : (context, hijo, fotograma, yaEstaba) {
              if (yaEstaba || fotograma != null) CargaVisible.termina(this);
              return hijo;
            },
      errorBuilder: (context, error, stack) {
        CargaVisible.termina(this);
        _alFallar(
          fichero,
          ResizeImage.resizeIfNeeded(cacheW, cacheH, FileImage(fichero)),
        );
        return _placeholder(context);
      },
    );
  }

  Widget _placeholder(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final semilla = widget.url ?? widget.urlGrande;

    if (semilla == null) {
      return ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: Icon(
          Icons.music_note,
          size: widget.size * 0.5,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
        ),
      );
    }

    final tono = (semilla.hashCode % 360).abs().toDouble();
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final a = HSLColor.fromAHSL(1, tono, 0.42, oscuro ? 0.30 : 0.68).toColor();
    final b = HSLColor.fromAHSL(1, (tono + 28) % 360, 0.42, oscuro ? 0.20 : 0.56)
        .toColor();

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [a, b],
        ),
      ),
      child: Icon(
        Icons.music_note,
        size: widget.size * 0.45,
        color: Colors.white.withValues(alpha: 0.55),
      ),
    );
  }
}

Color colorFallbackParaSemilla(String semilla) {
  final tono = (semilla.hashCode.abs() % 360).toDouble();
  return HSLColor.fromAHSL(1, tono, 0.44, 0.36).toColor();
}

Color normalizarColorAmbiental(Color color) {
  final hsl = HSLColor.fromColor(color);
  return hsl
      .withLightness(hsl.lightness.clamp(0.18, 0.44))
      .withSaturation(hsl.saturation.clamp(0.0, 0.72))
      .toColor();
}

/// Extrae un color dominante de una carátula ya cacheada en disco (sin red ni trabajo en modo rendimiento).
Future<Color?> extraerColorCaratula(String url) async {
  if (modoRendimiento.value) return null;
  final fichero = ArtCache.ficheroSiEstaEnDisco(url);
  if (fichero == null) return null;
  try {
    final bytes = await fichero.readAsBytes();
    if (bytes.isEmpty || modoRendimiento.value) return null;
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 8,
      targetHeight: 8,
    );
    try {
      final frame = await codec.getNextFrame();
      final imagen = frame.image;
      try {
        final data = await imagen.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        if (data == null) return null;
        final rgba = data.buffer.asUint8List();
        var rSum = 0.0;
        var gSum = 0.0;
        var bSum = 0.0;
        var pesoTotal = 0.0;
        for (var i = 0; i + 3 < rgba.length; i += 4) {
          final a = rgba[i + 3];
          if (a < 128) continue;
          final r = rgba[i].toDouble();
          final g = rgba[i + 1].toDouble();
          final b = rgba[i + 2].toDouble();
          final maxC = math.max(r, math.max(g, b));
          final minC = math.min(r, math.min(g, b));
          final sat = maxC == 0 ? 0.0 : (maxC - minC) / maxC;
          final lum = (r + g + b) / (3 * 255);
          final peso =
              (0.25 + sat * 1.5) * (lum > 0.08 && lum < 0.92 ? 1.0 : 0.25);
          rSum += r * peso;
          gSum += g * peso;
          bSum += b * peso;
          pesoTotal += peso;
        }
        if (pesoTotal <= 0) return null;
        return Color.fromARGB(
          255,
          (rSum / pesoTotal).round().clamp(0, 255),
          (gSum / pesoTotal).round().clamp(0, 255),
          (bSum / pesoTotal).round().clamp(0, 255),
        );
      } finally {
        imagen.dispose();
      }
    } finally {
      codec.dispose();
    }
  } catch (_) {
    return null;
  }
}
