/// T-101 · 提醒存储与平台桥封装。
///
/// 本文件只做纯 Dart 逻辑：Reminder 模型、字段校验、内存存储；
/// 真正落盘（SharedPreferences key `reminder.<taskId>`）与系统闹钟
/// （AlarmManager）由 Android 侧 ReminderBridge 负责，二者遵守同一协议：
///
///   { taskId, title, body, triggerAt, mode, exact }
///
/// 约束：只依赖 dart:core / dart:convert；不触碰 .studypack 14 实体。
library study_agent.reminders;

import 'dart:convert';

import 'core.dart';
import 'models.dart';

/// 一条本地提醒。
///
/// 与 Android 侧 ReminderBridge.schedule(...) 的入参一一对应。
/// [exact] 由平台返回：true = 精确闹钟，false = 退化为非精确。
class Reminder implements Entity {
  final String taskId;
  final String title;
  final String body;
  final int triggerAt; // epoch 毫秒
  final String mode;   // vibration / sound / none
  final bool exact;

  Reminder({
    required this.taskId,
    required this.title,
    this.body = '',
    required this.triggerAt,
    required this.mode,
    this.exact = false,
  }) {
    if (taskId.isEmpty) {
      throw const ValidationError('Reminder.taskId 不可为空');
    }
    if (triggerAt <= 0) {
      throw const ValidationError('Reminder.triggerAt 必须为正毫秒时间戳');
    }
    ensureEnum(mode, E.reminderModes, 'Reminder.mode');
  }

  Reminder copyWith({bool? exact}) => Reminder(
        taskId: taskId,
        title: title,
        body: body,
        triggerAt: triggerAt,
        mode: mode,
        exact: exact ?? this.exact,
      );

  @override
  Map<String, dynamic> toJson() => {
        'taskId': taskId,
        'title': title,
        'body': body,
        'triggerAt': triggerAt,
        'mode': mode,
        'exact': exact,
      };

  static Reminder fromJson(Object? json) {
    final m = Map<String, dynamic>.from(json as Map);
    return Reminder(
      taskId: (m['taskId'] ?? '') as String,
      title: (m['title'] ?? '') as String,
      body: (m['body'] ?? '') as String,
      triggerAt: (m['triggerAt'] as num).toInt(),
      mode: (m['mode'] ?? 'vibration') as String,
      exact: (m['exact'] as bool?) ?? false,
    );
  }
}

/// 提醒的内存视图。
///
/// 持久化由 Android 侧 SharedPreferences 承担；本类用于：
///  1. Dart 侧业务 / 测试的单一视图；
///  2. 与 Preferences 兼容的序列化（key = `reminder.<taskId>`）以便
///     跨端对账或导出时读取。
class ReminderStore {
  final Map<String, Reminder> _byTask = {};

  /// 同 taskId 只保留一份。
  void upsert(Reminder r) => _byTask[r.taskId] = r;

  /// 语义别名，与平台桥 schedule(...) 对齐。
  void schedule(Reminder r) => upsert(r);

  void cancel(String taskId) => _byTask.remove(taskId);

  Reminder? get(String taskId) => _byTask[taskId];

  /// 按 triggerAt 升序。
  List<Reminder> list() {
    final items = _byTask.values.toList()
      ..sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
    return items;
  }

  int get length => _byTask.length;
  bool get isEmpty => _byTask.isEmpty;
  bool get isNotEmpty => _byTask.isNotEmpty;

  /// 取出所有 triggerAt <= nowMs 的提醒，并从内存移除（一次性语义）。
  List<Reminder> takeDue(int nowMs) {
    final due = _byTask.values
        .where((r) => r.triggerAt <= nowMs)
        .toList()
      ..sort((a, b) => a.triggerAt.compareTo(b.triggerAt));
    for (final r in due) {
      _byTask.remove(r.taskId);
    }
    return due;
  }

  /// 序列化为 `preferences` 形态：key = `reminder.<taskId>`，value = JSON 字符串。
  Map<String, String> toPreferencesJson() => _byTask.map(
        (k, v) => MapEntry('reminder.$k', stableStringify(v.toJson())),
      );

  /// 从 `preferences` 反序列化。value 既可以是 JSON 字符串，也可以是已解析的 Map。
  static ReminderStore fromPreferencesJson(Map<String, dynamic> prefs) {
    final store = ReminderStore();
    prefs.forEach((k, v) {
      if (!k.startsWith('reminder.')) return;
      try {
        final raw = v is String ? jsonDecode(v) : v;
        store._byTask[k.substring('reminder.'.length)] = Reminder.fromJson(raw);
      } on ValidationError {
        // 跳过损坏 / 非法条目：提醒层不应污染主数据。
      } on FormatException {
        // 同上：非法 JSON 也跳过。
      }
    });
    return store;
  }
}
