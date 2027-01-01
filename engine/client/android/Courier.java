package com.glitchcore.episode;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.content.Context;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import android.provider.OpenableColumns;
import java.io.File;
import java.io.FileNotFoundException;

// Отдаёт файлы игры другой программе: мир, песню и открытку — мессенджеру, который выбрал игрок, новую версию —
// установщику телефона.
// Папка игры никому не видна, и доступ получает только эта программа и только к одному файлу.
public final class Courier extends ContentProvider {
    // Миры, песни и открытки для друзей кладёт сюда worlds/parcel.rs, новую версию — Renewal.java.
    static final String WORLDS = "worlds/share", UPDATE = "update";
    static final String APK = "application/vnd.android.package-archive";

    static Uri address(Context context, String folder, String name) {
        return new Uri.Builder().scheme("content").authority(context.getPackageName() + ".courier")
                .appendEncodedPath(folder).appendPath(name).build();
    }

    // Папок две, а имя — только имя: путь в другое место им не назвать.
    private File file(Uri uri) throws FileNotFoundException {
        String name = String.valueOf(uri.getLastPathSegment());
        for (String folder : new String[] {WORLDS, UPDATE}) {
            File file = new File(new File(getContext().getFilesDir(), folder), name);
            boolean ours = uri.equals(address(getContext(), folder, name)) && name.equals(new File(name).getName());
            if (ours && file.isFile()) return file;
        }
        throw new FileNotFoundException(name);
    }

    @Override public boolean onCreate() {
        return true;
    }

    @Override public ParcelFileDescriptor openFile(Uri uri, String mode) throws FileNotFoundException {
        return ParcelFileDescriptor.open(file(uri), ParcelFileDescriptor.MODE_READ_ONLY);
    }

    // Под каким именем файл увидит друг и сколько в нём байтов.
    @Override public Cursor query(Uri uri, String[] columns, String where, String[] values, String order) {
        String[] known = {OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE};
        MatrixCursor answer = new MatrixCursor(columns == null ? known : columns, 1);
        try {
            File file = file(uri);
            MatrixCursor.RowBuilder row = answer.newRow();
            for (String column : answer.getColumnNames()) {
                if (column.equals(OpenableColumns.DISPLAY_NAME)) row.add(file.getName());
                else if (column.equals(OpenableColumns.SIZE)) row.add(file.length());
                else row.add(null);
            }
        } catch (FileNotFoundException gone) {
            return answer;
        }
        return answer;
    }

    // Песню друг откроет проигрывателем, открытку увидит прямо в чате, а у файла мира своего типа нет.
    static String kind(String name) {
        if (name.endsWith(".apk")) return APK;
        if (name.endsWith(".png")) return "image/png";
        return name.endsWith(".wav") ? "audio/x-wav" : "application/octet-stream";
    }

    @Override public String getType(Uri uri) {
        return kind(String.valueOf(uri));
    }

    @Override public Uri insert(Uri uri, ContentValues values) {
        throw new UnsupportedOperationException();
    }

    @Override public int delete(Uri uri, String where, String[] values) {
        throw new UnsupportedOperationException();
    }

    @Override public int update(Uri uri, ContentValues values, String where, String[] more) {
        throw new UnsupportedOperationException();
    }
}
