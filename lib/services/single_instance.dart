import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// Single-instance guard backed by a named Windows mutex, plus a named event
/// used to ask the already running instance to show its window.
class SingleInstance {
  SingleInstance._();

  static const String mutexName = r'Local\DshControl.SingleInstance';
  static const String activateEventName = r'Local\DshControl.Activate';

  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final int Function(Pointer<Void>, int, Pointer<Utf16>) _createMutex =
      _kernel32.lookupFunction<
          IntPtr Function(Pointer<Void>, Int32, Pointer<Utf16>),
          int Function(Pointer<Void>, int, Pointer<Utf16>)>('CreateMutexW');

  static final int Function(Pointer<Void>, int, int, Pointer<Utf16>)
      _createEvent = _kernel32.lookupFunction<
          IntPtr Function(Pointer<Void>, Int32, Int32, Pointer<Utf16>),
          int Function(Pointer<Void>, int, int, Pointer<Utf16>)>('CreateEventW');

  static final int Function(int, int, Pointer<Utf16>) _openEvent =
      _kernel32.lookupFunction<
          IntPtr Function(Uint32, Int32, Pointer<Utf16>),
          int Function(int, int, Pointer<Utf16>)>('OpenEventW');

  static final int Function(int) _setEvent = _kernel32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('SetEvent');

  static final int Function(int, int) _waitForSingleObject =
      _kernel32.lookupFunction<Uint32 Function(IntPtr, Uint32),
          int Function(int, int)>('WaitForSingleObject');

  static final int Function(int) _closeHandle =
      _kernel32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
          'CloseHandle');

  static final int Function() _getLastError =
      _kernel32.lookupFunction<Uint32 Function(), int Function()>(
          'GetLastError');

  static const int _errorAlreadyExists = 183;
  static const int _eventModifyState = 0x0002;
  static const int _waitObjectSignaled = 0;

  int _mutex = 0;
  int _event = 0;
  Timer? _poll;

  bool get isPrimary => _mutex != 0;

  /// Tries to become the primary instance. Returns false when another instance
  /// already owns the mutex (in that case [signalExistingInstance] is called).
  static Future<SingleInstance> acquire({
    String mutexName = SingleInstance.mutexName,
    String activateEventName = SingleInstance.activateEventName,
  }) async {
    final SingleInstance instance = SingleInstance._();
    // Resolve GetLastError before CreateMutexW: the lazy lookupFunction
    // resolution itself calls into kernel32 and resets the thread's last-error
    // value, which would hide ERROR_ALREADY_EXISTS from the check below.
    final int Function() getLastError = _getLastError;
    final Pointer<Utf16> name = mutexName.toNativeUtf16();
    try {
      instance._mutex = _createMutex(nullptr, 1, name);
      if (instance._mutex != 0 && getLastError() == _errorAlreadyExists) {
        _closeHandle(instance._mutex);
        instance._mutex = 0;
        await signalExistingInstance(activateEventName: activateEventName);
        return instance;
      }
    } finally {
      calloc.free(name);
    }

    if (instance._mutex != 0) {
      final Pointer<Utf16> eventName = activateEventName.toNativeUtf16();
      try {
        instance._event = _createEvent(nullptr, 0, 0, eventName);
      } finally {
        calloc.free(eventName);
      }
    }
    return instance;
  }

  /// Asks an already running instance to show its window.
  static Future<void> signalExistingInstance({
    String activateEventName = SingleInstance.activateEventName,
  }) async {
    for (int attempt = 0; attempt < 10; attempt++) {
      final Pointer<Utf16> name = activateEventName.toNativeUtf16();
      int handle = 0;
      try {
        handle = _openEvent(_eventModifyState, 0, name);
      } finally {
        calloc.free(name);
      }
      if (handle != 0) {
        _setEvent(handle);
        _closeHandle(handle);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Calls [onActivate] whenever another instance asks this one to show itself.
  void listenForActivation(void Function() onActivate) {
    if (_event == 0) {
      return;
    }
    _poll = Timer.periodic(const Duration(milliseconds: 300), (_) {
      if (_event == 0) {
        return;
      }
      if (_waitForSingleObject(_event, 0) == _waitObjectSignaled) {
        onActivate();
      }
    });
  }

  void dispose() {
    _poll?.cancel();
    _poll = null;
    if (_event != 0) {
      _closeHandle(_event);
      _event = 0;
    }
    if (_mutex != 0) {
      _closeHandle(_mutex);
      _mutex = 0;
    }
  }
}
