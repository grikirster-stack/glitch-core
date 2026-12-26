package com.glitchcore.episode;

import android.app.Activity;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.os.Bundle;
import android.util.Log;
import android.view.MotionEvent;
import android.view.View;
import android.widget.TextView;
import android.widget.Toast;
import java.nio.charset.StandardCharsets;

public final class Episode extends Activity {
    private static final String TAG = "MurEpisode";
    private static final int W = 640, H = 360;
    static { System.loadLibrary("mur_episode"); }

    private static native String open(byte[] directory);
    private static native void frame(int elapsedMs, int[] pixels);
    private static native void pointer(int id, int x, int y, boolean down);
    private static native String pause();
    private static native String summary();

    private GameView game;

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
        }
    }

    @Override protected void onPause() {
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
            if (action == MotionEvent.ACTION_UP) Log.i(TAG, "RELEASE " + summary());
            return true;
        }
    }
}
