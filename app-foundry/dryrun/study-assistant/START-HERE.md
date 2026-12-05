# START-HERE · 手机端接手指南

> 给「同一个人、新开一个对话、可能在另一台设备上」用的。
> 读完这三份就能接着干，不需要再问一遍背景。

| 项 | 值 |
|---|---|
| 分支 | `t-101`（`b4881b1`） |
| 下一张卡 | **T-102 每日摘要**（= PRD 增补 R4「每日总览」） |
| 状态 | T-101 / T-106 代码已提交，CI 出过 APK，**真机未验收** |
| 主线 | `main` 停在 v2.2.0（`2ea9603`），**先不要合并** |

## 1. 读的顺序

| 顺序 | 文件 | 读完你应该知道 |
|---|---|---|
| 1 | 本文件 | 环境、命令、目录地图（5 分钟） |
| 2 | `MOBILE-HANDOFF.md` | 做到哪、红线、已知坑（5 分钟） |
| 3 | `STATUS.md` | 每张卡的状态与证据 |

要深挖再读，别一次全读：

- `docs/V3_提醒先行_PRD增补.md` —— **当前 V3 线的规格真源**（R1–R7 规格 + A1–A8 验收）
- `docs/产品需求文档_PRD.md` —— 建设蓝图，后续开发以它为准
- `docs/我的要求_全对话整理.md` —— 用户要求原件，与蓝图冲突时以**它**为准

## 2. 三条命令

```bash
git clone https://github.com/WFY-1-BYO/study-agent.git
cd study-agent
git checkout t-101
```

克隆卡住、或 checkout 说找不到分支：

```bash
git fetch origin t-101:t-101 && git checkout t-101
```

## 3. 环境

| 要做什么 | 需要 | 命令 |
|---|---|---|
| 只读代码 | 无 | — |
| 全量回归 | dart SDK ≥3 | `dart test/run_all.dart` |
| 单个功能 | dart SDK ≥3 | `dart test/tF20_reminders.dart` |
| 交互门禁 | dart + **node** | 由 `run_all` 自动带起（tF15 / tF19 调 node） |
| 本地出 APK | JDK 17 + Android SDK 34 | `cd android && ./gradlew assembleDebug` |
| 云端出 APK | GitHub Actions | 手动触发 `.github/workflows/build-apk.yml` |
| 重出 PDF/HTML | python3.11 | `python3.11 tools/build_docs.py` |

工程是**纯 Dart 内核 + WebView 容器**：没有 `pubspec.yaml`、没有 `package.json`、零第三方依赖。
不要去找 `flutter pub get`，也不要引第三方包（会打破「零依赖门禁」）。

## 4. 目录地图

| 路径 | 是什么 |
|---|---|
| `lib/` | 纯 Dart 内核，19 个模块（models / tasks / plans / session / reminders / studypack / storage / ai / ui …） |
| `test/` | 21 个 `tF*.dart` + `framework.dart`（零依赖测试基座）+ `run_all.dart`（自动发现并汇总） |
| `web/index.html` | 可交互 App 的**单文件真源**（约 96 KB），与 Dart 内核是**两套实现**，见坑 3 |
| `web/spec.html` | 规格基准页，`tools/gen_viewer.dart` 生成，给 F14 契约断言用 |
| `android/` | WebView 壳 + 四个 Java 桥：`PlatformBridge` / `AiBridge` / `ReminderBridge` / `StudyAgentFileProvider` |
| `android/app/src/main/java/.../Reminder*.java` | T-101 的提醒落点：`ReminderReceiver`（到点）、`ReminderRescheduleReceiver`（重启/改时间重排） |
| `tools/*.mjs` | CDP 驱动的交互 / 重构检查（tF15 / tF19 直接调） |
| `docs/` | PRD、要求原件、双端样式、测试与交互报告；`*.md` 是源，PDF/HTML 是交付 |
| `design/` | 千问定稿的视觉真源 |

## 5. 铁律（详版见 `MOBILE-HANDOFF.md`）

1. 一张卡**先写测试、跑过**，才进下一张。
2. 断言**只增不减**，不允许为过关放宽。
3. `t-101` 没在 vivo S7 / Y900 上验收前，**不合并 main**。
4. APK 要真能装，Release 要真建，成品直接给用户。
5. 代码进 git；文档只传最终版。
