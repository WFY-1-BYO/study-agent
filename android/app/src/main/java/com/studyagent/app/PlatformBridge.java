package com.studyagent.app;

import android.content.Context;
import android.webkit.WebView;

import java.lang.reflect.Field;

/**
 * T-101 · 统一平台桥。
 *
 * 页面通过 window.PlatformBridge.reminders.schedule(...) 访问提醒；
 * 本对象用 public 字段把各个子桥（ReminderBridge / 未来 LinkBridge / NoteBridge）
 * 暴露给 WebView。子桥用反射发现 —— 缺失时静默跳过，不阻断主流程。
 *
 * 约定：字段名 == 页面命名（reminders / link / note），
 *       子类构造必须为 (Context, WebView)。
 */
public class PlatformBridge {

    private final Context context;
    private final WebView webView;

    /** 暴露给 JS：window.PlatformBridge.reminders */
    public final ReminderBridge reminders;

    /** 预留：window.PlatformBridge.link（缺失时为 null，页面应探测） */
    public Object link;

    /** 预留：window.PlatformBridge.note（缺失时为 null，页面应探测） */
    public Object note;

    public PlatformBridge(Context context, WebView webView) {
        this.context = context;
        this.webView = webView;
        this.reminders = new ReminderBridge(context, webView);

        // 反射发现可选子桥（LinkBridge / NoteBridge）。
        // 缺失或构造失败一律跳过，保证 PlatformBridge 自身可用。
        bindOptional("link", "LinkBridge");
        bindOptional("note", "NoteBridge");
    }

    private void bindOptional(String fieldName, String className) {
        try {
            Class<?> cls = Class.forName("com.studyagent.app." + className);
            Object instance = cls
                    .getConstructor(Context.class, WebView.class)
                    .newInstance(context, webView);
            Field f = PlatformBridge.class.getDeclaredField(fieldName);
            f.setAccessible(true);
            f.set(this, instance);
        } catch (Throwable ignored) {
            // 子桥未就绪 / 依赖缺失 / 签名不符 → 保留 null，页面探测即可。
        }
    }
}
