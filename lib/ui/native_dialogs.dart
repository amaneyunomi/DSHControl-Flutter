import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

/// `BIF_*` flags for `SHBrowseForFolder`; package:win32 does not export them.
const int _bifReturnOnlyFsDirs = 0x00000001;
const int _bifNewDialogStyle = 0x00000040;

/// `BFFM_INITIALIZED` and `BFFM_SETSELECTION` (`WM_USER + 102`).
const int _bffmInitialized = 1;
const int _bffmSetSelection = 0x0402;

const int _fileBufferChars = 2048;
const int _pathBufferChars = 520;

/// Title of the main window. `window_manager` does not expose the native
/// window handle, so the dialogs look the window up by its title to own
/// themselves, which is what `MessageBox.Show(this, ...)` did in WinForms.
const String _mainWindowTitle = 'DSH 控制器';

enum NativeMessageBoxButtons { ok, okCancel, yesNo }

enum NativeMessageBoxIcon { none, error, question, warning, information }

enum NativeMessageBoxResult { ok, cancel, yes, no }

/// Native Win32 dialogs, used instead of a file-picker package:
/// `GetSaveFileNameW`, `GetOpenFileNameW`, `SHBrowseForFolder` and
/// `MessageBoxW`, which is exactly what the WinForms dialogs used.
class NativeDialogs {
  const NativeDialogs._();

  /// The main window when it exists, `HWND(nullptr)` otherwise.
  static HWND _ownerWindow() {
    final Pointer<Utf16> title = _mainWindowTitle.toNativeUtf16();
    try {
      return FindWindow(null, PCWSTR(title)).value;
    } finally {
      calloc.free(title);
    }
  }

  /// Port of the `SaveFileDialog` used by "导出配置…".
  /// [filter] uses the WinForms `a|b|c|d` syntax.
  static String? saveFile({
    required String title,
    required String filter,
    required String defaultFileName,
    String? initialDirectory,
    String? defaultExtension,
  }) {
    final Pointer<OPENFILENAME> ofn = calloc<OPENFILENAME>();
    final Pointer<Utf16> fileBuffer = calloc<Uint16>(
      _fileBufferChars,
    ).cast<Utf16>();
    final Pointer<Utf16> filterBuffer = _nativeFilter(filter).toNativeUtf16();
    final Pointer<Utf16> titleBuffer = title.toNativeUtf16();
    Pointer<Utf16>? directoryBuffer;
    Pointer<Utf16>? extensionBuffer;
    try {
      PWSTR(fileBuffer).setString(defaultFileName);
      ofn.ref
        ..lStructSize = sizeOf<OPENFILENAME>()
        ..hwndOwner = _ownerWindow()
        ..lpstrFilter = PWSTR(filterBuffer)
        ..nFilterIndex = 1
        ..lpstrFile = PWSTR(fileBuffer)
        ..nMaxFile = _fileBufferChars
        ..lpstrTitle = PWSTR(titleBuffer)
        ..Flags = OFN_OVERWRITEPROMPT |
            OFN_PATHMUSTEXIST |
            OFN_EXPLORER |
            OFN_NOCHANGEDIR;
      if (initialDirectory != null && initialDirectory.isNotEmpty) {
        directoryBuffer = initialDirectory.toNativeUtf16();
        ofn.ref.lpstrInitialDir = PWSTR(directoryBuffer);
      }
      if (defaultExtension != null && defaultExtension.isNotEmpty) {
        extensionBuffer = defaultExtension.toNativeUtf16();
        ofn.ref.lpstrDefExt = PWSTR(extensionBuffer);
      }

      if (!GetSaveFileName(ofn)) {
        return null;
      }
      final String path = PWSTR(fileBuffer).toDartString();
      return path.isEmpty ? null : path;
    } finally {
      calloc
        ..free(ofn)
        ..free(fileBuffer)
        ..free(filterBuffer)
        ..free(titleBuffer);
      if (directoryBuffer != null) {
        calloc.free(directoryBuffer);
      }
      if (extensionBuffer != null) {
        calloc.free(extensionBuffer);
      }
    }
  }

