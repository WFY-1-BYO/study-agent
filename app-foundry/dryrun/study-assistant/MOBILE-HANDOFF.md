# MOBILE-HANDOFF · 新对话接续包

> 最后更新：2026-12-05 · 由 DSH 手机端按 `t-101` 仓库现状生成
> 改代码的每张卡合并前请回来更新 `STATUS.md`，过期文档比没有文档更糟。

## 0. 开场第一句（可直接复制）

> 读 `app-foundry/dryrun/study-assistant/MOBILE-HANDOFF.md` 和 `STATUS.md`，
> 我们在 study-agent 的 `t-101` 分支，下一张卡是 T-102。

再加一句更稳：先按 `START-HERE.md` 第 2 节把代码拉下来。

## 1. 现在在哪

| 分支 | 提交 | 说明 |
|---|---|---|
| `main` | `2ea9603` | v2.2.0 已交付，**不要再往上堆 V3 代码** |
| `t-101` | `b4881b1` | V3「提醒先行」开发线，3 个提交，从 v2.2.0 切出，**未合并** |
| `feat/v2.3-reminders` | 远端有，未本地核对 | 与本线的从属关系还没查清，动它之前先比对 |

`t-101` 上的三个提交：

1. `580243d` feat(T-101) 通知与精确闹钟（平台桥 + 提醒存储 + 测试）
2. `f25386f` feat(T-106) 短答不判分（元宝 patch）
3. `b4881b1` fix(ci) Gradle wrapper 8.0 → 8.9（AGP 8.7.2 最低要求）

## 2. 做了什么、没做什么

### T-101 通知与精确闹钟（15/15）

已做：

- `lib/reminders.dart`：`Reminder` 模型 + 字段校验（空 taskId / 非正 triggerAt / 非法 mode 抛 `ValidationError`）、`ReminderStore`（内存表 + `toPreferencesJson` 落盘序列化）
- Java 桥 `ReminderBridge`：`schedule` / `cancel` / `list` / `permission` / `requestPermission`
- 两个接收器：`ReminderReceiver`（到点触发）、`ReminderRescheduleReceiver`（`BOOT_COMPLETED` / `TIME_SET` / `TIMEZONE_CHANGED` / `MY_PACKAGE_REPLACED` 后重排）
- 权限声明：`POST_NOTIFICATIONS`、`SCHEDULE_EXACT_ALARM`、`USE_EXACT_ALARM`、`RECEIVE_BOOT_COMPLETED`、`WAKE_LOCK`、`VIBRATE`
- 精确闹钟失败降级：平台回填 `exact=false`，Dart 侧记录真实状态，不假装精确

**没做**（PRD R3 还剩）：

- 通知上的三个按钮「完成 / 推迟 10 分钟 / 推迟到明早」
- 推迟最多 3 次、第 4 次只剩「完成」的上限
- 点通知主体进任务详情

`ReminderReceiver` 现在只处理 `ACTION_FIRE`，别把 R3 当成已完成。

### T-106 短答不判分（13/13）

- 75% 达标只算客观题：`score = 客观题答对分 / 客观题总分`
- 简答题只记录原文，不判对错、不计分
- 简答原文默认收起，复盘时按需展开
- 不改 `.studypack` 14 实体，简答记录只活在 `SessionEngine` 运行态

## 3. 红线

1. **`t-101` 没在 vivo S7 / Y900 上验收前，不合并 `main`。**
2. **不引第三方依赖**：`lib/` 只用 `dart:core` / `dart:convert` / `dart:io`，没有 pubspec。
3. **不删、不放宽断言**：F1–F18 的 494 条断言一条都不能少。
4. **不假装成功**：调度失败、权限缺失、AI 失败都要可见（R7「不静默失败」）。
5. **Key 不进日志、不进导出包**（AES-GCM 密文本机隔离）。
6. **教学区不能用电子设备** —— 所以打印形态是需求，不是锦上添花。

## 4. 工程约定

1. 测试基座是 `test/framework.dart` 的零依赖 `Harness`：`h.group(...)` / `h.test(...)` / `h.eq` / `h.isTrue` / `h.throwsValidation`。新文件放 `test/tFxx_*.dart` 即被 `run_all` 自动纳入，不用改 `run_all.dart`。
2. 一卡一测一提交：功能测试绿 → 全量回归绿 → 才进下一张。
3. **双份实现要同步**：纯 Dart 内核（`lib/`）和网页单文件（`web/index.html`）是两套代码。改交互必须两边都改，并跑 `tF15`（CDP 真实点击）与 `tF19`（重构门禁）。
4. **APK 内置界面与 `web/index.html` 必须逐字节一致**：`android/app/src/main/assets/index.html` 是它的拷贝。
5. 文档 `docs/*.md` 是源，PDF/HTML 是交付（`python3.11 tools/build_docs.py`），用户端打不开 md。
6. 原本的规矩是「代码进 git，文档只传最终版」；这次把交接文档放进仓库，是因为**新对话要靠它接续**——属于你点名要求的例外。

