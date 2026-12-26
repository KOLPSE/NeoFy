import 'dart:io';

import 'package:dbus/dbus.dart';

const _idApp = 'xyz.neogex.neofy';

/// Mete NeoFy en su propio ámbito de systemd (`app-xyz.neogex.neofy-PID.scope`).
///
/// Los monitores del sistema de Linux agrupan por ámbito, y los procesos
/// auxiliares heredan el de quien los lanza. El escritorio suele crearlo al
/// abrir la app desde el menú, pero no al abrir el AppImage o desde una
/// terminal. Hay que llamarla antes de lanzar ningún auxiliar.
///
/// Sin systemd no hace nada: la app funciona igual.
Future<bool> agruparProcesosEnLinux() async {
  if (!Platform.isLinux) return false;
  DBusClient? cliente;
  try {
    if (yaTieneAmbito(File('/proc/self/cgroup').readAsStringSync())) return true;
    cliente = DBusClient.session();
    final systemd = DBusRemoteObject(
      cliente,
      name: 'org.freedesktop.systemd1',
      path: DBusObjectPath('/org/freedesktop/systemd1'),
    );
    await systemd
        .callMethod(
          'org.freedesktop.systemd1.Manager',
          'StartTransientUnit',
          [
            DBusString('app-$_idApp-$pid.scope'),
            const DBusString('fail'),
            _propiedades({
              'Description': const DBusString('NeoFy'),
              'Slice': const DBusString('app.slice'),
              'CollectMode': const DBusString('inactive-or-failed'),
              'PIDs': DBusArray.uint32([pid]),
            }),
            DBusArray(DBusSignature('(sa(sv))')),
          ],
          replySignature: DBusSignature('o'),
        )
        .timeout(const Duration(seconds: 1));
    return true;
  } catch (_) {
    return false;
  } finally {
    await cliente?.close();
  }
}

DBusArray _propiedades(Map<String, DBusValue> valores) => DBusArray(
  DBusSignature('(sv)'),
  [
    for (final e in valores.entries)
      DBusStruct([DBusString(e.key), DBusVariant(e.value)]),
  ],
);

/// `true` si [cgroup] (el contenido de `/proc/self/cgroup`) ya es un ámbito
/// o servicio de NeoFy.
bool yaTieneAmbito(String cgroup) => cgroup
    .split('\n')
    .any((l) => l.split('/').last.trim().startsWith('app-') && l.contains(_idApp));
