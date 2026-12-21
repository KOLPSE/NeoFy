import 'dart:async';

import 'package:flutter/material.dart';

import '../core/liked_store.dart';
import '../core/models.dart';
import '../core/spotify_api.dart';
import '../core/temas.dart';
import 'corazon_animado.dart';
import 'texto_traducido.dart';

class LikeButton extends StatefulWidget {
  const LikeButton({
    super.key,
    required this.likes,
    required this.uri,
    this.pista,
    this.size = 20,
    this.caja = 36,
  });

  final LikedStore likes;
  final String uri;
  final Track? pista;
  final double size;
  final double caja;

  @override
  State<LikeButton> createState() => _LikeButtonState();
}

class _LikeButtonState extends State<LikeButton> {
  @override
  void initState() {
    super.initState();
    widget.likes.addListener(_sincronizar);
    widget.likes.ensureKnown(widget.uri);
  }

  @override
  void didUpdateWidget(covariant LikeButton old) {
    super.didUpdateWidget(old);
    if (old.likes != widget.likes) {
      old.likes.removeListener(_sincronizar);
      widget.likes.addListener(_sincronizar);
    }
    if (old.uri != widget.uri || old.likes != widget.likes) {
      widget.likes.ensureKnown(widget.uri);
    }
  }

  @override
  void dispose() {
    widget.likes.removeListener(_sincronizar);
    super.dispose();
  }

  void _sincronizar() {
    if (mounted) setState(() {});
  }

  Future<void> _pulsar() async {
    if (!widget.likes.canModify) {
      _avisarFaltaPermiso();
      return;
    }
    try {
      await widget.likes.toggle(widget.uri, pista: widget.pista);
    } catch (e) {
      if (!mounted) return;
      final mensaje = e is ApiException && e.isForbidden
          ? 'Spotify no dejó cambiar tus favoritos: ${e.message}'
          : 'No se pudo cambiar: $e';
      final t = await traducirTexto(context, mensaje);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(t), duration: const Duration(seconds: 3)),
      );
    }
  }

  void _avisarFaltaPermiso() {
    final reauth = widget.likes.onReauth;
    unawaited(() async {
      final t = await traducirTexto(
        context,
        'Tu sesión se inició sin permiso para editar favoritos. Hay que volver '
        'a pasar por Spotify otra vez.',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        duration: const Duration(seconds: 6),
        content: Text(t),
        action: reauth == null
            ? null
            : SnackBarAction(
                label: 'Iniciar sesión',
                onPressed: () => unawaited(reauth()),
              ),
      ));
    }());
  }

  @override
  Widget build(BuildContext context) {
    final lleno = widget.likes.isSaved(widget.uri) ?? false;
    final tooltip = lleno ? 'Quitar de tus me gusta' : 'Guardar en tus me gusta';
    if (EstiloNeoFy.de(context).esExperimental) {
      // El cliente de escritorio de Spotify no usa corazón: «+» para guardar y
      // un check verde fijo cuando la canción ya está guardada.
      return BotonGuardarSpotify(
        guardada: lleno,
        size: widget.size,
        caja: widget.caja,
        tooltip: tooltip,
        onTap: _pulsar,
      );
    }
    return CorazonAnimado(
      lleno: lleno,
      size: widget.size,
      caja: widget.caja,
      tooltip: tooltip,
      onTap: _pulsar,
    );
  }
}

/// «+» / check verde del tema Experimental. Sin animación continua: solo
/// cambia de icono y de color, así que no cuesta nada en modo rendimiento.
class BotonGuardarSpotify extends StatefulWidget {
  const BotonGuardarSpotify({
    super.key,
    required this.guardada,
    required this.tooltip,
    required this.onTap,
    this.size = 20,
    this.caja = 36,
  });

  final bool guardada;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  final double caja;

  @override
  State<BotonGuardarSpotify> createState() => _BotonGuardarSpotifyState();
}

class _BotonGuardarSpotifyState extends State<BotonGuardarSpotify> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final colores = Theme.of(context).colorScheme;
    final color = widget.guardada
        ? colores.primary
        : (_hover ? colores.onSurface : colores.onSurfaceVariant);
    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: InkResponse(
          mouseCursor: WidgetStateMouseCursor.clickable,
          onTap: widget.onTap,
          radius: 18,
          child: SizedBox(
            width: widget.caja,
            height: widget.caja,
            child: Center(
              child: Icon(
                widget.guardada
                    ? Icons.check_circle_rounded
                    : Icons.add_circle_outline_rounded,
                size: widget.size,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