  /// Port of the `OpenFileDialog` used by "导入配置…".
  static String? openFile({
    required String title,
    required String filter,
    String? initialDirectory,
  }) {
    final Pointer<OPENFILENAME> ofn = calloc<OPENFILENAME>();
    final Pointer<Utf16> fileBuffer = calloc<Uint16>(
      _fileBufferChars,
    ).cast<Utf16>();
    final Pointer<Utf16> filterBuffer = _nativeFilter(filter).toNativeUtf16();
    final Pointer<Utf16> titleBuffer = title.toNativeUtf16();
    Pointer<Utf16>? directoryBuffer;
    try {
      ofn.ref
        ..lStructSize = sizeOf<OPENFILENAME>()
        ..hwndOwner = _ownerWindow()
        ..lpstrFilter = PWSTR(filterBuffer)
        ..nFilterIndex = 1
        ..lpstrFile = PWSTR(fileBuffer)
        ..nMaxFile = _fileBufferChars
        ..lpstrTitle = PWSTR(titleBuffer)
        ..Flags = OFN_FILEMUSTEXIST |
            OFN_PATHMUSTEXIST |
            OFN_EXPLORER |
            OFN_NOCHANGEDIR;
      if (initialDirectory != null && initialDirectory.isNotEmpty) {
        directoryBuffer = initialDirectory.toNativeUtf16();
        ofn.ref.lpstrInitialDir = PWSTR(directoryBuffer);
      }

      if (!GetOpenFileName(ofn)) {
        return null;
      }
      final String path = PWSTR(fileBuffer).toDartString();
      return path.isEmpty ? null : path;
    } finally {
      calloc
        ..free(ofn)
        ..free(fileBuffer)
        ..free(filterBuffer)
        ..free(titleBuffer);
      if (directoryBuffer != null) {
        calloc.free(directoryBuffer);
      }
    }
  }

  /// Port of the `FolderBrowserDialog` used by "更改工作目录…".
  static String? pickFolder({
    required String description,
    String? initialDirectory,
  }) {
    final Pointer<BROWSEINFO> info = calloc<BROWSEINFO>();
    final Pointer<Utf16> titleBuffer = description.toNativeUtf16();
    final Pointer<Utf16> displayBuffer = calloc<Uint16>(
      _pathBufferChars,
    ).cast<Utf16>();
    Pointer<Utf16>? initialBuffer;
    NativeCallable<BFFCALLBACK>? callback;
    Pointer<ITEMIDLIST> pidl = nullptr;
    try {
      info.ref
        ..hwndOwner = _ownerWindow()
        ..pidlRoot = nullptr
        ..pszDisplayName = PWSTR(displayBuffer)
        ..lpszTitle = PWSTR(titleBuffer)
        ..ulFlags = _bifReturnOnlyFsDirs | _bifNewDialogStyle
        ..lpfn = nullptr
        ..lParam = LPARAM(0)
        ..iImage = 0;

      if (initialDirectory != null && initialDirectory.isNotEmpty) {
        initialBuffer = initialDirectory.toNativeUtf16();
        final Pointer<Utf16> selection = initialBuffer;
        try {
          // SHBrowseForFolder runs a nested message loop on this thread, so the
          // callback is always invoked on the isolate that created it.
          callback = NativeCallable<BFFCALLBACK>.isolateLocal(
            (Pointer hwnd, int message, int lParam, int lpData) {
              if (message == _bffmInitialized) {
                SendMessage(
                  HWND(hwnd),
                  _bffmSetSelection,
                  WPARAM(1),
                  LPARAM(selection.address),
                );
              }
              return 0;
            },
            exceptionalReturn: 0,
          );
          info.ref.lpfn = callback.nativeFunction;
        } on Object {
          // Without the callback the dialog simply opens at the root.
          callback = null;
        }
      }

      pidl = SHBrowseForFolder(info);
      if (pidl.address == 0) {
        return null;
      }
      final Pointer<Utf16> pathBuffer = calloc<Uint16>(
        _pathBufferChars,
      ).cast<Utf16>();
      try {
        if (!SHGetPathFromIDList(pidl, PWSTR(pathBuffer))) {
          return null;
        }
        final String path = PWSTR(pathBuffer).toDartString();
        return path.isEmpty ? null : path;
      } finally {
        calloc.free(pathBuffer);
      }
    } finally {
      if (pidl.address != 0) {
        CoTaskMemFree(pidl);
      }
      callback?.close();
      calloc
        ..free(info)
        ..free(titleBuffer)
        ..free(displayBuffer);
      if (initialBuffer != null) {
        calloc.free(initialBuffer);
      }
    }
  }

