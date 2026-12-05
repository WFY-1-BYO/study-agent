package com.studyagent.app;

import android.app.Activity;
import android.app.AlarmManager;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.os.Build;
import android.provider.Settings;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.Map;

/**
 * T-101 · 提醒与精确闹钟原生桥。
 *
 * 对外（JS）：
 *   PlatformBridge.reminders.schedule({ taskId, title, body, triggerAt, mode })
 *   PlatformBridge.reminders.cancel(taskId)
 *   PlatformBridge.reminders.list()
 *   PlatformBridge.reminders.permission()
 *   PlatformBridge.reminders.requestPermission()
 *
 * 存储：SharedPreferences 名为 reminders，key = "reminder.<taskId>"，
 *       value = JSON 字符串（taskId/title/body/triggerAt/mode/exact）。
 *       同 taskId 只保留一份。
 *
 * 排程：API 31+ 且 canScheduleExactAlarms() 为真 → setExactAndAllowWhileIdle，
 *       否则退化为 setAndAllowWhileIdle 并在返回中给 EXACT_ALARM_DENIED。
 *
 * 生命周期：由 ReminderRescheduleReceiver 在 开机 / 时区 / 时间修改 /
 *           应用升级 后调用 rescheduleAll 重排。
 *
 * 约束：minSdk 23；不新增第三方依赖；不触碰 .studypack 14 实体。
 */
public class ReminderBridge {

    static final String PREFS = "reminders";
    static final String KEY_PREFIX = "reminder.";
    static final String ACTION_FIRE = "com.studyagent.app.REMINDER";

    static final String CHANNEL_VIBRATION = "sa_reminder_vibration";
    static final String CHANNEL_SOUND = "sa_reminder_sound";
    static final String CHANNEL_SILENT = "sa_reminder_silent";

    private final Context context;
    @SuppressWarnings("unused")
    private final WebView webView;

    ReminderBridge(Context context, WebView webView) {
        this.context = context;
        this.webView = webView;
        ensureChannels();
    }

    // ---------------------------------------------------------------- 对外

