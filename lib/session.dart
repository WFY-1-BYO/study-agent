/// F8 · 学习执行引擎（会话状态机 · 闭环②核心）。
///
/// 资源就绪 →〔摸底测验：可选可跳过〕→ 视频学习+笔记 → 相关测验 → 判定
///   达标   → 总结(复述→AI纠正→反复→确认理解) → 生成 AI 笔记 → 生成复习计划纳入规划 → done
///   未达标 → AI 错因归因(WeakPoint) → 回到费曼复述-纠正 → 再测一遍（循环至通过线）
///
/// 硬约束：双层 75% 严格分离；复习闭环固定模式 2 不可配 / 不可跳过；
/// 笔记显隐只影响渲染不删数据；AI 未就绪标「待处理」但不阻塞非 AI 环节。
///
/// T-106：75% 只算客观题（score = 客观题答对分 / 客观题总分）；
/// 简答题 graded=false，只记录不进分母；全简答 recordedOnly=true，不判达标、进复盘。
library study_agent.session;

import 'core.dart';
import 'models.dart';
import 'preferences.dart';

// ---------------------------------------------------------------- T-106 短答不判分
/// 题目类型：objective=客观题（计入 75% 分母）；short=简答题（只记录，graded=false）。
const String quizTypeObjective = 'objective';
const String quizTypeShort = 'short';

/// 一条作答：既是提交入参，也是会话内保留的记录。
///
/// 只存在于 SessionEngine 运行态，不落 .studypack 实体，供复盘 / 笔记回看。
class QuizAnswer implements Entity {
  final String questionId;
  final String type;
  final String prompt;
  final String text;
  final double points;
  final bool correct;

  QuizAnswer({
    required this.questionId,
    required this.type,
    this.prompt = '',
    this.text = '',
    this.points = 1.0,
    this.correct = false,
  }) {
    if (questionId.trim().isEmpty) {
      throw ValidationError('QuizAnswer.questionId 必填');
    }
    if (type != quizTypeObjective && type != quizTypeShort) {
      throw ValidationError('QuizAnswer.type 非法取值: "$type"'
          '（允许 $quizTypeObjective / $quizTypeShort）');
    }
    if (points < 0) throw ValidationError('QuizAnswer.points 不能为负');
    if (graded && points <= 0) {
      throw ValidationError('客观题分值必须为正（要进 75% 分母）');
    }
  }

  /// short 恒为 false：不判对错、不进分母；correct / points 对 short 一律忽略。
  bool get graded => type != quizTypeShort;

  bool get isShort => !graded;

  /// 客观题答对得满分、答错得 0；简答题恒 0。
  double get awardedPoints => graded ? (correct ? points : 0.0) : 0.0;

  /// 复盘 / 笔记回看用的可读文本块，原作答一字不改。
  String get reviewBlock {
    final head = '[${isShort ? "简答" : "客观"} $questionId] ';
    final q = prompt.isEmpty ? '' : '题目：$prompt；';
    final tail = isShort
        ? '（graded=false，只记录不计分）'
        : '（得分 $awardedPoints/$points）';
    return '$head${q}作答：${text}$tail';
  }

  @override
  Map<String, dynamic> toJson() => {
        'questionId': questionId,
        'type': type,
        'prompt': prompt,
        'text': text,
        'points': points,
        'correct': correct,
        'graded': graded,
        'awardedPoints': awardedPoints,
      };
}

/// 一轮测验的判分明细：score = 客观题答对分 / 客观题总分。
class QuizScoreBreakdown implements Entity {
  final int objectiveCount;
  final int shortCount;
  final double objectiveTotalPoints;
  final double objectiveAwardedPoints;
  final bool recordedOnly;
  final double? score;

  QuizScoreBreakdown._({
    required this.objectiveCount,
    required this.shortCount,
    required this.objectiveTotalPoints,
    required this.objectiveAwardedPoints,
    required this.recordedOnly,
    required this.score,
  });

  @override
  Map<String, dynamic> toJson() => {
        'objectiveCount': objectiveCount,
        'shortCount': shortCount,
        'objectiveTotalPoints': objectiveTotalPoints,
        'objectiveAwardedPoints': objectiveAwardedPoints,
        'recordedOnly': recordedOnly,
        'score': score,
      };
}

