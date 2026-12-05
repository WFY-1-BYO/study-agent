package com.studyagent.app;

import android.app.Notification;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.media.AudioManager;
import android.os.Build;

/**
 * T-101 · 闹钟触发端。
 *
 * 收到 ReminderBridge.ACTION_FIRE 后：
 *   1) 读 mode，结合设备铃声模式决定实际渠道；
 *   2) 用对应 NotificationChannel / Notification.Builder 弹出通知；
 *   3) 从 SharedPreferences 中移除该 taskId（一次性提醒）。
 *
 * 静音模式（RINGER_MODE_SILENT）强制走静默渠道 —— 验收项「静音模式无声音无振动」。
 */
public class ReminderReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        String taskId = intent.getStringExtra("taskId");
        if (taskId == null || taskId.isEmpty()) return;
        String title = intent.getStringExtra("title");
        String body = intent.getStringExtra("body");
        String mode = intent.getStringExtra("mode");

        show(context, taskId, title, body, mode);

        // 一次性：触发后从存储移除，避免开机重排时再弹一次。
        try {
            context.getSharedPreferences(ReminderBridge.PREFS, Context.MODE_PRIVATE)
                    .edit().remove(ReminderBridge.KEY_PREFIX + taskId).apply();
        } catch (Throwable ignored) { }
    }

    private void show(Context ctx, String taskId, String title, String body, String mode) {
        try {
            String effectiveMode = effectiveMode(ctx, mode);
            NotificationManager nm = (NotificationManager)
                    ctx.getSystemService(Context.NOTIFICATION_SERVICE);
            if (nm == null) return;

            Intent open = new Intent(ctx, MainActivity.class);
            open.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP);
            int piFlags = PendingIntent.FLAG_UPDATE_CURRENT;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                piFlags |= PendingIntent.FLAG_IMMUTABLE;
            }
            PendingIntent contentIntent = PendingIntent.getActivity(
                    ctx, taskId.hashCode(), open, piFlags);

            Notification.Builder b;
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                b = new Notification.Builder(ctx, channelFor(effectiveMode));
            } else {
                b = new Notification.Builder(ctx);
            }

            b.setSmallIcon(android.R.drawable.ic_dialog_info);
            b.setContentTitle(title != null ? title : "学习提醒");
            b.setContentText(body != null ? body : "");
            b.setContentIntent(contentIntent);
            b.setAutoCancel(true);
            b.setShowWhen(true);

            // API < 26 无渠道：按 effectiveMode 直接设置 Builder 属性。
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                if ("vibration".equals(effectiveMode)) {
                    b.setDefaults(Notification.DEFAULT_VIBRATE);
                    b.setSound(null);
                    b.setVibrate(new long[]{0, 400, 200, 400});
                } else if ("sound".equals(effectiveMode)) {
                    b.setDefaults(Notification.DEFAULT_SOUND);
                    b.setVibrate(new long[]{0});
                } else {
                    b.setDefaults(0);
                    b.setSound(null);
                    b.setVibrate(new long[]{0});
                }
            }

            nm.notify(taskId.hashCode(), b.build());
        } catch (Throwable ignored) { /* 通知失败不得影响进程 */ }
    }

    /** 静音模式下强制静默；振动模式按用户设定；正常模式按用户设定。 */
    private static String effectiveMode(Context ctx, String mode) {
        if ("none".equals(mode) || mode == null) return "none";
        try {
            AudioManager am = (AudioManager) ctx.getSystemService(Context.AUDIO_SERVICE);
            if (am != null && am.getRingerMode() == AudioManager.RINGER_MODE_SILENT) {
                return "none";
            }
        } catch (Throwable ignored) { }
        return mode;
    }

    private static String channelFor(String effectiveMode) {
        if ("vibration".equals(effectiveMode)) return ReminderBridge.CHANNEL_VIBRATION;
        if ("sound".equals(effectiveMode)) return ReminderBridge.CHANNEL_SOUND;
        return ReminderBridge.CHANNEL_SILENT;
    }
}
