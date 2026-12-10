import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 逐字歌词问题的运行时诊断日志。
///
/// 排查结束后把 [enabled] 改为 false 或删除本文件即可。日志为 NDJSON，
/// 写到应用文档目录的 `melo-diag/` 下；启动时会通过 `debugPrint` 打印路径。
class LyricsDiagnostics {
  LyricsDiagnostics._();

  /// 排查开关。
  static const enabled = false;

  /// 高频逐帧日志（clock.tick / sweep.tick / motion.tick）。
  ///
  /// 默认关闭：这些日志本身会造成掉帧，掩盖真正的问题。
  /// 需要逐帧定位时再临时打开。
  static const verbose = false;

  static const _flushInterval = Duration(milliseconds: 400);
  static const _maxBytes = 32 * 1024 * 1024;

  static final _buffer = StringBuffer();
  static final _clock = Stopwatch()..start();
  static final _lastLogUs = <String, int>{};

  static IOSink? _sink;
  static File? _file;
  static Timer? _flushTimer;
  static var _started = false;
  static var _bytes = 0;
  static var _dropped = 0;

  static bool get active => enabled && _started && _sink != null;

  /// 开始一个诊断会话。应用启动时调用一次即可。
  static Future<void> start({String tag = 'melo'}) async {
    if (!enabled || _started) {
      return;
    }
    _started = true;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final folder = Directory('${dir.path}/melo-diag');
      await folder.create(recursive: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');
      final file = File('${folder.path}/$tag-$stamp.ndjson');
      _file = file;
      _sink = file.openWrite(mode: FileMode.writeOnly);
      _flushTimer = Timer.periodic(_flushInterval, (_) => _flush());
      _writeLine('# started ${DateTime.now().toIso8601String()}');
      _writeLine('# path ${file.path}');
      debugPrint('[LyricsDiag] $tag -> ${file.path}');
    } catch (error, stack) {
      debugPrint('[LyricsDiag] start failed: $error\n$stack');
    }
  }

  /// 写一条普通日志；高频路径建议先配合 [throttle] 使用。
  static void log(String event, [Map<String, Object?>? data]) {
    if (!active) {
      return;
    }
    final now = DateTime.now();
    final map = <String, Object?>{
      't': now.toIso8601String(),
      'us': _clock.elapsedMicroseconds,
      'e': event,
      ...?data,
    };
    _writeLine(jsonEncode(map));
  }

  /// 关键事件：同时写文件和 logcat，方便实时对照。
  static void key(String event, [Map<String, Object?>? data]) {
    if (!active) {
      return;
    }
    log(event, data);
    debugPrint('[LyricsDiag] $event ${data ?? ''}');
  }

  /// 高频跟踪日志：只在 [verbose] 模式写，避免诊断本身造成掉帧。
  static void trace(String event, [Map<String, Object?>? data]) {
    if (verbose) {
      log(event, data);
    }
  }

  /// 按事件名限频；[intervalUs] 默认约 33ms（30Hz）。
  static bool throttle(String key, {int intervalUs = 33000}) {
    if (!active || !verbose) {
      return false;
    }
    final now = _clock.elapsedMicroseconds;
    final last = _lastLogUs[key] ?? -1;
    if (now - last < intervalUs) {
      return false;
    }
    _lastLogUs[key] = now;
    return true;
  }

  static void _writeLine(String line) {
    final sink = _sink;
    if (sink == null) {
      return;
    }
    if (_bytes > _maxBytes) {
      _dropped++;
      return;
    }
    _bytes += line.length + 1;
    _buffer.writeln(line);
    if (_buffer.length > 64 * 1024) {
      _flush();
    }
  }

  static void _flush() {
    final sink = _sink;
    if (sink == null || _buffer.isEmpty) {
      return;
    }
    sink.write(_buffer.toString());
    _buffer.clear();
  }

  /// 结束会话并落盘。
  static Future<void> stop() async {
    if (!enabled) {
      return;
    }
    _flushTimer?.cancel();
    _flushTimer = null;
    _flush();
    final sink = _sink;
    _sink = null;
    if (sink != null) {
      await sink.flush();
      await sink.close();
    }
    if (_dropped > 0) {
      debugPrint('[LyricsDiag] dropped $_dropped entries');
    }
    debugPrint('[LyricsDiag] stopped: ${_file?.path}');
  }
}
