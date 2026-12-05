import 'framework.dart';
import '../lib/app_links.dart';

void main() {
  final h = Harness();

  h.group('T-103 内置项', () {
    h.test('内置三项默认值与 deeplinks.md 一致', () {
      h.eq(builtinAppLinks.length, 3);

      h.eq(builtinAppLinks[0].id, 'bilibili');
      h.eq(builtinAppLinks[0].label, 'B 站');
      h.eq(builtinAppLinks[0].uri, 'bilibili://');
      h.eq(builtinAppLinks[0].fallbackUrl, 'https://www.bilibili.com');
      h.isTrue(builtinAppLinks[0].builtin);

      h.eq(builtinAppLinks[1].id, 'workbuddy');
      h.eq(builtinAppLinks[1].label, 'WorkBuddy');
      h.eq(builtinAppLinks[1].uri, '');
      h.eq(builtinAppLinks[1].fallbackUrl, '');
      h.isTrue(builtinAppLinks[1].builtin);

      h.eq(builtinAppLinks[2].id, 'maimemo');
      h.eq(builtinAppLinks[2].label, '不背单词');
      h.eq(builtinAppLinks[2].uri, '');
      h.eq(builtinAppLinks[2].fallbackUrl, '');
      h.isTrue(builtinAppLinks[2].builtin);
    });
  });

  h.group('T-103 AppLinkStore', () {
    h.test('add → list 能读到，remove 后读不到', () {
      final store = AppLinkStore();
      final added = store.add(
        label: '测试 App',
        uri: 'myapp://open',
        fallbackUrl: 'https://example.com',
      );

      h.eq(store.list().length, 4);
      h.isTrue(store.list().any((e) => e.id == added.id));

      final result = store.remove(added.id);
      h.isTrue(result.ok);
      h.isNull(result.error);
      h.eq(store.list().length, 3);
      h.isFalse(store.list().any((e) => e.id == added.id));
    });

    h.test('删除内置项返回 BLOCKED', () {
      final store = AppLinkStore();
      final result = store.remove('bilibili');

      h.isFalse(result.ok);
      h.eq(result.error, 'BLOCKED');
      h.eq(store.list().length, 3);
      h.isTrue(store.list().any((e) => e.id == 'bilibili'));
    });

    h.test('删除不存在项返回 NOT_FOUND', () {
      final store = AppLinkStore();
      final result = store.remove('no-such-id');

      h.isFalse(result.ok);
      h.eq(result.error, 'NOT_FOUND');
    });

    h.test('自定义 id 不与内置 id 冲突且多次 add 不重复', () {
      final store = AppLinkStore();
      final a = store.add(label: 'A', uri: 'a://x');
      final b = store.add(label: 'B', uri: 'b://x');

      h.isFalse(builtinAppLinks.any((e) => e.id == a.id));
      h.isFalse(builtinAppLinks.any((e) => e.id == b.id));
      h.isFalse(a.id == b.id);
    });
  });

  h.group('T-103 校验', () {
    h.test('intent / file / javascript 被拒', () {
      final store = AppLinkStore();

      h.throwsValidation(() => store.add(label: 'x', uri: 'intent://x'));
      h.throwsValidation(() => store.add(label: 'x', uri: 'file:///tmp/x'));
      h.throwsValidation(
          () => store.add(label: 'x', uri: 'javascript:alert(1)'));
    });

    h.test('超长字段被拒', () {
      final store = AppLinkStore();
      final long = List<String>.filled(2049, 'a').join();

      h.throwsValidation(
          () => store.add(label: 'x', uri: 'https://a.com', fallbackUrl: long));
    });

    h.test('空 label 被拒', () {
      final store = AppLinkStore();
      h.throwsValidation(() => store.add(label: '   ', uri: 'https://x.com'));
    });

    h.test('uri 为空但 fallbackUrl 合法时允许', () {
      final store = AppLinkStore();
      final a = store.add(
        label: '仅备用链接',
        fallbackUrl: 'https://example.com',
      );

      h.eq(a.uri, '');
      h.eq(a.fallbackUrl, 'https://example.com');
      h.isFalse(a.builtin);
    });
  });

  h.group('T-103 序列化', () {
    h.test('AppLink JSON 往返', () {
      final a = AppLink(
        id: 'x',
        label: 'L',
        uri: 'app://x',
        fallbackUrl: 'https://example.com',
        builtin: false,
      );

      final b = AppLink.fromJson(a.toJson());
      h.jsonEq(b.toJson(), a.toJson());
      h.eq(
        a.toJson().keys.toList().join(','),
        'id,label,uri,fallbackUrl,builtin',
      );
    });

    h.test('AppLink 列表序列化往返', () {
      final store = AppLinkStore();
      store.add(label: 'A', uri: 'a://x');
      final raw = store.toJsonString();
      final parsed = parseAppLinks(raw);

      h.eq(parsed.length, store.list().length);
      h.jsonEq(parsed.first.toJson(), store.list().first.toJson());
    });
  });

  h.report();
}
