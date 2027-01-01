import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

import 'registro_memoria.dart';

class UsoDeRecursos {
  const UsoDeRecursos({
    this.app = 0,
    this.audio = 0,
    this.metadatos = 0,
    this.cpu = 0,
  });

  final int app;
  final int audio;
  final int metadatos;

  final double cpu;

  int get total => app + audio + metadatos;

  static String mb(int bytes) => '${(bytes / (1 << 20)).round()} MB';

  bool pareceIgualQue(UsoDeRecursos otro) =>
      (total - otro.total).abs() < (1 << 20) &&
      (app - otro.app).abs() < (1 << 20) &&
      (cpu - otro.cpu).abs() < 0.5;

  @override
  String toString() =>
      'app ${mb(app)} + audio ${mb(audio)} + metadatos ${mb(metadatos)}, '
      'CPU ${cpu.toStringAsFixed(1)} %';
}

final class _ContadoresDeMemoria extends Struct {
  @Uint32()
  external int cb;
  @Uint32()
  external int pageFaultCount;
  @IntPtr()
  external int peakWorkingSetSize;
  @IntPtr()
  external int workingSetSize;
  @IntPtr()
  external int quotaPeakPagedPoolUsage;
  @IntPtr()
  external int quotaPagedPoolUsage;
  @IntPtr()
  external int quotaPeakNonPagedPoolUsage;
  @IntPtr()
  external int quotaNonPagedPoolUsage;
  @IntPtr()
  external int pagefileUsage;
  @IntPtr()
  external int peakPagefileUsage;
}

final class _ContadoresDeMemoriaEx extends Struct {
  @Uint32()
  external int cb;
  @Uint32()
  external int pageFaultCount;
  @IntPtr()
  external int peakWorkingSetSize;
  @IntPtr()
  external int workingSetSize;
  @IntPtr()
  external int quotaPeakPagedPoolUsage;
  @IntPtr()
  external int quotaPagedPoolUsage;
  @IntPtr()
  external int quotaPeakNonPagedPoolUsage;
  @IntPtr()
  external int quotaNonPagedPoolUsage;
  @IntPtr()
  external int pagefileUsage;
  @IntPtr()
  external int peakPagefileUsage;
  @IntPtr()
  external int privateUsage;
}

final class _ContadoresDeMemoriaEx2 extends Struct {
  @Uint32()
  external int cb;
  @Uint32()
  external int pageFaultCount;
  @IntPtr()
  external int peakWorkingSetSize;
  @IntPtr()
  external int workingSetSize;
  @IntPtr()
  external int quotaPeakPagedPoolUsage;
  @IntPtr()
  external int quotaPagedPoolUsage;
  @IntPtr()
  external int quotaPeakNonPagedPoolUsage;
  @IntPtr()
  external int quotaNonPagedPoolUsage;
  @IntPtr()
  external int pagefileUsage;
  @IntPtr()
  external int peakPagefileUsage;
  @IntPtr()
  external int privateUsage;
  @IntPtr()
  external int privateWorkingSetSize;
  @Uint64()
  external int sharedCommitUsage;
}

typedef _OpenProcessC = IntPtr Function(Uint32, Int32, Uint32);
typedef _OpenProcessDart = int Function(int, int, int);
typedef _CloseHandleC = Int32 Function(IntPtr);
typedef _CloseHandleDart = int Function(int);
typedef _GetMemC = Int32 Function(IntPtr, Pointer<Void>, Uint32);
typedef _GetMemDart = int Function(int, Pointer<Void>, int);

typedef _GetTimesC = Int32 Function(
    IntPtr, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>);
typedef _GetTimesDart = int Function(
    int, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>);

typedef _EmptyWorkingSetC = Int32 Function(IntPtr);
typedef _EmptyWorkingSetDart = int Function(int);

typedef _MallocTrimC = Int32 Function(IntPtr);
typedef _MallocTrimDart = int Function(int);

class ResourceMonitor extends ChangeNotifier {
  ResourceMonitor({
    required this.pidsDeSidecars,
    this.pidsParaPodar,
    this.antesDePodar,
  });

  final List<int?> Function() pidsDeSidecars;

  /// Procesos auxiliares que se pueden podar al pasar del techo. Si es
  /// `null`, los mismos que se miden. Permite dejar fuera el audio mientras
  /// suena.
  final List<int?> Function()? pidsParaPodar;

  /// Se llama al pasar del techo, antes de devolver memoria al sistema.
  final void Function()? antesDePodar;

  static const _intervalo = Duration(seconds: 3);

