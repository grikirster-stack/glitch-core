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

// «Отправить другу»: мессенджер, который выбрал игрок, читает файл мира отсюда. Другим программам папка игры не видна, и
// доступ получает только он и только к этому файлу.
public final class Courier extends ContentProvider {
    // Сюда игра кладёт файлы для друзей (worlds/parcel.rs).
    private static final String FOLDER = "worlds/share";

    static Uri address(Context context, String name) {
        return new Uri.Builder().scheme("content").authority(context.getPackageName() + ".courier")
                .appendPath(name).build();
    }

    // Имя — только имя: путь в другую папку им не назвать.
    private File file(Uri uri) throws FileNotFoundException {
        String name = uri.getLastPathSegment();
        if (uri.getPathSegments().size() == 1 && name.equals(new File(name).getName())) {
            File file = new File(new File(getContext().getFilesDir(), FOLDER), name);
            if (file.isFile()) return file;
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

    @Override public String getType(Uri uri) {
        return "application/octet-stream";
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