/// 纯计算：short（graded=false）不进分母；分母为 0 即「全简答」→ recordedOnly。
QuizScoreBreakdown computeObjectiveScore(List<QuizAnswer> answers) {
  if (answers.isEmpty) throw ValidationError('作答列表不可为空');
  var objectiveCount = 0;
  var shortCount = 0;
  var total = 0.0;
  var awarded = 0.0;
  for (final a in answers) {
    if (a.graded) {
      objectiveCount++;
      total += a.points;
      awarded += a.awardedPoints;
    } else {
      shortCount++;
    }
  }
  // QuizAnswer 已保证客观题分值 > 0，故 total<=0 等价于「一道客观题都没有」。
  final recordedOnly = total <= 0;
  return QuizScoreBreakdown._(
    objectiveCount: objectiveCount,
    shortCount: shortCount,
    objectiveTotalPoints: total,
    objectiveAwardedPoints: awarded,
    recordedOnly: recordedOnly,
    score: recordedOnly ? null : awarded / total,
  );
}

class SessionEngine implements Entity {
  static const int newContentThreshold = 45; // 与 SlotPool 一致

  final Plan plan;
  final Session initial;
  final PreferencesLayer prefs;

  String _stage = 'resources';
  final List<String> _trace = <String>[];
  final List<String> _resources = <String>[];
  final List<String> _restatements = <String>[];
  final List<String> _corrections = <String>[];
  final List<WeakPoint> _weakPoints = <WeakPoint>[];
  final List<String> _noteBlocks = <String>[];
  final List<double> _quizScores = <double>[];
  final List<QuizAnswer> _quizAnswers = <QuizAnswer>[];
  final List<QuizScoreBreakdown> _breakdowns = <QuizScoreBreakdown>[];

  bool _pretestSkipped;
  bool _noteVisible;
  bool _understandingConfirmed = false;
  bool _aiPending = false;
  bool _recordedOnly = false;
  int _quizAttempts = 0;
  NoteDocument? _aiNote;
  ReviewPlan? _reviewPlan;

  SessionEngine({
    required this.plan,
    required this.initial,
    PreferencesLayer? prefs,
  })  : prefs = prefs ?? PreferencesLayer(),
        _pretestSkipped = initial.pretestSkipped,
        _noteVisible = initial.noteVisible;

  // ---------------------------------------------------------------- 查询
  String get stage => _stage;
  List<String> get trace => List<String>.unmodifiable(_trace);
  List<double> get quizScores => List<double>.unmodifiable(_quizScores);
  List<WeakPoint> get weakPoints => List<WeakPoint>.unmodifiable(_weakPoints);
  List<String> get noteBlocks => List<String>.unmodifiable(_noteBlocks);
  List<String> get resources => List<String>.unmodifiable(_resources);
  int get quizAttempts => _quizAttempts;
  bool get isDone => _stage == 'done';
  bool get aiPending => _aiPending;
  bool get pretestSkipped => _pretestSkipped;
  bool get noteVisible => _noteVisible;
  bool get understandingConfirmed => _understandingConfirmed;
  NoteDocument? get aiNote => _aiNote;
  ReviewPlan? get reviewPlan => _reviewPlan;

  /// T-106：全部作答记录（含简答原文），供复盘 / 笔记回看。
  List<QuizAnswer> get quizAnswers =>
      List<QuizAnswer>.unmodifiable(_quizAnswers);

  /// 简答题记录（graded=false 的那些），顺序与提交一致。
  List<QuizAnswer> get shortAnswers => List<QuizAnswer>.unmodifiable(
      _quizAnswers.where((a) => a.isShort).toList());

  /// 每轮逐题提交的判分明细，按轮次保留（含归因回路后的再测）。
  List<QuizScoreBreakdown> get scoreBreakdowns =>
      List<QuizScoreBreakdown>.unmodifiable(_breakdowns);

  QuizScoreBreakdown? get lastBreakdown =>
      _breakdowns.isEmpty ? null : _breakdowns.last;

  /// 全简答：只记录、不判达标。
  bool get recordedOnly => _recordedOnly;

  /// 最近一轮客观题正确率；全简答时为 null。
  double? get objectiveScore => lastBreakdown?.score;

  /// 复盘 / 笔记可直接取用的简答文本块。
  List<String> shortAnswerBlocks() =>
      shortAnswers.map((a) => a.reviewBlock).toList();

  /// 是否装得下新内容（按容量匹配环节，接 F6）。
  bool get canStartNewContent =>
      initial.capacityMinutes >= newContentThreshold;

  /// 恢复成可序列化的 Session（供 .studypack 的 sessions.json）。
  /// T-106 不改 .studypack 实体：简答记录只在 SessionEngine 运行态里回看。
  Session currentSession() => Session.fromJson(<String, dynamic>{
        ...initial.toJson(),
        'stage': _stage,
        'pretestSkipped': _pretestSkipped,
        'noteVisible': _noteVisible,
        'quizScore': _quizScores.isEmpty ? null : _quizScores.last,
        'attributionIds': _weakPoints.map((w) => w.id).toList(),
      });

  void _to(String next, String note) {
    _stage = next;
    _trace.add('$_stage: $note');
  }

