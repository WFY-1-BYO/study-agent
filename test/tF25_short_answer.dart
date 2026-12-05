/// F25 · 简答题只记录不判分（T-106）。
/// 单独运行：dart test/tF25_short_answer.dart
import 'framework.dart';
import '../lib/models.dart';
import '../lib/session.dart';

Plan _plan({double passLine = 0.75, double quantTarget = 0.75}) => Plan(
      id: 'P-1', goal: '精进基本不等式', quantTarget: quantTarget,
      passLine: passLine, deadlineDays: 15, startMode: 'immediate',
      createdDate: '2026-11-14',
    );

Session _session() => Session(
      id: 'SE-1', planId: 'P-1', slotId: 'T3-2026-11-14',
      capacityMinutes: 60, pretestSkipped: true,
    );

SessionEngine _engineAtQuiz() {
  final e = SessionEngine(plan: _plan(), initial: _session());
  e.start();
  e.finishStudy();
  return e;
}

WeakPoint _wp(String id) => WeakPoint(
      id: id, anchorId: 'A::$id',
      knowledgeNodeId: 'RJ-A-BX1-CH2-2.2-EQ',
      axisKnowledge: 'condition', axisGaokao: 'deRoutine',
      axisFeynman: 'fakeUnderstanding', severity: 4,
      evidence: ['第 1 题'],
      reminderLine: '先问等号取不取得到',
    );

QuizAnswer _objective(String id, bool correct,
        {double points = 10.0, String text = ''}) =>
    QuizAnswer(
      questionId: id,
      type: quizTypeObjective,
      prompt: '客观题 $id',
      text: text.isEmpty ? (correct ? '选 A' : '选 B') : text,
      points: points,
      correct: correct,
    );

/// short 故意允许乱标 correct / 虚高 points：契约要求它们一律被忽略。
QuizAnswer _short(String id, String text,
        {double points = 12.0, bool correct = true}) =>
    QuizAnswer(
      questionId: id,
      type: quizTypeShort,
      prompt: '简答题 $id',
      text: text,
      points: points,
      correct: correct,
    );

/// 验收样本：10 道客观题（8 对 2 错）+ 2 道简答题。
List<QuizAnswer> _mix({
  String shortText = '乱写一通：今天天气不错',
  double shortPoints = 12.0,
  bool shortCorrect = true,
}) =>
    <QuizAnswer>[
      for (var i = 1; i <= 10; i++) _objective('Q$i', i <= 8),
      _short('S1', shortText, points: shortPoints, correct: shortCorrect),
      _short('S2', '第二问随便写写',
          points: shortPoints, correct: shortCorrect),
    ];

void _near(Harness h, double actual, double expected, [String msg = '']) =>
    h.ok((actual - expected).abs() < 1e-9,
        msg.isEmpty ? '期望 ≈ $expected，实际 $actual' : msg);