  /// Port of `MessageBox.Show`.
  static NativeMessageBoxResult showMessageBox({
    required String text,
    required String caption,
    NativeMessageBoxButtons buttons = NativeMessageBoxButtons.ok,
    NativeMessageBoxIcon icon = NativeMessageBoxIcon.none,
  }) {
    final MESSAGEBOX_STYLE style = switch (buttons) {
      NativeMessageBoxButtons.ok => MB_OK,
      NativeMessageBoxButtons.okCancel => MB_OKCANCEL,
      NativeMessageBoxButtons.yesNo => MB_YESNO,
    } |
        switch (icon) {
          NativeMessageBoxIcon.none => MESSAGEBOX_STYLE(0),
          NativeMessageBoxIcon.error => MB_ICONERROR,
          NativeMessageBoxIcon.question => MB_ICONQUESTION,
          NativeMessageBoxIcon.warning => MB_ICONWARNING,
          NativeMessageBoxIcon.information => MB_ICONINFORMATION,
        };

    final Pointer<Utf16> textBuffer = text.toNativeUtf16();
    final Pointer<Utf16> captionBuffer = caption.toNativeUtf16();
    try {
      final Win32Result<MESSAGEBOX_RESULT> result = MessageBox(
        _ownerWindow(),
        PCWSTR(textBuffer),
        PCWSTR(captionBuffer),
        style,
      );
      if (result.value == IDOK) {
        return NativeMessageBoxResult.ok;
      }
      if (result.value == IDYES) {
        return NativeMessageBoxResult.yes;
      }
      if (result.value == IDNO) {
        return NativeMessageBoxResult.no;
      }
      return NativeMessageBoxResult.cancel;
    } finally {
      calloc
        ..free(textBuffer)
        ..free(captionBuffer);
    }
  }

  /// Opens [target] with the shell (URL, folder or document).
  static bool open(String target, {String? parameters}) {
    return _shellExecute('open', target, parameters);
  }

  /// `explorer.exe /select,"<path>"` — shows the file in its folder.
  static bool revealInExplorer(String path) {
    return _shellExecute('open', 'explorer.exe', '/select,"$path"');
  }

  static bool _shellExecute(String verb, String file, String? parameters) {
    final Pointer<Utf16> verbBuffer = verb.toNativeUtf16();
    final Pointer<Utf16> fileBuffer = file.toNativeUtf16();
    final Pointer<Utf16>? parameterBuffer = parameters?.toNativeUtf16();
    try {
      final HINSTANCE result = ShellExecute(
        HWND(nullptr),
        PCWSTR(verbBuffer),
        PCWSTR(fileBuffer),
        parameterBuffer == null ? null : PCWSTR(parameterBuffer),
        null,
        SW_SHOWNORMAL,
      );
      // ShellExecute reports errors as an HINSTANCE below 32.
      return result.address > 32;
    } finally {
      calloc
        ..free(verbBuffer)
        ..free(fileBuffer);
      if (parameterBuffer != null) {
        calloc.free(parameterBuffer);
      }
    }
  }

  /// Converts `a|b|c|d` (WinForms) into the NUL separated form Win32 wants.
  static String _nativeFilter(String winFormsFilter) {
    return '${winFormsFilter.split('|').join('\u0000')}\u0000\u0000';
  }
}
