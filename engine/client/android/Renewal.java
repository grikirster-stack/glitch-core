package com.glitchcore.episode;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Context;
import android.content.Intent;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;

// Новая версия игры: скачать APK, сверить его с файлом канала и отдать установщику телефона (docs/adr/0015-release-channels.md,
// § 4.4). Ставит её сам телефон: он спросит игрока и проверит, что подпись та же.
final class Renewal {
    private static final String TAG = "MurEpisode", NAME = "mur-glitch.apk";
    // Связь рвётся и посреди загрузки: пробуем ещё пару раз, прежде чем звать на помощь игрока.
    private static final int TRIES = 3, WAIT = 20000;
    // О том, сколько пришло, рассказываем не чаще.
    private static final int STEP = 1 << 18;

    // Зовёт её поток загрузки.
    interface News {
        void arrived(int bytes);
        void ready(boolean done);
    }

    private static File folder(Context context) {
        return new File(context.getFilesDir(), Courier.UPDATE);
    }

    // Скачанное в прошлый раз уже поставили или передумали.
    static void tidy(Context context) {
        File[] files = folder(context).listFiles();
        if (files == null) return;
        for (File file : files) {
            if (!file.delete()) Log.w(TAG, "Не убрать " + file.getName());
        }
    }

    static void fetch(final Context context, final String address, final int size, final String sum, final News news) {
        new Thread(new Runnable() {
            @Override public void run() {
                boolean done = false;
                for (int again = 0; again < TRIES && !done; again++) {
                    try {
                        Thread.sleep(2000L * again);
                        done = bring(folder(context), address, size, sum, news);
                    } catch (IOException | RuntimeException | NoSuchAlgorithmException e) {
                        Log.w(TAG, "Новая версия не скачалась: " + e);
                    } catch (InterruptedException e) {
                        break;
                    }
                }
                news.ready(done);
            }
        }, "MurRenewal").start();
    }

    private static boolean bring(File folder, String address, int size, String sum, News news)
            throws IOException, NoSuchAlgorithmException {
        if (!folder.isDirectory() && !folder.mkdirs()) return false;
        File part = new File(folder, "part");
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        HttpURLConnection link = (HttpURLConnection) new URL(address).openConnection();
        try (InputStream input = open(link); OutputStream output = new FileOutputStream(part)) {
            byte[] bytes = new byte[1 << 16];
            int got = 0, told = 0;
            for (int n; (n = input.read(bytes)) > 0; ) {
                got += n;
                // Больше обещанного — уже не тот файл.
                if (got > size) return false;
                output.write(bytes, 0, n);
                digest.update(bytes, 0, n);
                if (got - told >= STEP || got == size) news.arrived(told = got);
            }
            if (got != size) return false;
        } finally {
            link.disconnect();
        }
        StringBuilder found = new StringBuilder();
        for (byte b : digest.digest()) found.append(String.format("%02x", b));
        return found.toString().equals(sum) && part.renameTo(new File(folder, NAME));
    }

    private static InputStream open(HttpURLConnection link) throws IOException {
        link.setConnectTimeout(WAIT);
        link.setReadTimeout(WAIT);
        link.setUseCaches(false);
        link.setRequestProperty("User-Agent", "glitch-core-update-check");
        if (link.getResponseCode() != HttpURLConnection.HTTP_OK) throw new IOException("ответ " + link.getResponseCode());
        return link.getInputStream();
    }

    // Своя задача: старую игру телефон закроет вместе с её окнами, а установщик должен остаться и предложить «Открыть».
    static boolean install(Activity game) {
        Intent open = new Intent(Intent.ACTION_VIEW);
        open.setDataAndType(Courier.address(game, Courier.UPDATE, NAME), Courier.APK);
        open.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK);
        try {
            game.startActivity(open);
            return true;
        } catch (ActivityNotFoundException | SecurityException e) {
            Log.w(TAG, "Установщик не открылся", e);
            return false;
        }
    }
}
