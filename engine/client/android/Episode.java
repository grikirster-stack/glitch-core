package com.glitchcore.episode;

import android.app.Activity;
import android.content.ActivityNotFoundException;
import android.content.Intent;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.net.Uri;
import android.os.Bundle;
import android.os.Process;
import android.provider.OpenableColumns;
import android.util.Log;
import android.view.MotionEvent;
import android.view.View;
import android.widget.TextView;
import android.widget.Toast;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;

public final class Episode extends Activity {
    private static final String TAG = "MurEpisode";
    private static final int W = 640, H = 360;
    // Частота и размер порции звука, как в audio.rs. В порции левый и правый отсчёт по очереди.
    private static final int RATE = 44100, BLOCK = 1024;
    private static final int PICK_FILE = 1;
    // Мир с восемью краями занимает около мегабайта. Больше этого — не наш файл.
    private static final int FILE_MAX = 64 << 20;
    static { System.loadLibrary("mur_episode"); }

    private static native String open(byte[] directory);
    private static native void frame(int elapsedMs, int[] pixels);
    private static native void sound(short[] samples);
    private static native void pointer(int id, int x, int y, boolean down);
    private static native String pause();
    private static native String summary();
    private static native void receive(byte[] file, byte[] name);
    private static native boolean asksFile();

