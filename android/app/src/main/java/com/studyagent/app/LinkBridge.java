package com.studyagent.app;

import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.UUID;
import java.util.regex.Pattern;

/**
 * T-103 · 深链原生桥。
 *
 * JS: window.PlatformBridge.link
 * 方法同步返回 JSON 字符串：
 *   list()
 *   add(String payloadJson)
 *   remove(String id)
 *   open(String id)
 *
 * 存储：SharedPreferences("app_links") key = "app_links"
 * 值：AppLink 数组 JSON 字符串。
 */
public class LinkBridge {

    static final String PREFS = "app_links";
    static final String KEY = "app_links";

    private static final Pattern CUSTOM_SCHEME =
            Pattern.compile("^[A-Za-z][A-Za-z0-9+.\\-]*://");

    private static final String BUILTIN_JSON = "["
            + "{\"id\":\"bilibili\",\"label\":\"B 站\",\"uri\":\"bilibili://\",\"fallbackUrl\":\"https://www.bilibili.com\",\"builtin\":true},"
            + "{\"id\":\"workbuddy\",\"label\":\"WorkBuddy\",\"uri\":\"\",\"fallbackUrl\":\"\",\"builtin\":true},"
            + "{\"id\":\"maimemo\",\"label\":\"不背单词\",\"uri\":\"\",\"fallbackUrl\":\"\",\"builtin\":true}"
            + "]";

    private final Context context;

    @SuppressWarnings("unused")
    private final WebView webView;

    public LinkBridge(Context context, WebView webView) {
        this.context = context;
        this.webView = webView;
    }

    @JavascriptInterface
    public String list() {
        try {
            List<AppLink> links = loadLinks();
            StringBuilder sb = new StringBuilder();
            sb.append("{\"ok\":true,\"items\":");
            appendArray(sb, links);
            sb.append('}');
            return sb.toString();
        } catch (Exception e) {
            return err("NATIVE_ERROR");
        }
    }

    @JavascriptInterface
    public String add(String payloadJson) {
        try {
            JSONObject req = new JSONObject(payloadJson == null ? "{}" : payloadJson);
            String label = req.optString("label", "").trim();
            String uri = req.optString("uri", "");
            String fallbackUrl = req.optString("fallbackUrl", "");

            if (!validInput(label, uri, fallbackUrl)) {
                return err("INVALID_URI");
            }

            List<AppLink> links = loadLinks();
            String id = newId(links);
            AppLink link = new AppLink(id, label, uri, fallbackUrl, false);
            links.add(link);
            saveLinks(links);

            return "{\"ok\":true,\"item\":" + linkJson(link) + "}";
        } catch (Exception e) {
            return err("NATIVE_ERROR");
        }
    }

    @JavascriptInterface
    public String remove(String id) {
        try {
            List<AppLink> links = loadLinks();
            int index = indexOf(links, id);
            if (index < 0) {
                return err("NOT_FOUND");
            }

            AppLink link = links.get(index);
            if (link.builtin) {
                return err("BLOCKED");
            }

            links.remove(index);
            saveLinks(links);
            return "{\"ok\":true}";
        } catch (Exception e) {
            return err("NATIVE_ERROR");
        }
    }

    @JavascriptInterface
    public String open(String id) {
        try {
            List<AppLink> links = loadLinks();
            int index = indexOf(links, id);
            if (index < 0) {
                return err("NOT_FOUND");
            }

            AppLink link = links.get(index);

            // 1. uri
            if (link.uri != null && !link.uri.isEmpty() && isAllowedUri(link.uri)) {
                if (tryStartView(link.uri)) {
                    return "{\"ok\":true,\"used\":\"uri\"}";
                }
            }

            // 2. fallbackUrl
            if (link.fallbackUrl != null
                    && !link.fallbackUrl.isEmpty()
                    && isAllowedUri(link.fallbackUrl)) {
                if (tryStartView(link.fallbackUrl)) {
                    return "{\"ok\":true,\"used\":\"fallback\"}";
                }
            }

            // 3. share
            if (tryShare(link)) {
                return "{\"ok\":true,\"used\":\"share\"}";
            }

            return err("NO_HANDLER");
        } catch (Exception e) {
            return err("NATIVE_ERROR");
        }
    }

    // ------------------------------------------------------------ open helpers

    private boolean tryStartView(String url) {
        try {
            Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            context.startActivity(intent);
            return true;
        } catch (android.content.ActivityNotFoundException e) {
            return false;
        } catch (SecurityException e) {
            return false;
        }
    }

