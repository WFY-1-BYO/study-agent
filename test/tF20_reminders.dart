/// T-101 · 提醒存储与模型单测。
///
/// 按仓库既有测试约定（framework.dart，零依赖）重写；
/// 原 AI 输出用的是 package:test，与项目不兼容。
import 'framework.dart';
import '../lib/core.dart';
import '../lib/reminders.dart';

void main() {
  final h = Harness();

  h.group('Reminder 模型', () {
    h.test('合法字段构造', () {
      final r = Reminder(
        taskId: 'task-0001',
        title: '背单词',
        body: '30 分钟',
        triggerAt: 1700000000000,
        mode: 'vibration',
      );
      h.eq(r.taskId, 'task-0001');
      h.eq(r.title, '背单词');
      h.eq(r.body, '30 分钟');
      h.eq(r.mode, 'vibration');
      h.isFalse(r.exact);
    });

    h.test('空 taskId 抛 ValidationError', () {
      h.throwsValidation(() {
        Reminder(taskId: '', title: 'x', triggerAt: 1, mode: 'sound');
      });
    });

    h.test('triggerAt 非正抛 ValidationError', () {
      h.throwsValidation(() {
        Reminder(taskId: 't-1', title: 'x', triggerAt: 0, mode: 'sound');
      });
    });

    h.test('非法 mode 抛 ValidationError', () {
      h.throwsValidation(() {
        Reminder(taskId: 't-1', title: 'x', triggerAt: 1, mode: 'bogus');
      });
    });

    h.test('三种合法 mode 均可构造', () {
      for (final m in const ['vibration', 'sound', 'none']) {
        final r = Reminder(taskId: 't-$m', title: 'x', triggerAt: 1, mode: m);
        h.eq(r.mode, m);
      }
    });

    h.test('JSON 往返无损', () {
      final r = Reminder(
        taskId: 'task-9',
        title: 'A',
        body: 'B',
        triggerAt: 123,
        mode: 'sound',
        exact: true,
      );
      final r2 = Reminder.fromJson(r.toJson());
      h.eq(r2.taskId, r.taskId);
      h.eq(r2.title, r.title);
      h.eq(r2.body, r.body);
      h.eq(r2.triggerAt, r.triggerAt);
      h.eq(r2.mode, r.mode);
      h.isTrue(r2.exact);
      h.jsonEq(r2.toJson(), r.toJson());
    });

    h.test('copyWith 只改 exact', () {
      final r = Reminder(taskId: 't', title: 'x', triggerAt: 1, mode: 'none');
      final r2 = r.copyWith(exact: true);
      h.eq(r2.taskId, r.taskId);
      h.eq(r2.mode, r.mode);
      h.isTrue(r2.exact);
      h.isFalse(r.exact);
    });
  });

  h.group('ReminderStore', () {
    Reminder mk(String id, int at, [String mode = 'vibration']) => Reminder(
          taskId: id,
          title: 'T-$id',
          triggerAt: at,
          mode: mode,
        );

    h.test('upsert 同 taskId 覆盖（只保留一个）', () {
      final s = ReminderStore();
      s.schedule(mk('a', 100));
      s.schedule(mk('a', 200));
      h.eq(s.length, 1);
      h.eq(s.get('a')!.triggerAt, 200);
    });

    h.test('cancel 移除指定项', () {
      final s = ReminderStore();
      s.schedule(mk('a', 1));
      s.schedule(mk('b', 2));
      s.cancel('a');
      h.eq(s.length, 1);
      h.isNull(s.get('a'));
      h.notNull(s.get('b'));
    });

    h.test('list 按 triggerAt 升序', () {
      final s = ReminderStore();
      s.schedule(mk('a', 300));
      s.schedule(mk('b', 100));
      s.schedule(mk('c', 200));
      h.eq(s.list().map((r) => r.taskId).join(','), 'b,c,a');
    });

    h.test('takeDue 只取到期、排序、并移除', () {
      final s = ReminderStore();
      s.schedule(mk('a', 100));
      s.schedule(mk('b', 500));
      s.schedule(mk('c', 300));
      final due = s.takeDue(400);
      h.eq(due.map((r) => r.taskId).join(','), 'a,c');
      h.eq(s.length, 1);
      h.notNull(s.get('b'));
      h.isNull(s.get('a'));
      h.isNull(s.get('c'));
    });

    h.test('toPreferencesJson 使用 reminder.<taskId> key', () {
      final s = ReminderStore();
      s.schedule(mk('task-0001', 1700000000000, 'sound'));
      final prefs = s.toPreferencesJson();
      h.isTrue(prefs.containsKey('reminder.task-0001'));
      h.contains(prefs['reminder.task-0001']!, '"taskId":"task-0001"');
      h.contains(prefs['reminder.task-0001']!, '"mode":"sound"');
    });

    h.test('fromPreferencesJson 只处理 reminder. 前缀', () {
      final s = ReminderStore.fromPreferencesJson({
        'reminder.a':
            '{"taskId":"a","title":"T","body":"","triggerAt":1,"mode":"sound","exact":false}',
        'other.key': 'ignored',
        'reminder.b': 'not-json',
      });
      h.eq(s.length, 1);
      h.eq(s.get('a')!.mode, 'sound');
      h.isNull(s.get('b'));
    });

    h.test('toPreferencesJson ↔ fromPreferencesJson 往返一致', () {
      final s = ReminderStore();
      s.schedule(mk('t-1', 100, 'vibration'));
      s.schedule(mk('t-2', 200, 'none'));
      final round = ReminderStore.fromPreferencesJson(
        Map<String, dynamic>.from(s.toPreferencesJson()),
      );
      h.eq(round.length, 2);
      h.eq(round.get('t-1')!.mode, 'vibration');
      h.eq(round.get('t-2')!.mode, 'none');
      h.eq(round.list().map((r) => r.taskId).join(','), 't-1,t-2');
    });

    h.test('stableStringify 用于值序列化：同 key 顺序稳定', () {
      final s = ReminderStore();
      s.schedule(mk('t-1', 100));
      final v1 = s.toPreferencesJson()['reminder.t-1'];
      final s2 = ReminderStore();
      s2.schedule(mk('t-1', 100));
      final v2 = s2.toPreferencesJson()['reminder.t-1'];
      h.eq(v1, v2);
    });
  });

  h.report();
}
