// L0 core —— 零依赖：时钟、随机源、Result、单位类型、哈希。
//
// 规则（docs/01-架构与工程总览.md 的分层规则）：core 不 import 任何其他层，也不 import Flutter。
// 所有「当前时刻」与随机数必须从这里注入（R-5）。
library;

export 'clock.dart';
export 'random.dart';
export 'result.dart';
export 'sha1.dart';
export 'startup_trace.dart';
export 'units.dart';
