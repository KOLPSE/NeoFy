import 'package:flutter/material.dart';

import 'ajustes.dart';
import 'biblioteca.dart';
import 'buscar.dart';
import 'carpetas.dart';
import 'reproductor.dart';

class Home extends StatefulWidget {
  const Home({super.key});

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int _pestana = 0;
  static const _titulos = ['Carpetas', 'Biblioteca', 'Buscar', 'Ajustes'];

  @override
  Widget build(BuildContext context) {
    // Solo se construye la pestaña visible: no se mantienen montadas las demas.
    final cuerpo = switch (_pestana) {
      0 => const PestanaCarpetas(),
      1 => const PestanaBiblioteca(),
      2 => const PestanaBuscar(),
      _ => const PestanaAjustes(),
    };
    return Scaffold(
      appBar: AppBar(title: Text(_titulos[_pestana]), backgroundColor: Colors.transparent),
      body: cuerpo,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const MiniReproductor(),
          NavigationBar(
            selectedIndex: _pestana,
            onDestinationSelected: (i) => setState(() => _pestana = i),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.folder_outlined), label: 'Carpetas'),
              NavigationDestination(icon: Icon(Icons.library_music_outlined), label: 'Biblioteca'),
              NavigationDestination(icon: Icon(Icons.search), label: 'Buscar'),
              NavigationDestination(icon: Icon(Icons.settings_outlined), label: 'Ajustes'),
            ],
          ),
        ],
      ),
    );
  }
}
