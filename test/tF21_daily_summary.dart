/// T-102 · 每日摘要通知测试。
///
/// 验收清单：每天 07:00 调度 / 同日不重复 / 无任务不推送 /
///           时区变化重排 / 点击打开首页（taskId 契约）。
/// 写法遵循工程约定：零依赖 framework.dart，不用 package:test。
library study_agent.test_tF21_daily_summary;

import 'framework.dart';
import '../lib/core.dart' show ValidationError;
import '../lib/daily_summary.dart';
import '../lib/models.dart' show Task;

Task _task(String id, String name, String timeHm,
        {bool enabled = true, String mode = 'vibration'}) =>
    Task(
      id: id,
      type: 'habit',
      name: name,
      timeHm: timeHm,
      reminderMode: mode,
      enabled: enabled,
    );

void main() {
  final h = Harness();
  const planner = DailySummaryPlanner();
  final day = DateTime(2026, 12, 6); // 本地日历日
  const tz = 480; // UTC+8

  h.group('T-102 / 调度时刻', () {
    h.test('每天 07:00 触发：本地 07:00 换算成正确 epoch 毫秒', () {
      final ms = planner.triggerAtFor(day, tz);
      final back = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
      h.eq(back.toIso8601String(), '2026-12-05T23:00:00.000Z');
    });

    h.test('零时区 07:00 → UTC 07:00', () {
      final ms = planner.triggerAtFor(DateTime(2026, 12, 6), 0);
      final back = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
      h.eq(back.hour, 7);
      h.eq(back.minute, 0);
    });

    h.test('非法时刻（超早时间戳）抛 ValidationError', () {
      h.throwsValidation(() => planner.triggerAtFor(DateTime(1960, 1, 1), 0));
    });
  });

  h.group('T-102 / 同日去重', () {
    h.test('同日同偏移已调度过 → 不重复', () {
      final dk = planner.dayKey(day);
      final go = planner.shouldSchedule(
        today: day,
        tzOffsetMinutes: tz,
        lastDay: dk,
        lastTzOffsetMinutes: tz,
      );
      h.isFalse(go);
    });

    h.test('换一天 → 允许调度', () {
      final go = planner.shouldSchedule(
        today: day,
        tzOffsetMinutes: tz,
        lastDay: planner.dayKey(DateTime(2026, 12, 5)),
        lastTzOffsetMinutes: tz,
      );
      h.isTrue(go);
    });

    h.test('首次调度（lastDay=null）→ 允许', () {
      final go = planner.shouldSchedule(
        today: day,
        tzOffsetMinutes: tz,
        lastDay: null,
        lastTzOffsetMinutes: null,
      );
      h.isTrue(go);
    });
  });

  h.group('T-102 / 时区变化重排', () {
    h.test('同日但时区偏移变了 → 允许重排', () {
      final go = planner.shouldSchedule(
        today: day,
        tzOffsetMinutes: 0, // 从 UTC+8 飞到 UTC+0
        lastDay: planner.dayKey(day),
        lastTzOffsetMinutes: tz,
      );
      h.isTrue(go);
    });

    h.test('时区变化后 triggerAt 随之改变', () {
      final ms8 = planner.triggerAtFor(day, 480);
      final ms0 = planner.triggerAtFor(day, 0);
      h.eq(ms8, ms0 - 480 * 60 * 1000);
    });
  });

  h.group('T-102 / 无任务不推送', () {
    h.test('空任务列表 → build 返回 null', () {
      final s = planner.build(tasks: [], today: day, tzOffsetMinutes: tz);
      h.isNull(s);
    });

    h.test('全部禁用 → build 返回 null', () {
      final s = planner.build(
        tasks: [_task('a', '背单词', '08:00', enabled: false)],
        today: day,
        tzOffsetMinutes: tz,
      );
      h.isNull(s);
    });
  });

  h.group('T-102 / 摘要内容', () {
    h.test('摘要 = 最近未完成任务 + 数量', () {
      final tasks = [
        _task('a', '背单词', '08:00'),
        _task('b', '刷题', '07:30'),
        _task('c', '复习', '09:00'),
      ];
      final s = planner.build(tasks: tasks, today: day, tzOffsetMinutes: tz);
      h.notNull(s);
      h.eq(s!.taskId, kDailySummaryTaskId);
      h.contains(s.body, '3 项未完成');
      h.contains(s.body, '刷题 07:30'); // 07:30 最早
      h.contains(s.body, '07:30');
    });

    h.test('显式指定 nearest 时以它为准', () {
      final tasks = [
        _task('a', '背单词', '08:00'),
        _task('b', '刷题', '07:30'),
      ];
      final s = planner.build(
        tasks: tasks,
        today: day,
        tzOffsetMinutes: tz,
        nearest: tasks[0],
      );
      h.contains(s!.body, '背单词 08:00');
    });

    h.test('mode 继承最近任务的提醒模式', () {
      final tasks = [_task('a', '静音任务', '07:00', mode: 'none')];
      final s = planner.build(tasks: tasks, today: day, tzOffsetMinutes: tz);
      h.eq(s!.mode, 'none');
    });

    h.test('禁用的最早任务不参与挑选', () {
      final tasks = [
        _task('z', '禁用早任务', '06:00', enabled: false),
        _task('a', '启用任务', '08:00'),
      ];
      final s = planner.build(tasks: tasks, today: day, tzOffsetMinutes: tz);
      h.contains(s!.body, '启用任务 08:00');
    });
  });

  h.group('T-102 / 点击打开首页（taskId 契约）', () {
    h.test('固定 taskId = daily-summary，原生据此走首页分支', () {
      final s = planner.build(
        tasks: [_task('a', '背单词', '08:00')],
        today: day,
        tzOffsetMinutes: tz,
      );
      h.eq(s!.taskId, 'daily-summary');
    });

    h.test('toReminderInput 协议字段齐全且与 Reminder 一致', () {
      final s = planner.build(
        tasks: [_task('a', '背单词', '08:00')],
        today: day,
        tzOffsetMinutes: tz,
      );
      final input = s!.toReminderInput();
      h.eq(input.keys.length, 6);
      h.eq(input['taskId'], 'daily-summary');
      h.notNull(input['title']);
      h.notNull(input['body']);
      h.eq(input['triggerAt'], planner.triggerAtFor(day, tz));
      h.eq(input['mode'], 'vibration');
      h.eq(input['exact'], false);
    });
  });

  h.group('T-102 / 序列化与校验', () {
    h.test('DailySummary fromJson/toJson 往返一致', () {
      final s = planner.build(
        tasks: [_task('a', '背单词', '08:00')],
        today: day,
        tzOffsetMinutes: tz,
      );
      final back = DailySummary.fromJson(s!.toJson());
      h.eq(back.taskId, s.taskId);
      h.eq(back.body, s.body);
      h.eq(back.triggerAt, s.triggerAt);
    });

    h.test('非法 triggerAt 抛 ValidationError', () {
      h.throwsValidation(() => DailySummary(title: 't', body: 'b', triggerAt: 0));
    });

    h.test('非法 mode 抛 ValidationError', () {
      h.throwsValidation(() => DailySummary(
            title: 't',
            body: 'b',
            triggerAt: 123456,
            mode: 'invalid',
          ));
    });
  });

  h.report();
}
