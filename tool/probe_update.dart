// ignore_for_file: avoid_print
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

const _host = 'git.neogex.xyz';
const _proyecto = 'apps/neofy';
final _rePreview = RegExp(r'^\d+\.\d+\.\d+\.\d{3}$');
final _reEstable = RegExp(r'^\d+\.\d+\.\d+$');

bool esMasNueva(String candidata, String actual) {
  List<int> tramos(String v) =>
      v.split(RegExp(r'[.+-]')).map((t) => int.tryParse(t) ?? 0).toList();
  final a = tramos(candidata);
  final b = tramos(actual);
  for (var i = 0; i < (a.length > b.length ? a.length : b.length); i++) {
    final x = i < a.length ? a[i] : 0;
    final y = i < b.length ? b[i] : 0;
    if (x != y) return x > y;
  }
  return false;
}

Future<void> main(List<String> args) async {
  var preview = false;
  var instalada = '0.1.0';
  for (final arg in args) {
    if (arg == '--preview') {
      preview = true;
    } else {
      instalada = arg;
    }
  }

  print(
    'Simulando una instalación en la versión $instalada '
    '(canal: ${preview ? 'Preview' : 'Estable'})\n',
  );

  final endpoint = Uri.parse(
    'https://$_host/api/v4/projects/${Uri.encodeComponent(_proyecto)}/releases?per_page=20',
  );
  var res = await http.get(
    endpoint,
    headers: {'Accept': 'application/json'},
  );
  print('GET $endpoint → HTTP ${res.statusCode}');
  if (res.statusCode == 404 && preview) {
    print('  Aún no hay releases preview publicadas en $_proyecto (al día).');
    exit(0);
  }
  if (res.statusCode != 200) {
    print(res.body);
    exit(1);
  }

  final lista = jsonDecode(res.body) as List<dynamic>;
  final patron = preview ? _rePreview : _reEstable;
  for (var pagina = 2; pagina <= 10; pagina++) {
    if (lista.length < (pagina - 1) * 20 || res.headers['x-next-page'] == '' ||
        lista.whereType<Map<String, dynamic>>().any((r) =>
          patron.hasMatch((r['tag_name'] as String? ?? '').replaceFirst(RegExp('^v'), '')))) {
      break;
    }
    final uri = endpoint.replace(queryParameters: {...endpoint.queryParameters, 'page': '$pagina'});
    res = await http.get(uri, headers: {'Accept': 'application/json'});
    print('GET $uri → HTTP ${res.statusCode}');
    if (res.statusCode != 200) exit(1);
    lista.addAll(jsonDecode(res.body) as List<dynamic>);
  }
  Map<String, dynamic>? j;
  String? version;
  for (final item in lista) {
    if (item is! Map<String, dynamic>) continue;
    final tag = (item['tag_name'] as String? ?? '').trim();
    final v = tag.replaceFirst(RegExp('^v'), '');
    final coincide = preview ? _rePreview.hasMatch(v) : _reEstable.hasMatch(v);
    if (!coincide) continue;
    if (version == null || esMasNueva(v, version)) {
      j = item;
      version = v;
    }
  }
  if (j == null || version == null) {
    print('  Aún no hay releases para este canal en $_proyecto (al día).');
    exit(0);
  }
  final etiqueta = j['tag_name'] as String? ?? '';
  print('  última release: $etiqueta  →  versión $version');

  final assets = j['assets'] as Map<String, dynamic>?;
  final enlaces = (assets?['links'] as List<dynamic>? ?? const [])
      .whereType<Map<String, dynamic>>()
      .toList();
  print('  enlaces de descarga: ${enlaces.length}');
  for (final e in enlaces) {
    print('    ${e['name']}  [${e['link_type']}]  ${e['url']}');
  }

  final exe = enlaces.where((e) {
    final url = e['url'] as String?;
    final uri = url == null ? null : Uri.tryParse(url);
    return uri != null && uri.path.toLowerCase().endsWith('.exe');
  });
  if (exe.isEmpty) {
    print('\n  ✗ La release NO trae instalador: el actualizador lo rechazaría.');
    exit(1);
  }
  final url = exe.first['url'] as String;
  final uri = Uri.parse(url);
  final fiable = uri.scheme == 'https' && uri.host == _host;
  print('  host de la descarga: ${uri.host}  ${fiable ? '(fiable)' : '(RECHAZADO)'}');

  final cambioAEstable = _rePreview.hasMatch(instalada) && !preview;
  final ofrece =
      cambioAEstable ? version != instalada : esMasNueva(version, instalada);
  print(
    '\nVeredicto para $instalada: '
    '${ofrece ? "SE OFRECE ${cambioAEstable ? 'instalar' : 'actualizar a'} $version" : "al día"}',
  );

  final cabeza = await http.head(uri);
  print('HEAD del instalador → HTTP ${cabeza.statusCode}'
      '  ${cabeza.headers['content-type'] ?? ''}'
      '  ${cabeza.headers['content-length'] ?? ''} bytes');
  exit(0);
}
