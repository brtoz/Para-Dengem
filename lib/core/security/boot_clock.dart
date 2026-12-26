import 'dart:ffi';

import 'package:ffi/ffi.dart';

final class _Timespec extends Struct {
  @Long()
  external int seconds;
  @Long()
  external int nanoseconds;
}

final _clockGettime = DynamicLibrary.process().lookupFunction<
    Int Function(Int, Pointer<_Timespec>), int Function(int, Pointer<_Timespec>)>('clock_gettime');

/// Telefonun açılışından beri geçen süre. Uykuda da ilerler, kullanıcı
/// saatini değiştirince etkilenmez (Android `elapsedRealtime` ile aynı saat).
Duration timeSinceBoot() {
  const clockBoottime = 7;
  final t = calloc<_Timespec>();
  try {
    if (_clockGettime(clockBoottime, t) != 0) throw StateError('clock_gettime');
    return Duration(seconds: t.ref.seconds, microseconds: t.ref.nanoseconds ~/ 1000);
  } finally {
    calloc.free(t);
  }
}
