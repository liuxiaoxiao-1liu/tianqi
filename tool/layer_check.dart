#!/usr/bin/env dart
/// E-08 依赖层次检测（架构即代码）。
///
/// 把「分层只能向下依赖」从口头约定变成可执行检查：
/// ```
/// layerOf(path) = { core:0, domain:1, data:2, state:3, ui:4 }
/// 对每条 import/export 边 (u → v)，u、v 均为内部文件：
///   layer(v) > layer(u) → violation("upward_dependency")
///   layer(u) == 1 && layer(v) >= 2 → violation("domain_impure")
/// 禁模式（正则）：
///   domain/** 出现 "DateTime.now(" 或 "Random("       → violation("non_injected_time")
///   ui/**     出现 "HttpClient" / "shared_preferences" → violation("ui_touches_io")
/// ```
/// 复杂度 O(V+E)；有任一 violation → 退出码 1。
///
/// 用法：
///   dart run tool/layer_check.dart            # 检查 lib/
///   dart run tool/layer_check.dart --self-test # 跑 3 个违规夹具 + 1 个合法夹具
library;

import 'dart:io';

/// 层号（-1 表示非内部文件/脚本）。
int layerOf(String path) {
  final p = path.replaceAll('\\', '/');
  final idx = p.indexOf('lib/');
  if (idx < 0) return -1;
  final rel = p.substring(idx + 4);
  for (final entry in {
    'core': 0,
    'domain': 1,
    'data': 2,
    'state': 3,
    'ui': 4,
  }.entries) {
    if (rel == entry.key || rel.startsWith('${entry.key}/')) return entry.value;
  }
  return -1;
}

String layerName(int layer) =>
    const ['core', 'domain', 'data', 'state', 'ui', '?', '?', '?'][layer < 0 ? 5 : layer];

/// 一条违规。
class Violation {
  const Violation({required this.file, required this.line, required this.kind, required this.detail});

  final String file;
  final int line;
  final String kind;
  final String detail;

  @override
  String toString() => '$file:$line  $kind  $detail';
}