  UsoDeRecursos uso = const UsoDeRecursos();
  Timer? _timer;
  Timer? _apuntes;
  bool _activo = false;

  /// Solo Windows se actualiza solo, así que solo ahí hace falta.
  final RegistroDeMemoria registro = RegistroDeMemoria();
  bool _visible = true;

  int? techoBytes;

  static const _entrePodas = Duration(seconds: 30);
  DateTime _ultimaPoda = DateTime.fromMillisecondsSinceEpoch(0);

  int _ticksAnteriores = 0;
  DateTime? _momentoAnterior;

  static const _acceso = 0x1000 | 0x0010;

  static final _kernel32 =
      Platform.isWindows ? DynamicLibrary.open('kernel32.dll') : null;
  static final _psapi =
      Platform.isWindows ? DynamicLibrary.open('psapi.dll') : null;

  static final _openProcess = _kernel32
      ?.lookupFunction<_OpenProcessC, _OpenProcessDart>('OpenProcess');
  static final _closeHandle = _kernel32
      ?.lookupFunction<_CloseHandleC, _CloseHandleDart>('CloseHandle');
  static final _getProcessTimes = _kernel32
      ?.lookupFunction<_GetTimesC, _GetTimesDart>('GetProcessTimes');
  static final _getMemoryInfo =
      _psapi?.lookupFunction<_GetMemC, _GetMemDart>('GetProcessMemoryInfo');
  static final _emptyWorkingSet = _psapi
      ?.lookupFunction<_EmptyWorkingSetC, _EmptyWorkingSetDart>('EmptyWorkingSet');

  static final _mallocTrim = _buscarMallocTrim();

  static _MallocTrimDart? _buscarMallocTrim() {
    if (!Platform.isLinux) return null;
    try {
      return DynamicLibrary.process()
          .lookupFunction<_MallocTrimC, _MallocTrimDart>('malloc_trim');
    } catch (_) {
      return null;
    }
  }

  void start() {
    _activo = true;
    if (Platform.isWindows) {
      // Sigue aunque la ventana esté oculta: son tres consultas al sistema.
      _apuntes ??= Timer.periodic(RegistroDeMemoria.cada, (_) => _apuntar());
    }
    if (!_visible) return;
    _muestrear();
    _timer ??= Timer.periodic(_intervalo, (_) => _muestrear());
  }