    private GameView game;
    private Speaker speaker;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        String error = open(getFilesDir().getAbsolutePath().getBytes(StandardCharsets.UTF_8));
        if (error != null) {
            fail(error);
            return;
        }
        Log.i(TAG, "OPEN " + summary());
        game = new GameView();
        setContentView(game);
        // Система вернула закрытую игру — файл из прежнего запуска уже принят.
        if (state == null) accept(getIntent());
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        accept(intent);
    }

    @Override protected void onActivityResult(int request, int result, Intent intent) {
        super.onActivityResult(request, result, intent);
        if (request == PICK_FILE && result == RESULT_OK && intent != null) read(intent.getData());
    }

    // Файл мира открыли в проводнике или прислали через «Поделиться».
    private void accept(Intent intent) {
        if (intent == null) return;
        if (Intent.ACTION_VIEW.equals(intent.getAction())) read(intent.getData());
        if (Intent.ACTION_SEND.equals(intent.getAction())) {
            read((Uri) intent.getParcelableExtra(Intent.EXTRA_STREAM));
        }
    }

    private void pickFile() {
        Intent pick = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        pick.addCategory(Intent.CATEGORY_OPENABLE);
        // Расширения .mursave система не знает, поэтому показываем все файлы.
        pick.setType("*/*");
        try {
            startActivityForResult(pick, PICK_FILE);
        } catch (ActivityNotFoundException e) {
            Toast.makeText(this, "Не нашлось программы для выбора файла", Toast.LENGTH_LONG).show();
        }
    }

    // Файл может лежать в облаке, поэтому читаем его в стороне от экрана.
    private void read(final Uri uri) {
        if (uri == null || game == null) return;
        new Thread(new Runnable() {
            @Override public void run() {
                final byte[] file = content(uri);
                final byte[] name = nameOf(uri).getBytes(StandardCharsets.UTF_8);
                runOnUiThread(new Runnable() {
                    @Override public void run() {
                        if (game == null) return;
                        receive(file, name);
                        Log.i(TAG, "RECEIVED " + summary());
                    }
                });
            }
        }).start();
    }

    // Пустой ответ игра назовёт не файлом мира.
    private byte[] content(Uri uri) {
        ByteArrayOutputStream file = new ByteArrayOutputStream();
        try (InputStream input = getContentResolver().openInputStream(uri)) {
            byte[] part = new byte[1 << 16];
            for (int n; input != null && (n = input.read(part)) > 0; ) {
                file.write(part, 0, n);
                if (file.size() > FILE_MAX) return new byte[0];
            }
        } catch (IOException | SecurityException e) {
            Log.w(TAG, "Файл не читается", e);
            return new byte[0];
        }
        return file.toByteArray();
    }

    private String nameOf(Uri uri) {
        String[] column = {OpenableColumns.DISPLAY_NAME};
        try (Cursor row = getContentResolver().query(uri, column, null, null, null)) {
            if (row != null && row.moveToFirst() && !row.isNull(0)) return row.getString(0);
        } catch (RuntimeException e) {
            Log.w(TAG, "Имя файла неизвестно", e);
        }
        String last = uri.getLastPathSegment();
        return last == null ? "" : last;
    }

    private void fail(String error) {
        Log.e(TAG, "ERROR " + error);
        game = null;
        TextView message = new TextView(this);
        message.setText(error);
        setContentView(message);
    }

    @Override protected void onResume() {
        super.onResume();
        if (game != null) {
            game.last = 0;
            game.running = true;
            game.invalidate();
            speaker = new Speaker();
            speaker.start();
        }
    }

    @Override protected void onPause() {
        if (speaker != null) {
            speaker.on = false;
            speaker = null;
        }
        if (game != null) {
            game.running = false;
            String error = pause();
            if (error == null) Log.i(TAG, "PAUSE " + summary());
            else {
                // Игра цела в памяти: вернётся из фона и запишется при следующем случае.
                Log.e(TAG, "ERROR " + error);
                Toast.makeText(this, error, Toast.LENGTH_LONG).show();
            }
        }
        super.onPause();
    }

    @Override protected void onStop() {
        super.onStop();
        if (game != null) Log.i(TAG, "STOP " + summary());
    }

    // Звук живёт в своём потоке: рисунок кадра его не задерживает. На паузе он замолкает.
    private static final class Speaker extends Thread {
        private volatile boolean on = true;

        @Override public void run() {
            Process.setThreadPriority(Process.THREAD_PRIORITY_URGENT_AUDIO);
            try {
                play();
            } catch (RuntimeException e) {
                // Без динамиков играть можно.
                Log.w(TAG, "Звука нет", e);
            }
        }

        private void play() {
            int channels = AudioFormat.CHANNEL_OUT_STEREO, bits = AudioFormat.ENCODING_PCM_16BIT;
            int size = AudioTrack.getMinBufferSize(RATE, channels, bits);
            AudioTrack track = new AudioTrack.Builder()
                    .setAudioAttributes(new AudioAttributes.Builder()
                            .setUsage(AudioAttributes.USAGE_GAME)
                            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                    .setAudioFormat(new AudioFormat.Builder().setSampleRate(RATE)
                            .setChannelMask(channels).setEncoding(bits).build())
                    .setBufferSizeInBytes(Math.max(size, BLOCK * 2)).build();
            track.play();
            short[] samples = new short[BLOCK];
            int played = 0;
            while (on) {
                sound(samples);
                // Запись ждёт, пока в очереди освободится место: она и задаёт темп.
                int written = track.write(samples, 0, BLOCK);
                if (written < 0) throw new IllegalStateException("AudioTrack " + written);
                if (played < RATE && (played += written / 2) >= RATE) Log.i(TAG, "SOUND " + played);
            }
            track.release();
        }
    }

    private final class GameView extends View {
        private final Bitmap image = Bitmap.createBitmap(W, H, Bitmap.Config.ARGB_8888);
        private final int[] pixels = new int[W * H];
        private final RectF area = new RectF();
        private final Paint paint = new Paint();
        private long last;
        private boolean running;

        GameView() {
            super(Episode.this);
            paint.setFilterBitmap(false);
            setKeepScreenOn(true);
            setBackgroundColor(0xff0d101c);
            setSystemUiVisibility(SYSTEM_UI_FLAG_FULLSCREEN | SYSTEM_UI_FLAG_HIDE_NAVIGATION
                    | SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
        }

        @Override protected void onSizeChanged(int w, int h, int oldW, int oldH) {
            float scale = Math.min((float) w / W, (float) h / H);
            float x = (w - W * scale) / 2, y = (h - H * scale) / 2;
            area.set(x, y, w - x, h - y);
            int[] offset = new int[2];
            getLocationOnScreen(offset);
            Log.i(TAG, "AREA " + (x + offset[0]) + " " + (y + offset[1]) + " "
                    + area.width() + " " + area.height());
        }

        @Override protected void onDraw(Canvas canvas) {
            if (!running) return;
            long now = System.nanoTime();
            // При возврате не проигрываем время из фона. Остаток миллисекунды
            // переносим на следующий кадр, чтобы не замедлять симуляцию.
            boolean first = last == 0;
            if (first) last = now;
            long elapsed = (now - last) / 1_000_000;
            last += elapsed * 1_000_000;
            frame((int) Math.min(elapsed, 250), pixels);
            image.setPixels(pixels, 0, W, 0, 0, W, H);
            canvas.drawBitmap(image, null, area, paint);
            if (first) Log.i(TAG, "FRAME " + summary());
            postInvalidateOnAnimation();
        }

        @Override public boolean onTouchEvent(MotionEvent event) {
            if (!running || area.isEmpty()) return false;
            int action = event.getActionMasked();
            boolean down = action != MotionEvent.ACTION_UP
                    && action != MotionEvent.ACTION_POINTER_UP
                    && action != MotionEvent.ACTION_CANCEL;
            // У пальца постоянный ID. Индекс может измениться при отпускании соседа.
            boolean all = action == MotionEvent.ACTION_MOVE || action == MotionEvent.ACTION_CANCEL;
            int start = all ? 0 : event.getActionIndex();
            int end = all ? event.getPointerCount() : start + 1;
            for (int i = start; i < end; i++) {
                int x = (int) Math.floor((event.getX(i) - area.left) * W / area.width());
                int y = (int) Math.floor((event.getY(i) - area.top) * H / area.height());
                pointer(event.getPointerId(i), x, y, down);
            }
            if (asksFile()) pickFile();
            if (action == MotionEvent.ACTION_UP) Log.i(TAG, "RELEASE " + summary());
            return true;
        }
    }
}
