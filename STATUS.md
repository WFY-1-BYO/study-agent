# STATUS — study-agent v2.2.0

> 更新：2026-12-05　基线：main @ 4b8b9733

## 任务看板

| 任务 | 名称 | owner | 状态 | 门禁 |
|---|---|---|---|---|
| T-101 | 本地通知 / 精确闹钟 | DeepSeek | delivered | 15/15 + 回归通过 |
| T-102 | 每日摘要通知 | DeepSeek | delivered | 19/19 + 回归通过 |
| T-103 | 深链跳转 | DeepSeek | delivered | 11/11 + 回归通过 |
| T-104 | V2.3 UI/交互验收 | DeepSeek | delivered | 13/13 + 回归 590/590；web/assets 同步；CI APK 出包 |
| T-105 | Notein 导出 / PDF | DeepSeek | delivered | 13/13 + 回归 577/577 |
| T-106 | 短答不判分 | DeepSeek | delivered | 13/13 + 回归通过 |

## 文件归属

| 文件 | owner |
|---|---|
| `android/.../PlatformBridge.java`、`ReminderBridge.java`、`ReminderReceiver.java`、`ReminderRescheduleReceiver.java`、`lib/reminders.dart`、`test/tF20_reminders.dart` | T-101 |
| `lib/daily_summary.dart`、`test/tF21_daily_summary.dart` | T-102 |
| `android/.../LinkBridge.java`、`lib/app_links.dart`、`test/tF22_app_links.dart` | T-103 |
| `android/.../NoteBridge.java`、`lib/note_export.dart`、`test/tF24_note_export.dart` | T-105 |
| `lib/session.dart`（T-106 扩展）、`test/tF25_short_answer.dart` | T-106 |

## 当前门禁

- 功能测试文件：24
- 用例总数：577（通过 577 / 失败 0）
- 全量回归：ALL_GREEN
- Java：最小 Android stub 编译通过；真 SDK 编译与真机项（Y900 分屏 / vivo S7 降级）交 CI 与用户

## 备注

- T-101~T-106 此前仅在本地校验副本，从未入库；2026-12-05 经分支 `feat/t101-t106-backfill` + PR #1 补齐合并至 main。
- T-104 页面接线已完成（PB 探测层 + 三处入口），tF23 13/13；web 与 assets/index.html 逐字节同步；CI APK（run 47535932078）已产出。