  void setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    if (!visible) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    if (_activo) {
      _muestrear();
      _timer ??= Timer.periodic(_intervalo, (_) => _muestrear());
    }
  }

  void _apuntar() {
    var total = 0;
    for (final p in [pid, ...pidsDeSidecars()]) {
      total += _medir(p).$1;
    }
    registro.apuntar(total);
  }

  void _muestrear() {
    final pids = <int?>[pid, ...pidsDeSidecars()];

    var ticks = 0;
    final memoria = <int>[];
    for (final p in pids) {
      final m = _medir(p);
      memoria.add(m.$1);
      ticks += m.$2;
    }

    final ahora = DateTime.now();
    final antes = _momentoAnterior;
    var cpu = uso.cpu;
    if (antes != null) {
      if (ticks < _ticksAnteriores) {
        cpu = 0.0;
      } else {
        final segundos = ahora.difference(antes).inMicroseconds / 1e6;
        if (segundos > 0) {
          final segundosDeCpu = (ticks - _ticksAnteriores) / 1e7;
          cpu = (segundosDeCpu / segundos / Platform.numberOfProcessors * 100)
              .clamp(0.0, 100.0);
        }
      }
    }
    _ticksAnteriores = ticks;
    _momentoAnterior = ahora;

    final nuevo = UsoDeRecursos(
      app: memoria[0],
      audio: memoria.length > 1 ? memoria[1] : 0,
      metadatos: memoria.length > 2 ? memoria[2] : 0,
      cpu: cpu,
    );
    final techo = techoBytes;
    if (techo != null &&
        nuevo.total > techo &&
        ahora.difference(_ultimaPoda) > _entrePodas) {
      _ultimaPoda = ahora;
      antesDePodar?.call();
      devolverMemoriaAlSistema((pidsParaPodar ?? pidsDeSidecars)());
    }

    if (nuevo.pareceIgualQue(uso)) return;
    uso = nuevo;
    notifyListeners();
  }

  static void devolverMemoriaAlSistema(List<int?> procesos) {
    if (Platform.isLinux) {
      _mallocTrim?.call(0);
      return;
    }
    final abrir = _openProcess;
    final vaciar = _emptyWorkingSet;
    final cerrar = _closeHandle;
    if (abrir == null || vaciar == null || cerrar == null) return;
    final unicos = <int>{pid, ...procesos.whereType<int>()};
    for (final p in unicos) {
      final handle = abrir(0x0400 | 0x0100, 0, p);
      if (handle == 0) continue;
      vaciar(handle);
      cerrar(handle);
    }
  }

  static (int, int) _medir(int? proceso) {
    if (proceso == null) return (0, 0);
    return Platform.isWindows ? _medirWindows(proceso) : _medirLinux(proceso);
  }

  static (int, int) _medirLinux(int proceso) {
    try {
      final ticks = ticksDeStat(File('/proc/$proceso/stat').readAsStringSync());

      var bytes = 0;
      final rollup = File('/proc/$proceso/smaps_rollup');
      if (rollup.existsSync()) {
        bytes = pssDeSmapsRollup(rollup.readAsStringSync());
      }
      if (bytes == 0) {
        bytes = rssDeStatm(File('/proc/$proceso/statm').readAsStringSync());
      }
      return (bytes, ticks);
    } catch (_) {
      return (0, 0);
    }
  }

  static final _reEspacios = RegExp(r'\s+');

  @visibleForTesting
  static int pssDeSmapsRollup(String rollup) {
    for (final linea in const LineSplitter().convert(rollup)) {
      final dosPuntos = linea.indexOf(':');
      if (dosPuntos < 0) continue;
      if (linea.substring(0, dosPuntos).trim() != 'Pss') continue;
      final resto = linea.substring(dosPuntos + 1).trim();
      final numero = resto.split(_reEspacios).first;
      final kb = int.tryParse(numero);
      return kb == null ? 0 : kb * 1024;
    }
    return 0;
  }

  @visibleForTesting
  static int rssDeStatm(String statm) {
    final campos = statm.trim().split(_reEspacios);
    if (campos.length < 2) return 0;
    return (int.tryParse(campos[1]) ?? 0) * _tamanoDePagina;
  }

  @visibleForTesting
  static int ticksDeStat(String stat) {
    final cierre = stat.lastIndexOf(')');
    if (cierre < 0) return 0;
    final campos = stat.substring(cierre + 1).trim().split(_reEspacios);
    if (campos.length < 13) return 0;
    final utime = int.tryParse(campos[11]) ?? 0;
    final stime = int.tryParse(campos[12]) ?? 0;
    return (utime + stime) * _cienNanosPorTick;
  }

  static const int _tamanoDePagina = 4096;

  static const int _cienNanosPorTick = 100000;

  @visibleForTesting
  static int elegirBytesWindows({
    required int workingSet,
    required int privateUsage,
    required int privateWorkingSet,
  }) {
    if (privateWorkingSet > 0) return privateWorkingSet;
    if (privateUsage > 0 && workingSet > 0) {
      return math.min(workingSet, privateUsage);
    }
    return workingSet > 0 ? workingSet : privateUsage;
  }

  static (int, int) _medirWindows(int proceso) {
    final abrir = _openProcess;
    final memoria = _getMemoryInfo;
    final tiempos = _getProcessTimes;
    final cerrar = _closeHandle;
    if (abrir == null || memoria == null || tiempos == null || cerrar == null) {
      return (0, 0);
    }

    final handle = abrir(_acceso, 0, proceso);
    if (handle == 0) return (0, 0);

    final buf = calloc<_ContadoresDeMemoriaEx2>();
    final ft = calloc<Uint64>(4);
    try {
      var bytes = 0;
      final ptr = buf.cast<Void>();
      var tam = sizeOf<_ContadoresDeMemoriaEx2>();
      buf.ref.cb = tam;
      var ok = memoria(handle, ptr, tam);
      if (ok == 0) {
        tam = sizeOf<_ContadoresDeMemoriaEx>();
        buf.ref.cb = tam;
        ok = memoria(handle, ptr, tam);
      }
      if (ok == 0) {
        tam = sizeOf<_ContadoresDeMemoria>();
        buf.ref.cb = tam;
        ok = memoria(handle, ptr, tam);
      }
      if (ok != 0) {
        bytes = elegirBytesWindows(
          workingSet: buf.ref.workingSetSize,
          privateUsage: buf.ref.privateUsage,
          privateWorkingSet: buf.ref.privateWorkingSetSize,
        );
      }

      var ticks = 0;
      if (tiempos(handle, ft, ft + 1, ft + 2, ft + 3) != 0) {
        ticks = (ft + 2).value + (ft + 3).value;
      }
      return (bytes, ticks);
    } finally {
      calloc.free(buf);
      calloc.free(ft);
      cerrar(handle);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _apuntes?.cancel();
    super.dispose();
  }
}