/// 纯函数：输入 `文件路径 → 文件内容`，输出违规列表。
List<Violation> checkSources(Map<String, String> files) {
  final violations = <Violation>[];
  final internalPaths = files.keys.where((p) => layerOf(p) >= 0).toSet();

  final importPattern = RegExp(r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''');

  for (final entry in files.entries) {
    final file = entry.key;
    final layer = layerOf(file);
    if (layer < 0) continue;
    final lines = entry.value.split('\n');

    for (var i = 0; i < lines.length; i++) {
      final match = importPattern.firstMatch(lines[i]);
      if (match == null) continue;
      final target = match.group(1)!;

      // 只跟踪内部文件（相对路径或 package:tianqi/）。
      String? resolved;
      if (target.startsWith('package:tianqi/')) {
        resolved = 'lib/${target.substring('package:tianqi/'.length)}';
      } else if (!target.startsWith('package:') && !target.startsWith('dart:')) {
        resolved = _resolve(file, target);
      }
      if (resolved == null) continue;

      final vLayer = layerOf(resolved);
      if (vLayer < 0) continue;
      if (!internalPaths.contains(resolved)) continue;

      if (vLayer > layer) {
        violations.add(Violation(
          file: file,
          line: i + 1,
          kind: 'upward_dependency',
          detail: '${layerName(layer)} → ${layerName(vLayer)} ($target)',
        ));
      }
      if (layer == 1 && vLayer >= 2) {
        violations.add(Violation(
          file: file,
          line: i + 1,
          kind: 'domain_impure',
          detail: 'domain 依赖了 ${layerName(vLayer)} ($target)',
        ));
      }
    }

    // 禁模式扫描
    final isDomain = file.replaceAll('\\', '/').contains('/lib/domain/') ||
        file.replaceAll('\\', '/').startsWith('lib/domain/');
    final isUi = file.replaceAll('\\', '/').contains('/lib/ui/') ||
        file.replaceAll('\\', '/').startsWith('lib/ui/');

    if (isDomain) {
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (line.contains('DateTime.now(') || RegExp(r'(^|[^\w.])Random\(').hasMatch(line)) {
          violations.add(Violation(
            file: file,
            line: i + 1,
            kind: 'non_injected_time',
            detail: 'domain 内直接使用系统时钟/随机数（应通过 Clock/RandomProvider 注入）',
          ));
        }
      }
    }

    if (isUi) {
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (line.contains('HttpClient') || line.contains('shared_preferences')) {
          violations.add(Violation(
            file: file,
            line: i + 1,
            kind: 'ui_touches_io',
            detail: 'ui 不得直连 IO/缓存实现',
          ));
        }
      }
    }
  }

  return violations;
}

String? _resolve(String fromFile, String relativeTarget) {
  final fromDir = fromFile.substring(0, fromFile.lastIndexOf('/'));
  final segments = <String>[...fromDir.split('/'), ...relativeTarget.split('/')];
  final out = <String>[];
  for (final s in segments) {
    if (s.isEmpty || s == '.') continue;
    if (s == '..') {
      if (out.isNotEmpty) out.removeLast();
      continue;
    }
    out.add(s);
  }
  return out.join('/');
}

/// 递归读取 lib/ 下所有 .dart（跳过生成代码）。
Map<String, String> loadLibSources(String root) {
  final dir = Directory('$root/lib');
  final files = <String, String>{};
  if (!dir.existsSync()) return files;
  for (final entity in dir.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    final p = entity.path.replaceAll('\\', '/');
    if (p.endsWith('.g.dart') || p.endsWith('.freezed.dart')) continue;
    final relative = p.startsWith('$root/') ? p.substring(root.length + 1) : p;
    files[relative] = entity.readAsStringSync();
  }
  return files;
}

int main(List<String> args) {
  if (args.contains('--self-test')) {
    return _selfTest();
  }
  final files = loadLibSources(Directory.current.path);
  final violations = checkSources(files);
  stdout.writeln('E-08 依赖层次检测：扫描 ${files.length} 个文件（lib/**/*.dart）');
  if (violations.isEmpty) {
    stdout.writeln('通过：没有违规边。');
    return 0;
  }
  for (final v in violations) {
    stdout.writeln('违规 $v');
  }
  stderr.writeln('失败：${violations.length} 条违规。');
  return 1;
}

/// 三个违规夹具 + 一个合法夹具（E-08 单测点要求）。
int _selfTest() {
  var failed = 0;

  void expectViolation(String name, Map<String, String> files, String expectedKind) {
    final result = checkSources(files);
    final hit = result.any((v) => v.kind == expectedKind);
    if (hit) {
      stdout.writeln('✓ $name');
    } else {
      stderr.writeln('✗ $name（期望 $expectedKind，实际 ${result.map((v) => v.kind).toList()}）');
      failed++;
    }
  }

  void expectClean(String name, Map<String, String> files) {
    final result = checkSources(files);
    if (result.isEmpty) {
      stdout.writeln('✓ $name');
    } else {
      stderr.writeln('✗ $name（误报：$result）');
      failed++;
    }
  }

  // 夹具 1：domain 依赖 data（向上依赖 + domain_impure）
  expectViolation(
    '夹具 1：domain import data',
    {
      'lib/domain/a.dart': "import '../data/b.dart';\nvoid f() {}\n",
      'lib/data/b.dart': 'class B {}\n',
    },
    'upward_dependency',
  );

  // 夹具 2：domain 调 DateTime.now()
  expectViolation(
    '夹具 2：domain 调 DateTime.now',
    {
      'lib/domain/a.dart': 'int f() => DateTime.now().millisecondsSinceEpoch;\n',
    },
    'non_injected_time',
  );

  // 夹具 3：ui 直连 HttpClient / shared_preferences
  expectViolation(
    '夹具 3：ui 直连 HttpClient',
    {
      'lib/ui/a.dart': "import 'dart:io';\nfinal c = HttpClient();\n",
    },
    'ui_touches_io',
  );

  // 夹具 4：合法同层 + 向下依赖不得误报
  expectClean(
    '夹具 4：合法依赖（core ← domain ← data ← ui）',
    {
      'lib/core/c.dart': 'class C {}\n',
      'lib/domain/d.dart': "import '../core/c.dart';\nclass D {}\n",
      'lib/data/e.dart': "import '../domain/d.dart';\nclass E {}\n",
      'lib/ui/f.dart': "import '../domain/d.dart';\nclass F {}\n",
    },
  );

  // 夹具 5：export/part 同样算边
  expectViolation(
    '夹具 5：export 语句也计边',
    {
      'lib/domain/a.dart': "export '../data/b.dart';\n",
      'lib/data/b.dart': 'class B {}\n',
    },
    'upward_dependency',
  );

  stdout.writeln(failed == 0 ? 'E-08 自测：全部通过。' : 'E-08 自测：$failed 项失败。');
  return failed == 0 ? 0 : 1;
}
