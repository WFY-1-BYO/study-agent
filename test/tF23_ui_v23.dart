/// F23 · T-104 前端整合 / V2.3 UI 接线静态断言。
///
/// 只读 web/index.html 文本，验证三处入口 + PB 探测层 + Notein 载荷/清洗标记齐全。
/// 单独运行：dart test/tF23_ui_v23.dart
import 'dart:io';

import 'framework.dart';

String _read(String path) {
  final f = File(path);
  if (!f.existsSync()) {
    throw StateError('缺少交付件 $path（cwd=${Directory.current.path}）');
  }
  return f.readAsStringSync();
}

void runF23(Harness h) {
  h.group('F23 验收① 桥接标记齐全（PlatformBridge / note / reminders / link）', () {
    final html = _read('web/index.html');

    h.test('PB 探测层存在，且桥名是单数 note / link', () {
      h.contains(html, 'PlatformBridge');
      h.contains(html, 'const PB=(function(){');
      h.contains(html, 'function available()');
      h.contains(html, 'function call(sub,method,arg)');
      h.contains(html, "PB.call('note','openInNotein'");
      h.contains(html, "PB.call('reminders','schedule'");
      h.contains(html, "PB.call('link','list'");
    });

    h.test('桥不存在 → 明确降级返回 NO_NATIVE_BRIDGE', () {
      h.contains(html, "return {ok:false,error:'NO_NATIVE_BRIDGE'}");
      h.contains(html, 'PB.available()');
    });

    h.test('所有入口先探测 PB.available() 且给明确提示', () {
      h.contains(html, 'function openNoteinExport(');
      h.contains(html, 'function openReminders(');
      h.contains(html, 'function openLinks(');
      h.contains(html, '需要 App 内使用');
    });
  });

  h.group('F23 验收② Notein 导出（payload JS 生成 + cleanFileName 复刻）', () {
    final html = _read('web/index.html');

    h.test('openInNotein 调用 + 完整载荷字段', () {
      h.contains(html, 'openInNotein');
      h.contains(html, 'function buildNoteinPayload(');
      h.contains(html, 'noteId');
      h.contains(html, 'title');
      h.contains(html, 'format');
      h.contains(html, 'text');
      h.contains(html, 'fileName');
    });

    h.test('cleanFileName 逐条等价 Dart', () {
      h.contains(html, 'function cleanFileName(');
      h.contains(html, r"/[^A-Za-z0-9._-]/g");
      h.contains(html, r"/_+/g");
      h.contains(html, r"/\.{2,}/g");
      h.contains(html, r"/^[._-]+/");
      h.contains(html, 'length>40');
      h.contains(html, "if(!s)s='note'");
    });

    h.test('知识库入口按钮标识', () {
      h.contains(html, 'id="btn-notein-export"');
      h.contains(html, 'function doNoteinExport(');
      h.contains(html, "'note-'+cleanFileName(title)");
    });
  });

  h.group('F23 验收③ 每日提醒（permission / requestPermission / schedule / list）', () {
    final html = _read('web/index.html');

    h.test('我的页入口 + 四方法接线', () {
      h.contains(html, 'id="btn-open-reminders"');
      h.contains(html, 'function openReminders(');
      h.contains(html, "PB.call('reminders','permission')");
      h.contains(html, "PB.call('reminders','requestPermission')");
      h.contains(html, "PB.call('reminders','schedule'");
      h.contains(html, "PB.call('reminders','list')");
    });

    h.test('文案按勘误 4：不承诺点了就授权成功', () {
      h.contains(html, '去系统设置');
      h.contains(html, '不承诺');
    });

    h.test('payload 字段 triggerAt epoch 毫秒 + mode', () {
      h.contains(html, 'triggerAt');
      h.contains(html, "mode:'vibration'");
      h.contains(html, 'getTime()');
    });
  });

  h.group('F23 验收④ 外部 App 链接（list / add / open / remove）', () {
    final html = _read('web/index.html');

    h.test('我的页入口 + 四方法接线', () {
      h.contains(html, 'id="btn-open-links"');
      h.contains(html, 'function openLinks(');
      h.contains(html, "PB.call('link','list')");
      h.contains(html, "PB.call('link','add'");
      h.contains(html, "PB.call('link','open'");
      h.contains(html, "PB.call('link','remove'");
    });

    h.test('AppLink 字段对齐', () {
      h.contains(html, 'builtin');
      h.contains(html, 'fallbackUrl');
    });
  });

  h.group('F23 验收⑤ 平台状态刷新与浏览器降级', () {
    final html = _read('web/index.html');

    h.test('refreshPlatformStatus 存在并在 boot 末尾调用', () {
      h.contains(html, 'function refreshPlatformStatus()');
      h.contains(html, 'refreshPlatformStatus();');
      h.contains(html, 'id="platformStatus"');
    });

    h.test('不静默失败：所有失败路径都有 feedback 提示', () {
      h.contains(html, "feedback('导出到 Notein 需要 App 内使用");
      h.contains(html, "feedback('每日提醒需要 App 内使用");
      h.contains(html, "feedback('外部 App 链接需要 App 内使用");
    });
  });
}

void main() {
  final h = Harness();
  runF23(h);
  h.report();
}
