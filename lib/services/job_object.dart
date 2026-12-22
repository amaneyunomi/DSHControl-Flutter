import 'dart:ffi';

import 'package:ffi/ffi.dart';

/// A Windows job object that terminates every descendant process when the job
/// handle is closed, so DSH worker processes never outlive the controller.
class JobObject {
  JobObject._(this._handle);

  static const int _jobObjectExtendedLimitInformationClass = 9;
  static const int _jobObjectLimitKillOnJobClose = 0x2000;

  /// Size of JOBOBJECT_EXTENDED_LIMIT_INFORMATION on 64-bit Windows:
  /// basic limit info (64) + IO counters (48) + four SIZE_T (32).
  /// (A larger size is rejected with ERROR_BAD_LENGTH.)
  static const int _extendedLimitInfoSize = 144;

  /// Offset of LimitFlags inside JOBOBJECT_BASIC_LIMIT_INFORMATION.
  static const int _limitFlagsOffset = 16;

  static const int _processTerminate = 0x0001;
  static const int _processSetQuota = 0x0100;

  static final DynamicLibrary _kernel32 = DynamicLibrary.open('kernel32.dll');

  static final int Function(Pointer<Void>, Pointer<Utf16>) _createJobObject =
      _kernel32.lookupFunction<
          IntPtr Function(Pointer<Void>, Pointer<Utf16>),
          int Function(Pointer<Void>, Pointer<Utf16>)>('CreateJobObjectW');

  static final int Function(int, int, Pointer<Void>, int) _setInformationJobObject =
      _kernel32.lookupFunction<
          Int32 Function(IntPtr, Int32, Pointer<Void>, Uint32),
          int Function(int, int, Pointer<Void>, int)>('SetInformationJobObject');

  static final int Function(int, int) _assignProcessToJobObject =
      _kernel32.lookupFunction<Int32 Function(IntPtr, IntPtr),
          int Function(int, int)>('AssignProcessToJobObject');

  static final int Function(int, int) _terminateJobObject =
      _kernel32.lookupFunction<Int32 Function(IntPtr, Uint32),
          int Function(int, int)>('TerminateJobObject');

  static final int Function(int, int, int) _openProcess =
      _kernel32.lookupFunction<IntPtr Function(Uint32, Int32, Uint32),
          int Function(int, int, int)>('OpenProcess');

  static final int Function(int) _closeHandle =
      _kernel32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
          'CloseHandle');

  static final int Function() _getLastError =
      _kernel32.lookupFunction<Uint32 Function(), int Function()>(
          'GetLastError');

  int _handle;

  static JobObject? tryCreateFor(
    int processId,
    void Function(String message)? warning,
  ) {
    int job = 0;
    int processHandle = 0;
    try {
      job = _createJobObject(nullptr, nullptr);
      if (job == 0) {
        warning?.call('创建作业对象失败（Win32 错误 ${_getLastError()}），将使用进程树终止。');
        return null;
      }

      final Pointer<Uint8> info = calloc<Uint8>(_extendedLimitInfoSize);
      try {
        (info.cast<Uint32>() + (_limitFlagsOffset ~/ 4)).value =
            _jobObjectLimitKillOnJobClose;
        final int ok = _setInformationJobObject(
          job,
          _jobObjectExtendedLimitInformationClass,
          info.cast<Void>(),
          _extendedLimitInfoSize,
        );
        if (ok == 0) {
          warning?.call('设置作业对象失败（Win32 错误 ${_getLastError()}），将使用进程树终止。');
          _closeHandle(job);
          return null;
        }
      } finally {
        calloc.free(info);
      }

      processHandle = _openProcess(
        _processSetQuota | _processTerminate,
        0,
        processId,
      );
      if (processHandle == 0) {
        warning?.call('无法打开 DSH 进程句柄（Win32 错误 ${_getLastError()}），将使用进程树终止。');
        _closeHandle(job);
        return null;
      }

      if (_assignProcessToJobObject(job, processHandle) == 0) {
        warning?.call('无法把 DSH 加入作业对象（Win32 错误 ${_getLastError()}），将使用进程树终止。');
        _closeHandle(processHandle);
        _closeHandle(job);
        return null;
      }

      _closeHandle(processHandle);
      processHandle = 0;
      return JobObject._(job);
    } catch (error) {
      warning?.call('创建作业对象时出错：$error，将使用进程树终止。');
      if (processHandle != 0) {
        _closeHandle(processHandle);
      }
      if (job != 0) {
        _closeHandle(job);
      }
      return null;
    }
  }

  void terminate() {
    if (_handle != 0) {
      _terminateJobObject(_handle, 1);
    }
  }

  void dispose() {
    final int handle = _handle;
    _handle = 0;
    if (handle != 0) {
      _closeHandle(handle);
    }
  }
}
