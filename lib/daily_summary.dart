/// T-102 · 每日摘要通知（纯 Dart 逻辑）。
///
/// 每天早上 07:00（本地时区）推送一次「今日任务摘要」：
///   - 标题固定；正文 = 今天最近的一个未完成任务 + 未完成数量。
///   - 同日不重复；无任务不推送；时区变化后重新排程。
///   - 点击通知打开首页由原生侧按 taskId = "daily-summary" 处理，Dart 侧只产出协议。
///
/// 本文件只做决策与序列化，不碰原生、不读 Preferences、不读 web/index.html。
/// 真正落盘与系统闹钟由 Android ReminderBridge 负责，遵守同一协议：
///   { taskId, title, body, triggerAt, mode, exact }
///
/// 约束：只依赖 dart:core；Dart 2.17 零第三方依赖；不改 .studypack 14 实体。
library study_agent.daily_summary;

import 'core.dart';
import 'models.dart';

/// 每日摘要的固定桥接 ID。原生据此区分普通提醒与摘要通知。
const String kDailySummaryTaskId = 'daily-summary';

/// 摘要推送的本地时刻（07:00）。
const int kDailySummaryHour = 7;

/// 一次「每日摘要」的决策结果，可直接喂给 PlatformBridge.reminders.schedule。
///
/// 与 Reminder 同协议；taskId 固定为 [kDailySummaryTaskId]，
/// 原生收到后会走「打开首页」的点击分支，而非普通任务提醒。
class DailySummary implements Entity {
  final String taskId;
  final String title;
  final String body;
  final int triggerAt; // epoch 毫秒
  final String mode; // vibration / sound / none
  final bool exact;

  DailySummary({
    this.taskId = kDailySummaryTaskId,
    required this.title,
    required this.body,
    required this.triggerAt,
    this.mode = 'vibration',
    this.exact = false,
  }) {
    if (taskId.isEmpty) {
      throw const ValidationError('DailySummary.taskId 不可为空');
    }
    if (triggerAt <= 0) {
      throw const ValidationError('DailySummary.triggerAt 必须为正毫秒时间戳');
    }
    ensureEnum(mode, E.reminderModes, 'DailySummary.mode');
  }

  /// 转成与 ReminderBridge.schedule 完全一致的入参。
  Map<String, dynamic> toReminderInput() => {
        'taskId': taskId,
        'title': title,
        'body': body,
        'triggerAt': triggerAt,
        'mode': mode,
        'exact': exact,
      };

  @override
  Map<String, dynamic> toJson() => toReminderInput();

  static DailySummary fromJson(Object? json) {
    final m = Map<String, dynamic>.from(json as Map);
    return DailySummary(
      taskId: (m['taskId'] ?? kDailySummaryTaskId) as String,
      title: (m['title'] ?? '') as String,
      body: (m['body'] ?? '') as String,
      triggerAt: (m['triggerAt'] as num).toInt(),
      mode: (m['mode'] ?? 'vibration') as String,
      exact: (m['exact'] as bool?) ?? false,
    );
  }
}

/// 摘要文案与调度决策的纯函数集合。
///
/// 输入全部显式传入（today / nowMs / tzOffsetMinutes / 上次调度日），
/// 不读系统时钟与时区，便于在 Dart VM 上稳定测试。
class DailySummaryPlanner {
  const DailySummaryPlanner();

  /// 计算「某日 07:00」的 epoch 毫秒。
  ///
  /// [date] 为本地日历日；[tzOffsetMinutes] 为该日 UTC 偏移（东八区 = 480）。
  /// 例子：2026-12-06 07:00 +08:00 → UTC 2026-12-05 23:00。
  int triggerAtFor(DateTime date, int tzOffsetMinutes) {
    // 以 UTC 构造当日午夜，避免受运行机器本地时区影响；
    // 本地 07:00 = UTC 午夜 + 7h - 时区偏移（东八区 +480 → UTC 前一日 23:00）。
    final utcMidnight = DateTime.utc(date.year, date.month, date.day);
    final utcMs = utcMidnight.millisecondsSinceEpoch +
        kDailySummaryHour * 3600 * 1000 -
        tzOffsetMinutes * 60 * 1000;
    if (utcMs <= 0) {
      throw const ValidationError('DailySummary 调度时刻非法');
    }
    return utcMs;
  }

  /// 某日是否应当调度。
  ///
  /// 同日只调度一次：上次调度日 == 今天 → false。
  /// 时区偏移变化（跨时区旅行 / DST）→ 即便同日也允许重排，返回 true。
  bool shouldSchedule({
    required DateTime today,
    required int tzOffsetMinutes,
    required int? lastDay,
    required int? lastTzOffsetMinutes,
  }) {
    final day = _dayKey(today);
    if (lastDay == day && lastTzOffsetMinutes == tzOffsetMinutes) return false;
    return true;
  }

  /// 构造摘要通知。
  ///
  /// [tasks] 今日任务；[today] 本地日历日；[tzOffsetMinutes] UTC 偏移。
  /// 无未完成任务 → 返回 null（不推送）。
  /// [nearest] 缺省时按 tasks 中 enabled 且时间最早的一个挑选。
  DailySummary? build({
    required List<Task> tasks,
    required DateTime today,
    required int tzOffsetMinutes,
    Task? nearest,
  }) {
    final enabled = tasks.where((t) => t.enabled).toList();
    if (enabled.isEmpty) return null;

    final target = nearest ?? _earliest(enabled);
    if (target == null) return null;

    final count = enabled.length;
    final body = '今日 $count 项未完成，最近：${target.name} ${target.timeHm}';
    return DailySummary(
      title: '学习助手 · 今日摘要',
      body: body,
      triggerAt: triggerAtFor(today, tzOffsetMinutes),
      mode: target.reminderMode,
    );
  }

  /// 按当天时刻（分钟数）取最早的一个未完成任务。
  Task? _earliest(List<Task> enabled) {
    Task? best;
    int bestMin = 1 << 30;
    for (final t in enabled) {
      final min = parseHm(t.timeHm);
      if (min < bestMin) {
        bestMin = min;
        best = t;
      }
    }
    return best;
  }

  /// 稳定日期键 yyyymmdd，用于同日去重。
  int dayKey(DateTime date) => _dayKey(date);

  int _dayKey(DateTime d) =>
      d.year * 10000 + d.month * 100 + d.day;
}