  void _require(String expected, String action) {
    if (_stage != expected) {
      throw ValidationError('$action 只能在 $expected 阶段执行，当前 $_stage');
    }
  }

  // ---------------------------------------------------------------- 主流程
  /// AI 准备资源；aiReady=false 表示无 key / 无网，标「待处理」但不阻塞学习。
  void start({List<String> resources = const <String>[], bool aiReady = true}) {
    _require('resources', '开始会话');
    if (!canStartNewContent) {
      throw ValidationError(
          '碎片时段 ${initial.capacityMinutes}min 只跑复习闭环，请用 startReviewOnly()');
    }
    _resources.addAll(resources);
    _aiPending = !aiReady;
    _trace.add('resources: 资源就绪${_aiPending ? '（AI 待处理，不阻塞）' : ''}');
    _stage = _pretestSkipped ? 'study' : 'pretest';
    _trace.add('$_stage: ${_pretestSkipped ? '摸底测验已跳过' : '摸底测验（可选）'}');
  }

  void skipPretest() {
    if (_stage != 'pretest') {
      throw ValidationError('摸底测验只能在 pretest 阶段跳过，当前 $_stage');
    }
    _pretestSkipped = true;
    _to('study', '跳过摸底，直接视频学习');
  }

  void completePretest() {
    _require('pretest', '完成摸底测验');
    _to('study', '摸底完成，进入视频学习');
  }

  /// 笔记显隐只影响渲染，笔记数据始终保留。
  void toggleNote(bool visible) => _noteVisible = visible;

  void addNoteBlock(String text) {
    if (text.trim().isEmpty) throw ValidationError('笔记内容不可为空');
    _noteBlocks.add(text);
  }

  void finishStudy() {
    _require('study', '结束学习');
    _to('quiz', '视频 + 笔记完成，进入相关测验');
  }

  /// 提交测验成绩：按**会话通过线**（plan.passLine）判定，与规划目标线无关。
  /// 旧 API 行为保持不变（F8 旧断言不删、不放宽）。
  void submitQuizScore(double score) {
    _require('quiz', '提交测验成绩');
    if (score < 0 || score > 1) {
      throw ValidationError('测验正确率必须在 [0,1]');
    }
    _applyScore(score);
  }

  /// 达标 / 未达标判定的唯一落点（旧 API 与 T-106 逐题 API 共用）。
  void _applyScore(double score) {
    _quizAttempts++;
    _quizScores.add(score);
    if (score >= plan.passLine) {
      _trace.add('quiz: $score ≥ 通过线 ${plan.passLine} → 达标');
      _to('summary', '进入费曼式总结（我复述 → AI 纠正 → 反复）');
    } else {
      _trace.add('quiz: $score < 通过线 ${plan.passLine} → 未达标');
      _to('attribution', '进入 AI 错因归因（不重学、不直接换题）');
    }
  }

  /// T-106：提交逐题作答。
  ///
  /// score = 客观题答对分 / 客观题总分；short 题 graded=false，不进分母、
  /// 不判对错，只保留原文供复盘 / 笔记回看。全为简答时 recordedOnly=true，
  /// 不进入达标 / 未达标分支，直接进入复盘（review）。
  void submitQuizAnswers(List<QuizAnswer> answers) {
    _require('quiz', '提交逐题作答');
    final breakdown = computeObjectiveScore(answers); // 空列表 / 非法题在此校验
    _quizAnswers.addAll(answers);
    _breakdowns.add(breakdown);
    _trace.add('quiz: 记录 ${answers.length} 条作答'
        '（客观 ${breakdown.objectiveCount} / 简答 ${breakdown.shortCount}，'
        '简答只记录不计分）');

    if (breakdown.recordedOnly) {
      _recordedOnly = true;
      _trace.add('quiz: 无客观题 → recordedOnly=true，跳过达标 / 未达标分支');
      _to('review', '全简答只记录：进入复盘（简答原文可在复盘 / 笔记回看）');
      return;
    }

    _recordedOnly = false;
    final score = breakdown.score!;
    _trace.add('quiz: 客观题得分 ${breakdown.objectiveAwardedPoints}'
        '/${breakdown.objectiveTotalPoints} = $score（简答未计入分母）');
    _applyScore(score);
  }

  /// 未达标分支：归因产出 WeakPoint 后回到费曼。
  void attribute(WeakPoint weakPoint) {
    _require('attribution', '错因归因');
    _weakPoints.add(weakPoint);
    _to('remediation', '归因完成 → 继续费曼复述-纠正');
  }