void runF25(Harness h) {
  h.group('F25 验收① score = 客观题答对分 / 客观题总分', () {
    h.test('10 客观（8 对）+ 2 简答 → 80/100 = 0.8，简答 24 分不进分母', () {
      final b = computeObjectiveScore(_mix());
      h.eq(b.objectiveCount, 10);
      h.eq(b.shortCount, 2);
      h.eq(b.objectiveTotalPoints, 100.0, '简答 24 分不得进分母');
      h.eq(b.objectiveAwardedPoints, 80.0);
      h.isFalse(b.recordedOnly);
      _near(h, b.score!, 0.8);
      h.eq(b.toJson()['objectiveTotalPoints'], 100.0);
    });
    h.test('short：graded=false、awardedPoints=0；objective：graded=true', () {
      final s = _short('S1', '乱写');
      h.isFalse(s.graded);
      h.isTrue(s.isShort);
      h.eq(s.awardedPoints, 0.0);
      h.eq(s.toJson()['graded'], false);
      h.eq(s.toJson()['awardedPoints'], 0.0);
      h.isTrue(_objective('Q1', true).graded);
      h.eq(_objective('Q1', true).awardedPoints, 10.0);
      h.eq(_objective('Q1', false).awardedPoints, 0.0);
    });
  });

  h.group('F25 验收② 状态机：8 对 → 80% 判达标', () {
    h.test('逐题提交后按 0.8 进 summary，简答只被记录', () {
      final e = _engineAtQuiz();
      e.submitQuizAnswers(_mix());
      h.eq(e.stage, 'summary');
      _near(h, e.objectiveScore!, 0.8);
      h.eq(e.quizScores.length, 1);
      _near(h, e.quizScores.last, 0.8);
      h.eq(e.quizAttempts, 1);
      h.isFalse(e.recordedOnly);
      h.eq(e.quizAnswers.length, 12);
      h.eq(e.shortAnswers.length, 2);
      final b = e.lastBreakdown!;
      h.eq(b.objectiveTotalPoints, 100.0);
      h.eq(b.objectiveAwardedPoints, 80.0);
      h.eq(b.shortCount, 2);
      h.contains(e.trace.join('|'), '简答未计入分母');
      h.contains(e.trace.join('|'), '→ 达标');
    });
    h.test('通过线仍取 plan.passLine（双层 75% 分离不被破坏）', () {
      final e = SessionEngine(
          plan: _plan(passLine: 0.85), initial: _session());
      e.start();
      e.finishStudy();
      e.submitQuizAnswers(_mix()); // 0.8 < 0.85
      h.eq(e.stage, 'attribution');
      h.eq(e.plan.quantTarget, 0.75, '规划目标线不因此改变');
      _near(h, e.objectiveScore!, 0.8);
    });
  });

  h.group('F25 验收③ 简答乱写不影响判分', () {
    h.test('内容 / correct / 满分如何乱标，score 恒为 0.8', () {
      final variants = <List<QuizAnswer>>[
        _mix(),
        _mix(shortText: '完全正确的满分答案，写得非常漂亮',
            shortPoints: 999.0, shortCorrect: true),
        _mix(shortText: '', shortPoints: 0.0, shortCorrect: false),
        _mix(shortText: List.filled(200, 'x').join(),
            shortPoints: 7.0, shortCorrect: false),
      ];
      for (final answers in variants) {
        final b = computeObjectiveScore(answers);
        h.eq(b.objectiveTotalPoints, 100.0);
        h.eq(b.objectiveAwardedPoints, 80.0);
        _near(h, b.score!, 0.8, '简答乱写不得改变客观题正确率');
      }
      final e1 = _engineAtQuiz();
      e1.submitQuizAnswers(variants[1]);
      h.eq(e1.stage, 'summary');
      _near(h, e1.objectiveScore!, 0.8);
    });
    h.test('纯客观题（无简答）同样按 8/10 = 0.8', () {
      final pure = <QuizAnswer>[
        for (var i = 1; i <= 10; i++) _objective('P$i', i <= 8),
      ];
      final b = computeObjectiveScore(pure);
      h.eq(b.shortCount, 0);
      h.isFalse(b.recordedOnly);
      _near(h, b.score!, 0.8);
    });
  });

  h.group('F25 验收④ 全是简答 → recordedOnly，不判达标，进复盘', () {
    h.test('recordedOnly=true / score 为 null / 不产生测验成绩', () {
      final e = _engineAtQuiz();
      e.submitQuizAnswers([
        _short('S1', '第一问：我觉得一正二定三相等', points: 12.0),
        _short('S2', '第二问随便写写', points: 8.0, correct: false),
      ]);
      h.isTrue(e.recordedOnly);
      h.isNull(e.objectiveScore);
      h.eq(e.quizScores.length, 0);
      h.eq(e.quizAttempts, 0);
      h.eq(e.stage, 'review');
      final t = e.trace.join('|');
      h.isFalse(t.contains('→ 达标'), '不得进入达标分支');
      h.isFalse(t.contains('→ 未达标'), '不得进入未达标分支');
      h.contains(t, 'recordedOnly=true');
      h.eq(e.reviewSteps().length, 5, '复习闭环固定模式 2 仍在');
    });
    h.test('简答原文进复盘 / 笔记，可读回且不改 .studypack 实体', () {
      final e = _engineAtQuiz();
      e.submitQuizAnswers([
        _short('S1', '第一问：一正二定三相等'),
        _short('S2', '第二问随便写写'),
      ]);
      h.eq(e.shortAnswers.length, 2);
      h.contains(e.shortAnswers.map((a) => a.text).join('|'), '随便写写');
      h.isFalse(e.reviewVisibleNotes().contains('shortAnswers'),
          '默认信息克制');
      h.isTrue(
          e.reviewVisibleNotes(expandShortAnswers: true)
              .contains('shortAnswers'),
          '复盘按需展开');
      final blocks = e.shortAnswerBlocks();
      h.eq(blocks.length, 2);
      h.contains(blocks.join('|'), '随便写写');
      h.contains(blocks.join('|'), 'graded=false');
      final j = e.toJson();
      h.eq(j['recordedOnly'], true);
      h.isNull(j['objectiveScore']);
      h.contains((j['shortAnswerBlocks'] as List).join('|'), '随便写写');
      final s = e.currentSession();
      h.eq(s.stage, 'review', 'Session 实体 stage 仍是合法枚举');
      h.isNull(s.quizScore, '不落任何判分成绩');
    });
  });

  h.group('F25 验收⑤ 简答内容可在复盘 / 笔记回看', () {
    h.test('可写入笔记块、序列化可回看，显隐不删数据', () {
      final e = _engineAtQuiz();
      e.submitQuizAnswers(_mix());
      final blocks = e.shortAnswerBlocks();
      h.eq(blocks.length, 2);
      e.addNoteBlock(blocks.join('\n'));
      h.eq(e.noteBlocks.length, 1);
      h.contains(e.noteBlocks.join('|'), '乱写一通：今天天气不错');
      e.toggleNote(false);
      h.isFalse(e.noteVisible);
      h.eq(e.noteBlocks.length, 1, '显隐只影响渲染');
      h.eq(e.shortAnswers.length, 2, '简答记录不因显隐丢失');
      final j = e.toJson();
      h.eq((j['quizAnswers'] as List).length, 12);
      h.contains(
          (j['quizAnswers'] as List)
              .map((x) => x['text'].toString())
              .join('|'),
          '乱写一通：今天天气不错');
      h.eq((j['shortAnswerBlocks'] as List).length, 2);
      h.eq((j['scoreBreakdowns'] as List).length, 1);
      h.eq(j['recordedOnly'], false);
    });
  });

  h.group('F25 验收⑥ 非法入参与错误阶段', () {
    h.test('空列表 / 非法类型 / 非法分值 / 空题号一律 ValidationError', () {
      h.throwsValidation(() => computeObjectiveScore([]));
      h.throwsValidation(
          () => QuizAnswer(questionId: 'X', type: 'essay', text: 'x'));
      h.throwsValidation(
          () => QuizAnswer(questionId: '', type: quizTypeObjective));
      h.throwsValidation(() => QuizAnswer(
          questionId: 'X', type: quizTypeObjective, points: -1));
      h.throwsValidation(() => QuizAnswer(
          questionId: 'X', type: quizTypeObjective, points: 0));
    });
    h.test('非 quiz 阶段提交逐题作答被拒绝，且失败不改变阶段', () {
      final e = SessionEngine(plan: _plan(), initial: _session());
      h.throwsValidation(
          () => e.submitQuizAnswers([_objective('Q1', true)]),
          'resources 阶段');
      e.start();
      h.throwsValidation(
          () => e.submitQuizAnswers([_objective('Q1', true)]),
          'study 阶段');
      h.eq(e.stage, 'study');
    });
  });

  h.group('F25 验收⑦ 旧 API 未回归（F8 旧断言不删、不放宽）', () {
    h.test('submitQuizScore 的达标 / 未达标 / 越界行为保持原样', () {
      final a = _engineAtQuiz();
      a.submitQuizScore(0.8);
      h.eq(a.stage, 'summary');
      h.eq(a.quizAttempts, 1);
      h.eq(a.quizScores.length, 1);
      h.isFalse(a.recordedOnly);
      h.eq(a.shortAnswers.length, 0);
      final b = _engineAtQuiz();
      b.submitQuizScore(0.62);
      h.eq(b.stage, 'attribution');
      final c = _engineAtQuiz();
      h.throwsValidation(() => c.submitQuizScore(1.5));
      h.throwsValidation(() => c.submitQuizScore(-0.1));
      h.eq(c.stage, 'quiz');
    });
    h.test('归因回路后再测：多轮明细按轮保留，objectiveScore 取最后一轮', () {
      final e = _engineAtQuiz();
      e.submitQuizAnswers([
        for (var i = 1; i <= 5; i++) _objective('R1-Q$i', i <= 2),
      ]); // 0.4 → attribution
      h.eq(e.stage, 'attribution');
      e.attribute(_wp('W-1'));
      e.addRestatement('我复述我的理解');
      e.aiCorrect('AI 纠正：先问等号取不取得到');
      e.confirmUnderstanding();
      h.eq(e.stage, 'quiz');
      e.submitQuizAnswers(<QuizAnswer>[
        for (var i = 1; i <= 10; i++) _objective('R2-Q$i', i <= 8),
        _short('R2-S1', '复盘：一正二定三相等'),
      ]);
      h.eq(e.stage, 'summary');
      h.eq(e.scoreBreakdowns.length, 2);
      _near(h, e.objectiveScore!, 0.8);
      h.eq(e.quizAttempts, 2);
      h.eq(e.shortAnswers.length, 1);
    });
  });
}

void main() {
  final h = Harness();
  runF25(h);
  h.report();
}