    private boolean tryShare(AppLink link) {
        try {
            Intent send = new Intent(Intent.ACTION_SEND);
            send.setType("text/plain");
            send.putExtra(Intent.EXTRA_TEXT, link.label + " " + link.fallbackUrl);

            Intent chooser = Intent.createChooser(send, "打开链接");
            chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            context.startActivity(chooser);
            return true;
        } catch (Exception e) {
            return false;
        }
    }

    // ------------------------------------------------------------ validation

    private static boolean validInput(String label, String uri, String fallbackUrl) {
        if (label == null || label.trim().isEmpty()) {
            return false;
        }
        if (label.length() > 2048 || uri.length() > 2048 || fallbackUrl.length() > 2048) {
            return false;
        }
        if (!uri.isEmpty() && !isAllowedUri(uri)) {
            return false;
        }
        if (!fallbackUrl.isEmpty() && !isAllowedUri(fallbackUrl)) {
            return false;
        }
        return true;
    }

    private static boolean isAllowedUri(String value) {
        if (value == null) {
            return false;
        }

        String lower = value.toLowerCase(Locale.US);

        if (lower.startsWith("intent:")
                || lower.startsWith("file:")
                || lower.startsWith("javascript:")) {
            return false;
        }

        if (lower.startsWith("http://") || lower.startsWith("https://")) {
            return true;
        }

        return CUSTOM_SCHEME.matcher(value).find();
    }

    // ------------------------------------------------------------ storage

    private SharedPreferences prefs() {
        return context.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    private List<AppLink> loadLinks() throws Exception {
        SharedPreferences p = prefs();
        String raw = p.getString(KEY, null);

        if (raw == null) {
            raw = BUILTIN_JSON;
            p.edit().putString(KEY, raw).apply();
        }

        JSONArray arr = new JSONArray(raw);
        List<AppLink> links = new ArrayList<AppLink>();

        for (int i = 0; i < arr.length(); i++) {
            JSONObject o = arr.getJSONObject(i);
            links.add(new AppLink(
                    o.optString("id", ""),
                    o.optString("label", ""),
                    o.optString("uri", ""),
                    o.optString("fallbackUrl", ""),
                    o.optBoolean("builtin", false)
            ));
        }

        return links;
    }

    private void saveLinks(List<AppLink> links) {
        prefs().edit().putString(KEY, linksJson(links)).apply();
    }

    // ------------------------------------------------------------ JSON

    private static String linksJson(List<AppLink> links) {
        StringBuilder sb = new StringBuilder();
        appendArray(sb, links);
        return sb.toString();
    }

    private static void appendArray(StringBuilder sb, List<AppLink> links) {
        sb.append('[');
        for (int i = 0; i < links.size(); i++) {
            if (i > 0) {
                sb.append(',');
            }
            sb.append(linkJson(links.get(i)));
        }
        sb.append(']');
    }

    private static String linkJson(AppLink a) {
        StringBuilder sb = new StringBuilder();
        sb.append('{');
        sb.append("\"id\":").append(JSONObject.quote(a.id)).append(',');
        sb.append("\"label\":").append(JSONObject.quote(a.label)).append(',');
        sb.append("\"uri\":").append(JSONObject.quote(a.uri)).append(',');
        sb.append("\"fallbackUrl\":").append(JSONObject.quote(a.fallbackUrl)).append(',');
        sb.append("\"builtin\":").append(a.builtin);
        sb.append('}');
        return sb.toString();
    }

    private static String err(String code) {
        return "{\"ok\":false,\"error\":\"" + code + "\"}";
    }

    // ------------------------------------------------------------ id

    private static String newId(List<AppLink> links) {
        while (true) {
            String id = "custom-"
                    + UUID.randomUUID().toString().replace("-", "").substring(0, 8);
            if (isBuiltinId(id)) {
                continue;
            }
            if (indexOf(links, id) >= 0) {
                continue;
            }
            return id;
        }
    }

    private static boolean isBuiltinId(String id) {
        return "bilibili".equals(id)
                || "workbuddy".equals(id)
                || "maimemo".equals(id);
    }

    private static int indexOf(List<AppLink> links, String id) {
        if (id == null) {
            return -1;
        }
        for (int i = 0; i < links.size(); i++) {
            if (id.equals(links.get(i).id)) {
                return i;
            }
        }
        return -1;
    }

    // ------------------------------------------------------------ model

    private static final class AppLink {
        final String id;
        final String label;
        final String uri;
        final String fallbackUrl;
        final boolean builtin;

        AppLink(String id, String label, String uri, String fallbackUrl, boolean builtin) {
            this.id = id;
            this.label = label;
            this.uri = uri;
            this.fallbackUrl = fallbackUrl;
            this.builtin = builtin;
        }
    }
}
