// ============================================================
// FILE: android/app/src/main/java/com/studyagent/app/NoteBridge.java
// ============================================================
package com.studyagent.app;

import android.content.ClipData;
import android.content.Context;
import android.content.Intent;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.pdf.PdfDocument;
import android.net.Uri;
import android.os.Build;
import android.webkit.JavascriptInterface;
import android.webkit.WebView;

import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * T-105 · Notein 导出桥。
 * JS: window.PlatformBridge.note.openInNotein(payloadJson)
 * 同步返回 JSON 字符串。
 */
public class NoteBridge {

    private final Context context;

    @SuppressWarnings("unused")
    private final WebView webView;

    public NoteBridge(Context context, WebView webView) {
        this.context = context;
        this.webView = webView;
    }

    @JavascriptInterface
    public String openInNotein(String payloadJson) {
        try {
            JSONObject req = new JSONObject(payloadJson == null ? "{}" : payloadJson);
            String noteId = req.optString("noteId", "");
            String title = req.optString("title", "");
            String format = req.optString("format", "");
            String text = req.optString("text", "");
            String fileName = req.optString("fileName", "");

            if (!validFileName(fileName)
                    || (!"pdf".equals(format) && !"md".equals(format))
                    || text.trim().isEmpty()) {
                return err("EXPORT_FAILED");
            }

            File baseDir = context.getFilesDir();
            if (baseDir == null) {
                return err("EXPORT_FAILED");
            }

            byte[] textBytes = text.getBytes(StandardCharsets.UTF_8);
            long usable = baseDir.getUsableSpace();
            if (usable > 0 && usable < (long) textBytes.length * 3L) {
                return err("NO_SPACE");
            }

            File file = new File(baseDir, fileName);
            try {
                if ("md".equals(format)) {
                    writeMd(file, text);
                } else {
                    writePdf(file, text);
                }
            } catch (Exception e) {
                //noinspection ResultOfMethodCallIgnored
                file.delete();
                return err("EXPORT_FAILED");
            }

            Uri uri = Uri.parse("content://" + context.getPackageName()
                    + ".fileprovider/" + Uri.encode(fileName));

            Intent intent;
            if ("pdf".equals(format)) {
                intent = new Intent(Intent.ACTION_VIEW);
                intent.setDataAndType(uri, "application/pdf");
            } else {
                intent = new Intent(Intent.ACTION_SEND);
                intent.setType("text/markdown");
                intent.putExtra(Intent.EXTRA_STREAM, uri);
                intent.putExtra(Intent.EXTRA_SUBJECT, title);
            }
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                intent.addFlags(Intent.FLAG_ACTIVITY_LAUNCH_ADJACENT);
            }
            String clipLabel = (title == null || title.isEmpty()) ? "note" : title;
            intent.setClipData(ClipData.newRawUri(clipLabel, uri));

            try {
                Intent chooser = Intent.createChooser(intent, "用 Notein 打开");
                chooser.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
                context.startActivity(chooser);
            } catch (Exception e) {
                return err("NO_HANDLER");
            }

            return "{\"ok\":true,\"target\":\"chooser\",\"file\":"
                    + JSONObject.quote(fileName) + "}";
        } catch (Exception e) {
            return err("EXPORT_FAILED");
        }
    }

    private static boolean validFileName(String name) {
        if (name == null || name.isEmpty()) return false;
        return !name.contains("/") && !name.contains("\\") && !name.contains("..");
    }

    private static void writeMd(File file, String text) throws IOException {
        FileOutputStream fos = new FileOutputStream(file);
        try {
            fos.write(text.getBytes(StandardCharsets.UTF_8));
            fos.flush();
        } finally {
            fos.close();
        }
    }

    private static void writePdf(File file, String text) throws IOException {
        PdfDocument doc = new PdfDocument();
        try {
            Paint paint = new Paint();
            paint.setTextSize(16f);
            paint.setAntiAlias(true);

            final int pageWidth = 595;
            final int pageHeight = 842;
            final int margin = 40;
        final int lineHeight = 24;
        final float usableWidth = pageWidth - 2 * margin;

        int pageNumber = 1;
        PdfDocument.PageInfo info =
                new PdfDocument.PageInfo.Builder(pageWidth, pageHeight, pageNumber).create();
        PdfDocument.Page page = doc.startPage(info);
        Canvas canvas = page.getCanvas();
        float y = margin + 16;

        String[] rawLines = text.split("\n", -1);
        for (String rawLine : rawLines) {
            List<String> wrapped = wrapLine(rawLine, paint, usableWidth);
            for (String line : wrapped) {
                if (y > pageHeight - margin) {
                    doc.finishPage(page);
                    pageNumber++;
                    info = new PdfDocument.PageInfo.Builder(
                            pageWidth, pageHeight, pageNumber).create();
                    page = doc.startPage(info);
                    canvas = page.getCanvas();
                    y = margin + 16;
                }
                canvas.drawText(line, margin, y, paint);
                y += lineHeight;
            }
        }
        doc.finishPage(page);

        FileOutputStream fos = new FileOutputStream(file);
        try {
            doc.writeTo(fos);
            fos.flush();
        } finally {
            fos.close();
        }
    } finally {
        doc.close();
    }
    }

    private static List<String> wrapLine(String line, Paint paint, float maxWidth) {
        List<String> result = new ArrayList<>();
        if (line.isEmpty()) {
            result.add("");
            return result;
        }
        int start = 0;
        int len = line.length();
        while (start < len) {
            int end = start + 1;
            while (end <= len && paint.measureText(line, start, end) <= maxWidth) {
                end++;
            }
            int actualEnd = end - 1;
            if (actualEnd <= start) actualEnd = start + 1;
            result.add(line.substring(start, actualEnd));
            start = actualEnd;
        }
        return result;
    }

    private static String err(String code) {
        return "{\"ok\":false,\"error\":\"" + code + "\"}";
    }
}
