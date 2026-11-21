// 从应用内的隐私政策正文生成公开静态页（P0-3）。
//
// 为什么生成而不是手写：商店审核表里填的 URL，和 App 内「隐私政策」页必须是同一份文案。
// 手写两份一定漂移，所以正文只存在 lib/ui/privacy_policy.dart 一处。
//
// 用法：dart run tool/gen_privacy_site.dart [输出路径]
// 产物：tool/privacy_site/index.html（部署方法见同目录 README.md）
import 'dart:io';

import 'package:tianqi/domain/models/legal_consent.dart';
import 'package:tianqi/ui/privacy_policy.dart';

/// 联系邮箱：填上就显示；留空则回退成「应用商店页公示的联系方式」。
const String kContactEmail = '';

const String _appName = '晴岚天气';
const String _packageName = 'com.qinglan.weather';
const String _outputPath = 'tool/privacy_site/index.html';

void main(List<String> args) {
  final String contact = kContactEmail.isEmpty
      ? '应用商店（华为 / 小米 / OPPO / vivo / 应用宝）页面公示的开发者联系方式'
      : kContactEmail;
  final StringBuffer out = StringBuffer()
    ..writeln('<!doctype html>')
    ..writeln('<html lang="zh-CN">')
    ..writeln('<head>')
    ..writeln('<meta charset="utf-8">')
    ..writeln(
      '<meta name="viewport" content="width=device-width,initial-scale=1">',
    )
    ..writeln('<title>$_appName 隐私政策</title>')
    ..writeln('<meta name="robots" content="index,follow">')
    ..writeln('<style>')
    ..writeln(_css)
    ..writeln('</style>')
    ..writeln('</head>')
    ..writeln('<body>')
    ..writeln('<main>')
    ..writeln('<header>')
    ..writeln('<p class="app">$_appName</p>')
    ..writeln('<h1>隐私政策</h1>')
    ..writeln('<p class="meta">政策版本 $kPrivacyPolicyVersion'
        '　·　更新日期 $kPrivacyPolicyUpdatedAt'
        '　·　生效日期 $kPrivacyPolicyEffectiveAt</p>')
    ..writeln('</header>');

  for (final PrivacyClause clause in kPrivacyPolicy) {
    out
      ..writeln('<section>')
      ..writeln('<h2>${_escape(clause.title)}</h2>')
      ..writeln('<p>${_escape(clause.body)}</p>')
      ..writeln('</section>');
  }

  out
    ..writeln('<footer>')
    ..writeln('<p>应用名称：$_appName（Android，包名 $_packageName）</p>')
    ..writeln('<p>联系方式：${_escape(contact)}</p>')
    ..writeln('<p>本页内容与应用内「隐私政策」页一致，如有出入以应用内版本为准。</p>')
    ..writeln('</footer>')
    ..writeln('</main>')
    ..writeln('</body>')
    ..writeln('</html>');

  final File file = File(args.isEmpty ? _outputPath : args.first);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(out.toString());
  stdout.writeln('已生成 ${file.path}（${kPrivacyPolicy.length} 节）');
}

/// 只做 HTML 转义与换行保留：正文里的 1./2. 是自然换行，用 CSS 的 pre-wrap 呈现。
String _escape(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

const String _css = '''
:root{
  --bg:#fbfcfe; --surface:#ffffff; --ink:#141a22; --ink-2:#48546a;
  --line:#e3e8f0; --accent:#2f6fb4;
}
@media (prefers-color-scheme:dark){
  :root{ --bg:#0f1620; --surface:#141c27; --ink:#e9eef6; --ink-2:#9fb0c6;
          --line:#243040; --accent:#8fbcf0; }
}
*{box-sizing:border-box}
html{-webkit-text-size-adjust:100%}
body{
  margin:0; background:var(--bg); color:var(--ink);
  font:400 17px/1.85 -apple-system,BlinkMacSystemFont,"Segoe UI",system-ui,
       "PingFang SC","Hiragino Sans GB","Microsoft YaHei",sans-serif;
}
main{max-width:720px; margin:0 auto; padding:48px 20px 72px}
header{border-bottom:1px solid var(--line); padding-bottom:24px; margin-bottom:8px}
.app{margin:0 0 6px; color:var(--accent); font-size:14px; letter-spacing:.08em}
h1{margin:0 0 10px; font-size:30px; line-height:1.3; letter-spacing:-.01em}
.meta{margin:0; color:var(--ink-2); font-size:13px}
h2{margin:40px 0 10px; font-size:18px; line-height:1.5; letter-spacing:-.005em}
section p{margin:0; color:var(--ink); white-space:pre-wrap}
footer{
  margin-top:56px; padding:20px 18px; background:var(--surface);
  border:1px solid var(--line); border-radius:14px;
}
footer p{margin:0 0 6px; font-size:13px; color:var(--ink-2)}
footer p:last-child{margin-bottom:0}
''';
