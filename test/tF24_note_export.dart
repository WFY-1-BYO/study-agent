import 'framework.dart';
import '../lib/models.dart';
import '../lib/note_export.dart';

void main() {
  final h = Harness();

  NoteDocument makeNote({String id = 'note-0001', List<String>? blocks}) {
    return NoteDocument(
      id: id,
      owner: 'mine',
      channel: 'A',
      contentType: 'structuredText',
      anchorId: 'k::s::w',
      blocks: blocks ?? ['第一段内容', '第二段内容'],
    );
  }

  final t0 = DateTime.fromMillisecondsSinceEpoch(1700000000000);
  final t1 = DateTime.fromMillisecondsSinceEpoch(1700000001000);

  h.group('T-105 载荷生成', () {
    h.test('pdf 载荷', () {
      final p = buildExportPayload(makeNote(), format: 'pdf', now: t0);
      h.eq(p['noteId'], 'note-0001');
      h.eq(p['format'], 'pdf');
      h.eq(p['text'], '第一段内容\n\n第二段内容');
      h.eq(p['title'], '第一段内容');
      h.contains(p['fileName'] as String, '.pdf');
      h.contains(p['fileName'] as String, 'note-');
    });

    h.test('md 载荷', () {
      final p = buildExportPayload(makeNote(), format: 'md', now: t0);
      h.eq(p['format'], 'md');
      h.contains(p['fileName'] as String, '.md');
    });

    h.test('blocks 拼接与首尾空白', () {
      final p = buildExportPayload(
        makeNote(blocks: ['  第一段  ', '\n第二段\n']),
        format: 'md',
        now: t0,
      );
      h.eq(p['text'], '第一段\n\n第二段');
    });

    h.test('空白笔记被拒', () {
      h.throwsValidation(() =>
          buildExportPayload(makeNote(blocks: ['   ', '\n', '']), format: 'pdf'));
    });

    h.test('非法 format 被拒', () {
      h.throwsValidation(() => buildExportPayload(makeNote(), format: 'txt'));
    });
  });

  h.group('T-105 文件名清洗', () {
    h.test('中文标题不含 / \\ ..', () {
      final p = buildExportPayload(
          makeNote(blocks: ['中文标题测试']), format: 'md', now: t0);
      final f = p['fileName'] as String;
      h.isFalse(f.contains('/'));
      h.isFalse(f.contains('\\'));
      h.isFalse(f.contains('..'));
    });

    h.test('含 / 的标题', () {
      final p = buildExportPayload(
          makeNote(blocks: ['a/b/c']), format: 'md', now: t0);
      h.isFalse((p['fileName'] as String).contains('/'));
    });

    h.test('含 .. 的标题', () {
      final p = buildExportPayload(
          makeNote(blocks: ['a..b']), format: 'md', now: t0);
      h.isFalse((p['fileName'] as String).contains('..'));
    });

    h.test('超长标题被截断', () {
      final long = List.filled(100, 'a').join();
      final p = buildExportPayload(
          makeNote(blocks: [long]), format: 'md', now: t0);
      h.isTrue((p['fileName'] as String).length < 100);
    });

    h.test('空标题/空白笔记被拒', () {
      h.throwsValidation(() => buildExportPayload(
          makeNote(blocks: ['   ', '   ']), format: 'md'));
    });

    h.test('两次调用文件名不冲突', () {
      final n = makeNote();
      final a = buildExportPayload(n, format: 'md', now: t0)['fileName'];
      final b = buildExportPayload(n, format: 'md', now: t1)['fileName'];
      h.isFalse(a == b);
    });
  });

  h.group('T-105 边界', () {
    h.test('第一条非空 block 作标题', () {
      final p = buildExportPayload(
          makeNote(blocks: ['  ', '实际标题', '更多内容']),
          format: 'md',
          now: t0);
      h.eq(p['title'], '实际标题');
    });

    h.test('标题超过 30 字符截断', () {
      final long = List.filled(50, 'x').join();
      final p = buildExportPayload(
          makeNote(blocks: [long]), format: 'md', now: t0);
      h.eq((p['title'] as String).length, 30);
    });
  });

  h.report();
}
