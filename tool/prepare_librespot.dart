import 'dart:convert';
import 'dart:io';

const repositorio = 'https://github.com/librespot-org/librespot.git';
const revision = 'd36f9f1907e8cc9d68a93f8ebc6b627b1bf7267d';

Future<String> git(Directory directorio, List<String> argumentos) async {
  final resultado = await Process.run(
    'git',
    argumentos,
    workingDirectory: directorio.path,
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  if (resultado.exitCode != 0) {
    throw ProcessException(
      'git',
      argumentos,
      '${resultado.stderr}',
      resultado.exitCode,
    );
  }
  return (resultado.stdout as String).trim();
}

Future<void> main() async {
  final tool = File.fromUri(Platform.script).parent;
  final parche = File.fromUri(
    tool.uri.resolve('librespot/spotify-transitions.patch'),
  );
  final transiciones = File.fromUri(tool.uri.resolve('librespot/transitions.rs'));
  final huellaParche = await git(tool, [
    'hash-object',
    '--no-filters',
    parche.path,
  ]);
  final huellaTransiciones = await git(tool, [
    'hash-object',
    '--no-filters',
    transiciones.path,
  ]);
  final builds = Directory.fromUri(tool.uri.resolve('librespot-build/'));
  await builds.create(recursive: true);
  final nombre =
      'src-${huellaParche.substring(0, 10)}-${huellaTransiciones.substring(0, 10)}';
  final fuente = Directory.fromUri(builds.uri.resolve('$nombre/'));
  final marcador = File.fromUri(fuente.uri.resolve('.neofy-ready'));

  if (!await marcador.exists()) {
    final temporal = await builds.createTemp('librespot-');
    final buildsReal = await builds.resolveSymbolicLinks();
    if (await temporal.parent.resolveSymbolicLinks() != buildsReal ||
        await fuente.parent.resolveSymbolicLinks() != buildsReal) {
      throw StateError('La fuente debe quedar en tool/librespot-build.');
    }
    try {
      await git(temporal, ['init', '--quiet']);
      await git(temporal, ['fetch', '--depth=1', repositorio, revision]);
      await git(temporal, [
        '-c',
        'core.autocrlf=false',
        'checkout',
        '--quiet',
        '--detach',
        'FETCH_HEAD',
      ]);
      if (await git(temporal, ['rev-parse', 'HEAD']) != revision) {
        throw StateError('La revisión de librespot no coincide.');
      }
      await git(temporal, ['apply', '--whitespace=nowarn', parche.path]);
      await transiciones.copy(
        File.fromUri(temporal.uri.resolve('playback/src/transitions.rs')).path,
      );
      await File.fromUri(
        temporal.uri.resolve('.neofy-ready'),
      ).writeAsString(revision);
      try {
        await temporal.rename(fuente.path);
      } on FileSystemException {
        if (!await marcador.exists()) rethrow;
      }
    } finally {
      if (await temporal.exists()) await temporal.delete(recursive: true);
    }
  }
  stdout.writeln(fuente.path);
}
