package com.studyagent.app;

import android.Manifest;
import android.app.Activity;
import android.content.pm.PackageManager;
import android.os.Build;
import android.os.Bundle;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;

/**
 * 学习助手 App 容器。
 *
 * 界面本体是仓库 web/index.html（随 APK 打进 assets），三档断点由 WebView 的
 * CSS 视口驱动；所有交互（任务 / 规划 / 会话 / 笔记 / L0）都在页面内真实可用，
 * 每个操作都写全局反馈条。
 *
 * AI 能力通过 AiBridge 原生桥接：页面调用 window.StudyAgentNative.callAi，
 * 由本进程用 HttpURLConnection 真实请求 OpenAI 兼容接口，再回调 JS。
 *
 * v2.2.0 T-101：新增 PlatformBridge（window.PlatformBridge），暴露
 * reminders 子桥（通知 / 精确闹钟），并在 API 33+ 启动时请求
 * POST_NOTIFICATIONS 运行时权限。
 *
 * 除 AI 请求与用户主动发起的提醒外不联网；不上报任何数据；不申请
 * 定位 / 通讯录 / 存储等权限。
 */
public class MainActivity extends Activity {

    private WebView webView;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        webView = new WebView(this);
        setContentView(webView);

        WebSettings settings = webView.getSettings();
        settings.setJavaScriptEnabled(true);
        settings.setDomStorageEnabled(true);
        // v2.1.0：业务数据以 IndexedDB 为真源，显式开启 WebView 本地数据库能力。
        settings.setDatabaseEnabled(true);
        settings.setUseWideViewPort(true);
        settings.setLoadWithOverviewMode(true);
        settings.setSupportZoom(false);
        settings.setBuiltInZoomControls(false);
        settings.setAllowFileAccess(true);
        settings.setAllowContentAccess(false);
        settings.setAllowFileAccessFromFileURLs(true);
        settings.setAllowUniversalAccessFromFileURLs(true);

        // 注册 AI 原生通道；页面内 window.StudyAgentNative 即指向该对象。
        webView.addJavascriptInterface(new AiBridge(webView), "StudyAgentNative");

        // v2.2.0 T-101：注册平台通道（window.PlatformBridge.reminders 等）。
        webView.addJavascriptInterface(new PlatformBridge(this, webView), "PlatformBridge");

        webView.setWebViewClient(new WebViewClient());
        webView.loadUrl("file:///android_asset/index.html");

        requestNotificationPermissionIfNeeded();
    }

    /** Android 13+ 通知需要运行时权限；静默失败不阻断进入 App。 */
    private void requestNotificationPermissionIfNeeded() {
        if (Build.VERSION.SDK_INT < 33) return;
        try {
            if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                    != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 1001);
            }
        } catch (Throwable ignored) { }
    }

    @Override
    public void onBackPressed() {
        if (webView != null && webView.canGoBack()) {
            webView.goBack();
        } else {
            super.onBackPressed();
        }
    }
}