## 5. 用户的做事方式（照着做）

- **一次只问一个问题**，并告诉他「后面还剩几个问题」。
- 提问前**先复述自己的理解**，确认无误再动手写。
- **每个操作都要有可见反馈**，静态说明书不算验收。
- **别拿本地环境当借口**：云端能编就必须给出真能装的 APK。
- 成品/安装包**直接放在对话里**，不要让他去翻链接。
- 看需求要**往框架层归纳**：举例、选项、可选环节，不能当成指定、必选、二选一。
- 测试要**测真实产品**（点得动、AI 调得通、失败如实报错），只测内部规则函数不算通过。

## 6. 已知坑

| # | 坑 | 症状 | 解法 |
|---|---|---|---|
| 1 | 克隆的 fetch 只跟踪 main | `git checkout t-101` 说找不到 | `git fetch origin t-101:t-101`，或 `git remote set-branches origin '*'` |
| 2 | CI 只在 push 到 **main** 且改到 `android/**` 时触发 | 推 `t-101` 不出包 | 去 Actions 手动 `workflow_dispatch` |
| 3 | 双份实现 | Dart 单测全绿但界面还是错 | 同步改 `web/index.html` + 跑 tF15 |
| 4 | README 数字过期 | 写着 19 文件 / 506 用例 | 实际 21 个测试文件、519 处 `h.test` 声明 |
| 5 | 数字口径不同 | 拿 519 当回归数对不上 | 门禁报的 532/534 是按断言累计，`h.test` 数是静态用例数，别混 |
| 6 | 只有 node 没 dart 的机器 | 误以为测试通过 | 明确说「本机无法复跑」，别编数字 |
| 7 | `DATE_CHANGED` 没接 | 跨天后每日总览不重排（R6 要求） | T-102 里补 |
| 8 | 远端 `feat/v2.3-reminders` 关系不明 | 可能被覆盖或分叉 | 动它前先 `git log` 比对 |

## 7. 真机验收清单（PRD 增补 §5，A1–A8）

| # | 验收项 | 代码现状 | 现在能测吗 |
|---|---|---|---|
| A1 | 关 App + 锁屏，到点 60 秒内收到 | 桥接已接精确闹钟 | **能** |
| A2 | 通知点「完成」→ 重开 App 已勾选 | 通知按钮未做 | 不能，等 R3 补 |
| A3 | 「推迟 10 分钟」→ 3 次后不再给按钮 | 未做 | 不能 |
| A4 | 重启后 24 小时内提醒仍触发 | `ReminderRescheduleReceiver` 已接 | **能** |
| A5 | 小组件显示下一件事、点＋ 15 秒记完 | R5 未做 | 不能 |
| A6 | 撤通知权限 → App 内红条 + 一键跳设置 | 桥接有 `permission()`，红条待核 | 部分，先核界面 |
| A7 | 改系统时间/时区 → 按新时间触发、不重复不丢 | 已接 `TIME_SET` / `TIMEZONE_CHANGED` | **能** |
| A8 | 连续 3 天真实使用无漏提醒 | 依赖 A1–A4 | 最后做 |

**能上真机的只有 A1 / A4 / A7。** 先把这三条在两台设备上跑通，再谈合并。

两台设备：**vivo S7**（6.44" / 2400×1080 / Android 10 · 国产 ROM 管得严，重点测自启动与电池白名单）、**联想拯救者 Y900 13"**（约 3840×2560 / 144Hz / Android 16）。

## 8. 下一张卡 T-102 每日摘要

规格在 `docs/V3_提醒先行_PRD增补.md` R4「每日总览」：

- 默认 **07:00** 一条「今天要做什么」：未完成事项，按时间排序
- 默认 **21:30** 一条「今天还没做完」
- 时间可改、两条可单独关
- **内容为空就不发**，不制造噪音

开工前需要用户拍板（一次问一个）：

1. 07:00 / 21:30 沿用 PRD §8 的默认值？
2. 复用提醒的同一个通知渠道，还是给每日总览单独开渠道？
3. 两条通知的文案定稿。

落点建议：新增 `lib/digest.dart`（纯 Dart 组装内容 + 测试），Android 侧用 `AlarmManager` 每日重排，并补 `DATE_CHANGED` 接收器；测试新建 `test/tF21_digest.dart`，`run_all` 自动纳入。

## 9. 这份文档怎么维护

- 每张卡合并前更新 `STATUS.md`；**过期文档比没有文档更糟**。
- 改完跑一次自检（装了 `project-handoff` 技能时可用）：`node ~/.dsh/skills/project-handoff/scripts/check-handoff.mjs . app-foundry/dryrun/study-assistant/*.md`
  它逐个校验文档里反引号包着的路径是否存在、**是否已入库**——「本地有、git 里没有」正是这套交接最容易断的地方。
