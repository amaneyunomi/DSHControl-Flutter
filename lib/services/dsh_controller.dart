import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/dsh_config.dart';
import 'job_object.dart';
import 'launch_plan.dart';

enum DshState { stopped, starting, running, stopping, restarting, external }

enum LogLevel { app, success, warning, error, output, errorOutput }

class DshLogEntry {
  DshLogEntry(this.level, this.message) : time = DateTime.now();

  final DateTime time;
  final LogLevel level;
  final String message;
}

class _CancelToken {
  bool cancelled = false;
}

/// Serialises start/stop/restart so they never interleave.
class _Mutex {
  Future<void> _last = Future<void>.value();

  Future<T> run<T>(Future<T> Function() action) {
    final Completer<T> completer = Completer<T>();
    final Future<void> previous = _last;
    _last = previous.then((_) async {
      try {
        completer.complete(await action());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }
}

/// Owns the DSH child process: hidden start, output capture, graceful tree
/// termination, restart and detection of an independently started DSH on the
/// configured URL.
class DshController {
  DshController(this._config)
      : _http = HttpClient()..connectionTimeout = const Duration(seconds: 1);

  static final RegExp _ansiRegex = RegExp(
      r'\x1B(?:\[[0-?]*[ -/]*[@-~]|\][^\x07]*(?:\x07|\x1B\\))');
  static final RegExp _webUrlRegex = RegExp(r'dsh web:\s*(https?://\S+)');

  DshConfig _config;
  final HttpClient _http;
  final _Mutex _gate = _Mutex();
  final StreamController<DshState> _stateController =
      StreamController<DshState>.broadcast();
  final StreamController<DshLogEntry> _logController =
      StreamController<DshLogEntry>.broadcast();

  _Session? _session;
  String? _activeUrl;
  DshState _state = DshState.stopped;
  Timer? _monitorTimer;
  bool _monitoring = false;
  bool _disposed = false;

  DshConfig get config => _config;

  DshState get state => _state;

  int? get currentProcessId => _session?.process.pid;

  /// The tokenized Web UI URL printed by DSH for the current managed process.
  String? get activeUrl => _activeUrl;

  Stream<DshState> get stateChanges => _stateController.stream;

  Stream<DshLogEntry> get logs => _logController.stream;

  void replaceConfig(DshConfig config) => _config = config;

  void startMonitoring() {
    if (_disposed || _monitoring) {
      return;
    }
    _monitoring = true;
    // Give the UI time to attach its handlers before the first probe.
    _monitorTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_disposed) {
        return;
      }
      final DshState state = _state;
      if (state != DshState.stopped && state != DshState.external) {
        return;
      }
      final bool reachable = await _isUrlReachable(_config.dshUrl);
      if (_disposed || _session != null) {
        return;
      }
      if (_state == DshState.stopped && reachable) {
        _state = DshState.external;
        _log(LogLevel.warning,
            '检测到 DSH 已在 ${_config.dshUrl} 运行（不是由本程序启动），本程序不会接管它。');
        _raiseState(DshState.external);
      } else if (_state == DshState.external && !reachable) {
        _state = DshState.stopped;
        _log(LogLevel.app, '外部启动的 DSH 已停止。');
        _raiseState(DshState.stopped);
      }
    });
  }

  Future<void> start() => _gate.run(() async {
        if (_disposed || _state != DshState.stopped) {
          return;
        }

        // Do not launch a second server when an independently started DSH owns the URL.
        if (await _isUrlReachable(_config.dshUrl)) {
          if (_state == DshState.stopped) {
            _state = DshState.external;
            _log(LogLevel.warning,
                '检测到 ${_config.dshUrl} 已有 DSH 在运行（不是由本程序启动），本程序不会接管它。请先关闭该 DSH。');
            _raiseState(DshState.external);
          }
          return;
        }

        await _startCore(fromRestart: false);
      });

  Future<void> stop() => _gate.run(() async {
        if (_disposed) {
          return;
        }
        final _Session? session = _session;
        if (session == null) {
          // Never terminate an independently started DSH; just refresh idle state.
          if (_state != DshState.external) {
            _setState(DshState.stopped);
          }
          return;
        }
        await _stopCore(restarting: false);
      });