  void addRestatement(String text) {
    if (_stage != 'summary' && _stage != 'remediation') {
      throw ValidationError('复述只能在总结 / 归因回路阶段，当前 $_stage');
    }
    if (text.trim().isEmpty) throw ValidationError('复述内容不可为空');
    _restatements.add(text);
    _trace.add('$_stage: 我复述 → $text');
  }

  void aiCorrect(String correction) {
    if (_stage != 'summary' && _stage != 'remediation') {
      throw ValidationError('AI 纠正只能在总结 / 归因回路阶段，当前 $_stage');
    }
    if (correction.trim().isEmpty) throw ValidationError('纠正内容不可为空');
    _corrections.add(correction);
    _trace.add('$_stage: AI 纠正 → $correction');
  }

  /// 必须经历至少一轮「复述 + 纠正」才允许确认理解。
  void confirmUnderstanding() {
    if (_stage != 'summary' && _stage != 'remediation') {
      throw ValidationError('确认理解只能在总结 / 归因回路阶段，当前 $_stage');
    }
    if (_restatements.isEmpty || _corrections.isEmpty) {
      throw ValidationError('尚未经历「我复述 → AI 纠正」循环，不得确认理解');
    }
    _understandingConfirmed = true;
    _trace.add('$_stage: 理解确认');
    if (_stage == 'remediation') {
      _to('quiz', '归因回路收口 → 再测一遍');
    } else {
      _to('aiNote', '确认理解 → 生成个性化 AI 笔记');
    }
  }

  void generateAiNote(NoteDocument note) {
    _require('aiNote', '生成 AI 笔记');
    if (note.owner != 'ai' || !note.aiGenerated) {
      throw ValidationError('个性化 AI 笔记须 owner=ai 且 aiGenerated=true');
    }
    if (!_understandingConfirmed) {
      throw ValidationError('必须先确认理解才能生成 AI 笔记');
    }
    _aiNote = note;
    _to('reviewPlan', 'AI 笔记已生成 → 生成复习计划并纳入规划');
  }

  void generateReviewPlan(ReviewPlan review) {
    _require('reviewPlan', '生成复习计划');
    if (review.planId != plan.id) {
      throw ValidationError('复习计划必须纳入当前规划 ${plan.id}');
    }
    if (review.mode != 'fixed2') {
      throw ValidationError('复习计划必须是固定模式 2');
    }
    _reviewPlan = review;
    _to('done', '复习计划纳入规划，会话完成');
  }

  // ---------------------------------------------------------------- 复习闭环
  /// 固定模式 2，不可配、不可跳过。
  List<String> reviewSteps() => List<String>.from(ReviewPlan.fixedSteps);

  Never skipReview() =>
      throw ValidationError('复习闭环固定模式 2，不可跳过');

  Never configureReview(String mode) =>
      throw ValidationError('复习闭环固定模式 2，不可配置（尝试 $mode）');

  /// 碎片时段的复习态（下次学习前）。
  void startReviewOnly() {
    _require('resources', '开始复习');
    if (canStartNewContent) {
      // 整块时段也允许先复习，符合「下次学习前先复习上次内容」
    }
    _to('review', '复习闭环：${ReviewPlan.fixedSteps.join(' → ')}');
  }

  /// 复习默认只显示 AI 笔记 + 考前速查卡（信息克制），我的笔迹按需展开；
  /// T-106：简答题原文默认同样收起，复盘时按需展开回看。
  List<String> reviewVisibleNotes({
    bool expandMyNotes = false,
    bool expandShortAnswers = false,
  }) =>
      <String>[
        'aiNote',
        'examReminderCard',
        if (expandMyNotes) 'myNotes',
        if (expandShortAnswers && shortAnswers.isNotEmpty) 'shortAnswers',
      ];

  @override
  Map<String, dynamic> toJson() => {
        'plan': plan.toJson(),
        'initial': initial.toJson(),
        'stage': _stage,
        'trace': _trace,
        'resources': _resources,
        'restatements': _restatements,
        'corrections': _corrections,
        'weakPoints': _weakPoints.map((w) => w.toJson()).toList(),
        'noteBlocks': _noteBlocks,
        'quizScores': _quizScores,
        'quizAnswers': _quizAnswers.map((a) => a.toJson()).toList(),
        'scoreBreakdowns': _breakdowns.map((b) => b.toJson()).toList(),
        'shortAnswerBlocks': shortAnswerBlocks(),
        'recordedOnly': _recordedOnly,
        'objectiveScore': objectiveScore,
        'pretestSkipped': _pretestSkipped,
        'noteVisible': _noteVisible,
        'understandingConfirmed': _understandingConfirmed,
        'aiPending': _aiPending,
        'quizAttempts': _quizAttempts,
        'aiNote': _aiNote?.toJson(),
        'reviewPlan': _reviewPlan?.toJson(),
      };
}
