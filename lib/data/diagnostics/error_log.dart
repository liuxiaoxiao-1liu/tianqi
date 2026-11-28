import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/clock.dart';
import '../cache/key_value_store.dart';

/// 本机错误记录（1.5.0）。
///
/// 背景：此前 `lib/` 里没有 `FlutterError.onError`、没有 `runZonedGuarded`、
/// 也没有 `PlatformDispatcher.onError`——线上出现的白屏、某块内容不渲染、
/// 后台 isolate 静默失败，用户报上来时**一点线索都没有**。
///
/// 做法参考 Flutter 官方《Handling errors》与社区通行方案，但**不接第三方
/// 崩溃平台**（项目定位是「无遥测」）：
/// - 三层捕获（框架异常 / 异步未捕获 / 引擎异常）只做一件事——写进本机环形缓冲；
/// - 缓冲上限 [kMaxErrorRecords] 条，超出丢最旧的，永不无限增长；
/// - 只存「错误类型 + 首行信息 + 截断栈 + 时刻」，不存任何坐标、城市名、请求内容；
/// - 由用户在「关于 → 导出诊断包」时主动带出，App 不上传。
///
/// 这条链路让「崩溃不可见」变成「崩溃可追溯」，且不引入任何网络行为。
class ErrorLogStore {
  ErrorLogStore({required this.store, required this.clock});

  final KeyValueStore store;
  final Clock clock;

  static const String _key = 'diag:errorLog';

  /// 环形缓冲上限：够看清「最近发生了什么」，又不至于占满 SharedPreferences。
  static const int kMaxErrorRecords = 20;

  /// 单条栈的最大字符数：超长栈对定位没帮助，只会撑爆存储。
  static const int kMaxStackChars = 1200;

  final List<ErrorRecord> _buffer = <ErrorRecord>[];
  bool _loaded = false;

  /// 已缓存的记录（最近 [kMaxErrorRecords] 条，最旧在前）。
  List<ErrorRecord> get records => List<ErrorRecord>.unmodifiable(_buffer);

  bool get isEmpty => _buffer.isEmpty;

  /// 从本机读回历史记录。读失败当作空——诊断信息不该影响启动。
  Future<void> load() async {
    if (_loaded) return;
    try {
      final raw = await store.getString(_key);
      // 标志必须在读盘**之后**置位：否则并发调用（导出诊断包时 load 与
      // 启动期 load 撞在一起）会在读盘完成前拿到空缓冲，诊断包里显示「无记录」。
      _loaded = true;
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      _buffer
        ..clear()
        ..addAll(
          decoded
              .whereType<Map<String, dynamic>>()
              .map(ErrorRecord.fromJson)
              .whereType<ErrorRecord>(),
        );
      _trim();
    } catch (_) {
      // 脏数据：丢掉，不影响启动。
      _loaded = true;
      _buffer.clear();
    }
  }

  /// 记录一条错误。**这个方法本身绝不能抛异常**——它是错误处理的最后一环。
  Future<void> record({
    required String kind,
    required String message,
    String? stack,
  }) async {
    try {
      await load();
      _buffer.add(
        ErrorRecord(
          kind: kind,
          message: _oneLine(message),
          stack: _truncate(stack),
          at: clock.now(),
        ),
      );
      _trim();
      await store.setString(
        _key,
        jsonEncode(_buffer.map((r) => r.toJson()).toList()),
      );
    } catch (_) {
      // 存不下就算了：诊断信息优先级低于「别把 App 弄崩」。
    }
  }

  /// 清空（用户主动「清除诊断记录」时用）。
  Future<void> clear() async {
    _buffer.clear();
    try {
      await store.remove(_key);
    } catch (_) {
      // 忽略。
    }
  }

  void _trim() {
    while (_buffer.length > kMaxErrorRecords) {
      _buffer.removeAt(0);
    }
  }

  /// 只取第一行：多行消息会把诊断包撑得很乱。
  static String _oneLine(String raw) {
    final firstLine = raw.split('\n').first.trim();
    return firstLine.length > 200 ? '${firstLine.substring(0, 200)}…' : firstLine;
  }

  static String? _truncate(String? stack) {
    if (stack == null || stack.isEmpty) return null;
    return stack.length > kMaxStackChars
        ? '${stack.substring(0, kMaxStackChars)}…'
        : stack;
  }
}

/// 一条错误记录。只保存定位所需的最少信息。
class ErrorRecord {
  const ErrorRecord({
    required this.kind,
    required this.message,
    required this.at,
    this.stack,
  });

  final String kind;
  final String message;
  final int at;
  final String? stack;

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind,
    'message': message,
    'stack': stack,
    'at': at,
  };

  static ErrorRecord? fromJson(Map<String, dynamic> json) {
    // 单条脏记录只能丢掉它自己：抛出去会被 `load()` 的 catch 整锅清空，
    // 20 条历史一起没了。
    try {
      final kind = json['kind'];
      final message = json['message'];
      final at = json['at'];
      if (kind is! String || message is! String || at is! num) return null;
      final stack = json['stack'];
      return ErrorRecord(
        kind: kind,
        message: message,
        at: at.toInt(),
        stack: stack is String ? stack : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// 诊断包里的一行：`2026-11-26 20:31:02  [framework] 消息`。
  String formatLine() {
    final d = DateTime.fromMillisecondsSinceEpoch(at * 1000);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} '
        '${two(d.hour)}:${two(d.minute)}:${two(d.second)}'
        '  [$kind] $message';
  }
}

/// 把三层错误回调都接到 [ErrorLogStore]（1.5.0）。
///
/// 顺序按 Flutter 官方文档：
/// 1. `FlutterError.onError` —— build/layout/paint 等框架回调内的错误；
/// 2. `PlatformDispatcher.instance.onError` —— 不在 Flutter 回调栈上的异步错误
///    （包括未经 zone 捕获的 Future）；
/// 3. `runZonedGuarded` 在 `main()` 里包住 `runApp`，兜住最外层。
///
/// 三层都保留默认行为（`FlutterError.presentError`、debug 下打印），
/// 只是在旁边多写一份记录——**不吞错误、不改变调试体验**。
class GlobalErrorHandler {
  GlobalErrorHandler({required this.log});

  final ErrorLogStore log;

  /// 安装框架层与引擎层回调。在 `main()` 里 `runApp` 之前调用。
  void install() {
    final FlutterExceptionHandler? previous = FlutterError.onError;
    FlutterError.onError = (FlutterErrorDetails details) {
      // 先保留原行为（debug 下红屏/控制台，release 下写系统日志）。
      previous?.call(details);
      unawaited(
        log.record(
          kind: 'framework',
          message: details.exceptionAsString(),
          stack: details.stack?.toString(),
        ),
      );
    };

    PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
      unawaited(
        log.record(
          kind: 'platform',
          message: error.toString(),
          stack: stack.toString(),
        ),
      );
      // false = 继续上报给引擎（debug 下仍会打印），不吞掉。
      return false;
    };
  }

  /// 兜住异步未捕获错误（`main()` 里用 zone 包住 runApp）。
  void handleZoneError(Object error, StackTrace stack) {
    unawaited(
      log.record(
        kind: 'zone',
        message: error.toString(),
        stack: stack.toString(),
      ),
    );
    // 保留默认输出，方便真机 logcat 里仍能看到。
    if (kDebugMode) {
      debugPrint('未捕获的异步错误：$error');
      debugPrintStack(stackTrace: stack);
    }
  }
}