  Future<void> restart() => _gate.run(() async {
        if (_disposed) {
          return;
        }
        final DshState state = _state;
        if (state == DshState.external) {
          _log(LogLevel.warning, '当前运行的是外部启动的 DSH，无法由本程序重启。请先关闭它。');
          return;
        }
        if (state == DshState.stopped) {
          await _startCore(fromRestart: false);
          return;
        }
        if (state == DshState.stopping || state == DshState.restarting) {
          return;
        }
        await _stopCore(restarting: true);
        await _startCore(fromRestart: true);
      });

  Future<void> _startCore({required bool fromRestart}) async {
    if (fromRestart) {
      if (_state != DshState.restarting) {
        return;
      }
    } else if (_state != DshState.stopped) {
      return;
    }
    _state = DshState.starting;
    _activeUrl = null;
    _raiseState(DshState.starting);
    _log(LogLevel.app, fromRestart ? '正在重新启动 DSH...' : '正在启动 DSH...');

    LaunchPlan plan;
    try {
      plan = LaunchPlan.resolve(_config);
    } catch (error) {
      _log(LogLevel.error, '无法启动 DSH：$error');
      _setState(DshState.stopped);
      return;
    }

    Process process;
    try {
      final Map<String, String>? environment =
          _config.dshHome.trim().isEmpty ? null : <String, String>{'DSH_HOME': _config.dshHome};
      process = await Process.start(
        plan.fileName,
        plan.processArguments,
        workingDirectory: plan.workingDirectory,
        environment: environment,
        includeParentEnvironment: true,
        runInShell: false,
      );
    } catch (error) {
      _log(LogLevel.error, '启动 DSH 进程失败：$error');
      _setState(DshState.stopped);
      plan.dispose();
      return;
    }

    final JobObject? job = JobObject.tryCreateFor(
      process.pid,
      (String message) => _log(LogLevel.warning, message),
    );
    final _Session session = _Session(process, job, plan);

    if (_disposed || _state != DshState.starting) {
      session.dispose();
      return;
    }
    _session = session;

    _log(LogLevel.success, 'DSH 进程已启动（PID ${process.pid}）。');
    _log(LogLevel.app, '启动命令：${plan.displayCommand}');
    _log(LogLevel.app, '工作目录：${plan.workingDirectory}');

    session.stdoutSubscription = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((String line) => _handleOutput(line, isError: false, session: session));
    session.stderrSubscription = process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((String line) => _handleOutput(line, isError: true, session: session));

    unawaited(process.exitCode.then((int code) => _handleProcessExited(session, code)));

    unawaited(_waitForReady(session));
  }

  Future<void> _stopCore({required bool restarting}) async {
    final _Session? session = _session;
    _session = null;
    _activeUrl = null;
    final DshState workingState =
        restarting ? DshState.restarting : DshState.stopping;
    _state = workingState;
    _raiseState(workingState);

    if (session == null) {
      if (!restarting) {
        _setState(DshState.stopped);
      }
      return;
    }

    session.readiness.cancelled = true;
    _log(LogLevel.app, restarting ? '正在重启 DSH...' : '正在关闭 DSH...');

    try {
      bool terminatedWithJob = false;
      if (session.job != null) {
        session.job!.terminate();
        terminatedWithJob = true;
      }

      if (!terminatedWithJob) {
        await _killProcessTree(session.process.pid);
      }

      bool exited = await _waitForExit(session.process, const Duration(seconds: 8));

      if (!exited) {
        _log(LogLevel.warning, '等待 DSH 退出超时，正在强制终止进程树...');
        try {
          session.job?.terminate();
          await _killProcessTree(session.process.pid);
        } catch (_) {
          // Best effort.
        }
        if (!await _waitForExit(session.process, const Duration(seconds: 3))) {
          _log(LogLevel.warning, 'DSH 进程未能在限定时间内退出。');
        }
      }
    } catch (error) {
      _log(LogLevel.warning, '关闭 DSH 时出现问题：$error');
    } finally {
      session.dispose();
    }

    _log(LogLevel.success, restarting ? 'DSH 已停止，准备重新启动。' : 'DSH 已关闭。');
    if (!restarting) {
      _setState(DshState.stopped);
    }
  }

