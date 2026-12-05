package com.studyagent.app;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;

import java.io.File;
import java.io.FileNotFoundException;

/**
 * T-101 · FileProvider 占位实现。
 *
 * 目的：满足 AndroidManifest 对 FileProvider 的声明需求，同时不引入
 * androidx.core 依赖（约束：不新增第三方依赖）。仅暴露 filesDir 下
 * 扁平文件（无子目录 / 无路径穿越），exported=false。
 * 后续导出 / 分享任务可在此基础上扩展。
 */
public class StudyAgentFileProvider extends ContentProvider {

    static final String AUTHORITY_SUFFIX = ".fileprovider";

    @Override
    public boolean onCreate() {
        return true;
    }

    @Override
    public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        if (getContext() == null) throw new FileNotFoundException("no context");
        String name = uri.getLastPathSegment();
        if (name == null || name.contains("/") || name.contains("..")) {
            throw new FileNotFoundException("非法路径");
        }
        File base = getContext().getFilesDir();
        File target = new File(base, name);
        if (!target.exists()) throw new FileNotFoundException(name);
        return ParcelFileDescriptor.open(target, ParcelFileDescriptor.MODE_READ_ONLY);
    }

    @Override
    public String getType(Uri uri) {
        return "application/octet-stream";
    }

    @Override
    public Cursor query(Uri uri, String[] projection, String selection,
                        String[] selectionArgs, String sortOrder) {
        return null;
    }

    @Override
    public Uri insert(Uri uri, ContentValues values) {
        return null;
    }

    @Override
    public int delete(Uri uri, String selection, String[] selectionArgs) {
        return 0;
    }

    @Override
    public int update(Uri uri, ContentValues values, String selection,
                      String[] selectionArgs) {
        return 0;
    }
}