    @JavascriptInterface
    public String schedule(String payloadJson) {
        try {
            JSONObject req = new JSONObject(payloadJson == null ? "{}" : payloadJson);
            String taskId = req.optString("taskId", "");
            if (taskId.isEmpty()) return err("taskId 必填");

            String title = req.optString("title", "学习提醒");
            String body = req.optString("body", "");
            long triggerAt = req.optLong("triggerAt", 0L);
            String mode = req.optString("mode", "vibration");

            if (triggerAt <= 0) return err("triggerAt 必填且为正毫秒时间戳");
            if (triggerAt <= System.currentTimeMillis()) return err("triggerAt 已过期");
            if (!"vibration".equals(mode) && !"sound".equals(mode) && !"none".equals(mode)) {
                return err("mode 非法：" + mode);
            }

            AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
            if (am == null) return err("AlarmManager 不可用");

            boolean exact = isExactAllowed(am);
            PendingIntent pi = buildFireIntent(context, taskId, title, body, mode);
            if (pi == null) return err("PendingIntent 构建失败");

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                if (exact) {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi);
                } else {
                    am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi);
                }
            } else {
                // minSdk 23 已覆盖 M+，此处仅形式兼容。
                am.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pi);
                exact = true;
            }

            JSONObject stored = new JSONObject();
            stored.put("taskId", taskId);
            stored.put("title", title);
            stored.put("body", body);
            stored.put("triggerAt", triggerAt);
            stored.put("mode", mode);
            stored.put("exact", exact);
            prefs().edit().putString(KEY_PREFIX + taskId, stored.toString()).apply();

            JSONObject res = new JSONObject();
            res.put("ok", true);
            res.put("taskId", taskId);
            res.put("exact", exact);
            if (!exact) res.put("reason", "EXACT_ALARM_DENIED");
            return res.toString();
        } catch (Exception e) {
            return err("schedule 失败：" + e.getClass().getSimpleName() + " " + e.getMessage());
        }
    }

    @JavascriptInterface
    public String cancel(String taskId) {
        try {
            if (taskId == null || taskId.isEmpty()) return err("taskId 必填");
            prefs().edit().remove(KEY_PREFIX + taskId).apply();
            AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
            PendingIntent pi = existingFireIntent(context, taskId);
            if (am != null && pi != null) am.cancel(pi);
            JSONObject res = new JSONObject();
            res.put("ok", true);
            return res.toString();
        } catch (Exception e) {
            return err("cancel 失败：" + e.getMessage());
        }
    }

    @JavascriptInterface
    public String list() {
        try {
            JSONArray arr = new JSONArray();
            for (Map.Entry<String, ?> e : prefs().getAll().entrySet()) {
                if (!e.getKey().startsWith(KEY_PREFIX)) continue;
                Object v = e.getValue();
                if (!(v instanceof String)) continue;
                try {
                    arr.put(new JSONObject((String) v));
                } catch (Exception ignored) { /* 跳过损坏条目 */ }
            }
            JSONObject res = new JSONObject();
            res.put("ok", true);
            res.put("reminders", arr);
            return res.toString();
        } catch (Exception e) {
            return err("list 失败：" + e.getMessage());
        }
    }

    @JavascriptInterface
    public String permission() {
        try {
            boolean exact = true;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                AlarmManager am = (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
                exact = am != null && am.canScheduleExactAlarms();
            }
            JSONObject res = new JSONObject();
            res.put("ok", true);
            res.put("exact", exact);
            res.put("notifications", notificationsEnabled());
            return res.toString();
        } catch (Exception e) {
            return err("permission 失败：" + e.getMessage());
        }
    }

    @JavascriptInterface
    public String requestPermission() {
        // WebView 内无法弹系统权限对话框；跳转设置页（精确闹钟）+ 由 Activity 侧
        // 在启动时请求 POST_NOTIFICATIONS。
        if (context instanceof Activity && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                Activity a = (Activity) context;
                Intent i = new Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM);
                i.setData(Uri.parse("package:" + a.getPackageName()));
                a.startActivity(i);
            } catch (Throwable ignored) { /* 部分 ROM 无此 Intent */ }
        }
        return permission();
    }

    // ---------------------------------------------------------------- 重排

    /** 开机 / 时区 / 时间修改 / 升级后由 ReminderRescheduleReceiver 调用。 */
    static void rescheduleAll(Context ctx) {
        try {
            SharedPreferences sp = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            AlarmManager am = (AlarmManager) ctx.getSystemService(Context.ALARM_SERVICE);
            if (am == null) return;

            boolean exact = true;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                exact = am.canScheduleExactAlarms();
            }

            long now = System.currentTimeMillis();
            for (Map.Entry<String, ?> e : sp.getAll().entrySet()) {
                if (!e.getKey().startsWith(KEY_PREFIX)) continue;
                Object v = e.getValue();
                if (!(v instanceof String)) continue;
                JSONObject o;
                try {
                    o = new JSONObject((String) v);
                } catch (Exception ex) {
                    sp.edit().remove(e.getKey()).apply();
                    continue;
                }

                long triggerAt = o.optLong("triggerAt", 0L);
                if (triggerAt <= now) {
                    // 过期：删掉，避免堆积。
                    sp.edit().remove(e.getKey()).apply();
                    continue;
                }

                String taskId = o.optString("taskId", "");
                if (taskId.isEmpty()) {
                    sp.edit().remove(e.getKey()).apply();
                    continue;
                }
                String title = o.optString("title", "学习提醒");
                String body = o.optString("body", "");
                String mode = o.optString("mode", "vibration");

                PendingIntent pi = buildFireIntent(ctx, taskId, title, body, mode);
                if (pi == null) continue;

                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                    if (exact) {
                        am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi);
                    } else {
                        am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, triggerAt, pi);
                    }
                } else {
                    am.setExact(AlarmManager.RTC_WAKEUP, triggerAt, pi);
                }
            }
        } catch (Throwable ignored) { /* 重排失败绝不崩 App */ }
    }

    // ---------------------------------------------------------------- 内部

    private SharedPreferences prefs() {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    private static boolean isExactAllowed(AlarmManager am) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                return am.canScheduleExactAlarms();
            } catch (Throwable t) {
                return false;
            }
        }
        return true;
    }

    private static int piFlagsImmutableUpdate() {
        int flags = PendingIntent.FLAG_UPDATE_CURRENT;
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags |= PendingIntent.FLAG_IMMUTABLE;
        }
        return flags;
    }

    private static PendingIntent buildFireIntent(Context ctx, String taskId,
                                                 String title, String body, String mode) {
        try {
            Intent intent = new Intent(ctx, ReminderReceiver.class);
            intent.setAction(ACTION_FIRE);
            intent.putExtra("taskId", taskId);
            intent.putExtra("title", title);
            intent.putExtra("body", body);
            intent.putExtra("mode", mode);
            // 同 taskId → 同 requestCode → 覆盖前一个 PendingIntent。
            return PendingIntent.getBroadcast(ctx, taskId.hashCode(), intent, piFlagsImmutableUpdate());
        } catch (Throwable t) {
            return null;
        }
    }

    private static PendingIntent existingFireIntent(Context ctx, String taskId) {
        try {
            Intent intent = new Intent(ctx, ReminderReceiver.class);
            intent.setAction(ACTION_FIRE);
            int flags = PendingIntent.FLAG_NO_CREATE;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                flags |= PendingIntent.FLAG_IMMUTABLE;
            }
            return PendingIntent.getBroadcast(ctx, taskId.hashCode(), intent, flags);
        } catch (Throwable t) {
            return null;
        }
    }

    private void ensureChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        NotificationManager nm = context.getSystemService(NotificationManager.class);
        if (nm == null) return;

        NotificationChannel vib = new NotificationChannel(
                CHANNEL_VIBRATION, "提醒 · 振动", NotificationManager.IMPORTANCE_HIGH);
        vib.enableVibration(true);
        vib.setVibrationPattern(new long[]{0, 400, 200, 400});
        vib.setSound(null, null);
        nm.createNotificationChannel(vib);

        NotificationChannel snd = new NotificationChannel(
                CHANNEL_SOUND, "提醒 · 声音", NotificationManager.IMPORTANCE_HIGH);
        snd.enableVibration(false);
        snd.setSound(android.provider.Settings.System.DEFAULT_NOTIFICATION_URI, null);
        nm.createNotificationChannel(snd);

        NotificationChannel sil = new NotificationChannel(
                CHANNEL_SILENT, "提醒 · 静默", NotificationManager.IMPORTANCE_LOW);
        sil.enableVibration(false);
        sil.setSound(null, null);
        nm.createNotificationChannel(sil);
    }

    private boolean notificationsEnabled() {
        try {
            NotificationManager nm = (NotificationManager)
                    context.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm == null) return false;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                return nm.areNotificationsEnabled();
            }
            return true;
        } catch (Throwable t) {
            return false;
        }
    }

    private static String err(String msg) {
        try {
            JSONObject o = new JSONObject();
            o.put("ok", false);
            o.put("error", msg);
            return o.toString();
        } catch (Exception e) {
            return "{\"ok\":false,\"error\":\"err\"}";
        }
    }
}