  void _handleProcessExited(_Session session, int exitCode) {
    if (!identical(_session, session)) {
      // _stopCore already removed this session and will report the stop.
      return;
    }
    _session = null;
    _activeUrl = null;
    _state = DshState.stopped;

    session.readiness.cancelled = true;
    _log(exitCode == 0 ? LogLevel.warning : LogLevel.error,
        'DSH 进程已退出（退出码 $exitCode）。');
    session.dispose();
    _raiseState(DshState.stopped);
  }

  Future<void> _waitForReady(_Session session) async {
    final DateTime deadline =
        DateTime.now().add(const Duration(seconds: 45));

    while (!session.readiness.cancelled && DateTime.now().isBefore(deadline)) {
      if (!identical(_session, session)) {
        return;
      }
      final String url = _activeUrl ?? _config.dshUrl;
      if (await _isUrlReachable(url)) {
        if (identical(_session, session) && _state == DshState.starting) {
          _state = DshState.running;
          _log(LogLevel.success, 'DSH Web 服务已就绪：$url');
          _raiseState(DshState.running);
        }
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }

    if (session.readiness.cancelled) {
      return;
    }

    if (identical(_session, session) && _state == DshState.starting) {
      _state = DshState.running;
      _log(LogLevel.warning,
          'DSH 进程仍在运行，但 45 秒内未能确认 ${_config.dshUrl} 已就绪。请查看上方日志。');
      _raiseState(DshState.running);
    }
  }

  Future<bool> _isUrlReachable(String url) async {
    HttpClientRequest? request;
    try {
      request = await _http.getUrl(Uri.parse(url));
      final HttpClientResponse response = await request.close();
      await response.drain<void>();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _handleOutput(
    String line, {
    required bool isError,
    required _Session session,
  }) {
    final String cleaned = line.replaceAll(_ansiRegex, '').trimRight();
    if (cleaned.isEmpty) {
      return;
    }
    final RegExpMatch? match = _webUrlRegex.firstMatch(cleaned);
    if (match != null && identical(_session, session)) {
      _activeUrl = match.group(1);
    }
    _log(isError ? LogLevel.errorOutput : LogLevel.output, cleaned);
  }

  void _log(LogLevel level, String message) {
    if (_logController.isClosed) {
      return;
    }
    _logController.add(DshLogEntry(level, message));
  }

  void _setState(DshState state) {
    if (_state == state) {
      return;
    }
    _state = state;
    _raiseState(state);
  }

  void _raiseState(DshState state) {
    if (_stateController.isClosed) {
      return;
    }
    _stateController.add(state);
  }

  static Future<bool> _waitForExit(Process process, Duration timeout) async {
    try {
      await process.exitCode.timeout(timeout);
      return true;
    } on TimeoutException {
      return false;
    } catch (_) {
      return true;
    }
  }

  static Future<void> _killProcessTree(int pid) async {
    try {
      await Process.run('taskkill', <String>['/PID', '$pid', '/T', '/F'],
          runInShell: false);
    } catch (_) {
      // Best effort.
    }
  }

  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _monitorTimer?.cancel();
    _monitorTimer = null;

    final _Session? session = _session;
    _session = null;
    _activeUrl = null;
    if (session != null) {
      session.readiness.cancelled = true;
      try {
        session.job?.terminate();
        unawaited(_killProcessTree(session.process.pid));
      } catch (_) {
        // Best effort.
      }
      session.dispose();
    }

    _http.close(force: true);
    unawaited(_stateController.close());
    unawaited(_logController.close());
  }
}

class _Session {
  _Session(this.process, this.job, this.plan);

  final Process process;
  final JobObject? job;
  final LaunchPlan plan;
  final _CancelToken readiness = _CancelToken();
  StreamSubscription<String>? stdoutSubscription;
  StreamSubscription<String>? stderrSubscription;

  void dispose() {
    readiness.cancelled = true;
    unawaited(stdoutSubscription?.cancel() ?? Future<void>.value());
    unawaited(stderrSubscription?.cancel() ?? Future<void>.value());
    job?.dispose();
    plan.dispose();
    try {
      process.kill();
    } catch (_) {
      // Already exited.
    }
  }
}
