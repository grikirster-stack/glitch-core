package com.glitchcore.episode;

import android.app.Activity;
import android.app.NotificationManager;
import android.content.ActivityNotFoundException;
import android.content.ClipData;
import android.content.ClipDescription;
import android.content.ClipboardManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.content.pm.PackageManager;
import android.content.res.Configuration;
import android.database.Cursor;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Rect;
import android.graphics.RectF;
import android.media.AudioAttributes;
import android.media.AudioFormat;
import android.media.AudioTrack;
import android.net.Uri;
import android.net.wifi.WifiManager;
import android.os.Build;
import android.os.Bundle;
import android.os.PersistableBundle;
import android.os.Process;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.provider.OpenableColumns;
import android.util.Log;
import android.view.DisplayCutout;
import android.view.HapticFeedbackConstants;
import android.view.InputDevice;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.WindowInsets;
import android.view.WindowManager;
import android.widget.ImageView;
import android.widget.TextView;
import android.widget.Toast;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.Collections;
import java.util.Locale;
import java.util.TimeZone;

public final class Episode extends Activity {
    private static final String TAG = "MurEpisode";
    // Частота и размер порции звука, как в audio.rs. В порции левый и правый отсчёт по очереди.
    private static final int RATE = 44100, BLOCK = 1024;
    private static final int PICK_FILE = 1, ASK_BELL = 2;
    // Мир с восемью краями занимает около мегабайта. Больше этого — не наш файл.
    private static final int FILE_MAX = 64 << 20;
    // Файл канала с последней версией меньше килобайта. Ответа ждём недолго: игра без него играет.
    private static final int NEWS_MAX = 1 << 16, NEWS_WAIT = 8000;
    static { System.loadLibrary("mur_episode"); }

    private static native String open(byte[] directory, boolean upgrade);
    private static native String prepare(byte[] directory);
    private static native void locale(byte[] language);
    private static native void machine(byte[] name);
    private static native boolean moves(byte[] directory);
    private static native void notice(int[] pixels, byte[] directory, boolean failed);
    private static native int resize(int w, int h, int dpi, int left, int top, int right, int bottom);
    private static native String pad();
    private static native void zone(int seconds);
    private static native int advance(int elapsedMs);
    private static native void draw(Bitmap image);
    private static native void sound(short[] samples);
    private static native boolean pointer(int id, int x, int y, boolean down, boolean cancelled);
    private static native boolean back();
    private static native void gamepad(float leftX, float leftY, float rightX, float rightY,
            float leftTrigger, float rightTrigger, int buttons);
    private static native String pause();
    private static native void shown();
    private static native String asksBell();
    private static native void bellAllowed(boolean allowed);
    private static native String summary();
    private static native void receive(byte[] file, byte[] name);
    private static native boolean asksFile();
    private static native boolean asksQuit();
    private static native boolean asksPaste();
    private static native void paste(byte[] copied);
    private static native String asksShare();
    private static native String asksParcel();
    private static native void parcelSent(boolean done);
    private static native String asksReport();
    private static native void reported(boolean done);
    private static native void pretend(byte[] version, byte[] channel);
    private static native String asksWeb();
    private static native void webAnswered(byte[] body);
    private static native String asksLink();
    private static native void linkOpened(boolean done);
    private static native String asksPackage();
    private static native void packageArrived(int bytes);
    private static native void packageReady(boolean done);
    private static native boolean asksRestart();
    private static native String asksBuzz();
    private static native String asksVoice();
    private static native void hearVoice(boolean busy, boolean missing);

    // Кнопки геймпада по порядку Button из gamepad.rs. Последние четыре — крестовина.
    private static final int[] BUTTONS = {
            KeyEvent.KEYCODE_BUTTON_A, KeyEvent.KEYCODE_BUTTON_B,
            KeyEvent.KEYCODE_BUTTON_X, KeyEvent.KEYCODE_BUTTON_Y,
            KeyEvent.KEYCODE_BUTTON_L1, KeyEvent.KEYCODE_BUTTON_R1,
            KeyEvent.KEYCODE_BUTTON_SELECT, KeyEvent.KEYCODE_BUTTON_START,
            KeyEvent.KEYCODE_BUTTON_THUMBL, KeyEvent.KEYCODE_BUTTON_THUMBR,
            KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_DOWN,
            KeyEvent.KEYCODE_DPAD_LEFT, KeyEvent.KEYCODE_DPAD_RIGHT};
    private static final int CROSS = 10;

    private GameView game;
    private Speaker speaker;
    // Заводим, когда игра в первый раз просит прочесть вслух.
    private Narrator narrator;
    // «Кто рядом играет?» друг спрашивает у всей сети сразу. Без этого разрешения часть телефонов
    // такие вопросы до игры не пускает, и мир на телефоне друзьям не виден.
    private WifiManager.MulticastLock hearing;
    // Что нажато на геймпаде. Крестовина у одних — кнопки, у других — ось.
    private int pressed, hat;
    private final float[] sticks = new float[6];

    private boolean active;
    private Intent pending;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        // Язык телефона нужен до того, как игра откроется: новому игроку — его перевод, если он готов.
        locale(Locale.getDefault().toLanguageTag().getBytes(StandardCharsets.UTF_8));
        machine((Build.MANUFACTURER + " " + Build.MODEL + ", Android " + Build.VERSION.RELEASE)
                .getBytes(StandardCharsets.UTF_8));
        if (state == null) pending = getIntent();
        rehearse(getIntent());
        final byte[] dir = getFilesDir().getAbsolutePath().getBytes(StandardCharsets.UTF_8);
        if (!"com.glitchcore.game".equals(getPackageName())) {
            startGame(dir, false);
            return;
        }
        // Преобразование всех миров и их истории может занять несколько секунд.
        // Экран и системная кнопка «Назад» должны отзываться и в это время.
        // Переезжают один раз. Дальше копии только сверяются, и рассказывать не о чем.
        if (moves(dir)) showTransfer(dir, false);
        new Thread(new Runnable() {
            @Override public void run() {
                final String error = prepare(dir);
                runOnUiThread(new Runnable() {
                    @Override public void run() {
                        if (isFinishing() || isDestroyed()) return;
                        if (error == null) {
                            startGame(dir, true);
                        } else {
                            Log.e(TAG, "ERROR " + error);
                            showTransfer(dir, true);
                        }
                    }
                });
            }
        }, "MurUpgrade").start();
    }

    // Проверка на эмуляторе показывает тестовой сборке свой файл канала. Игру из выпуска этим не обмануть: она не
    // отладочная, и чужие слова в запуске для неё ничего не значат.
    private void rehearse(Intent intent) {
        boolean test = (getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0;
        String version = test ? intent.getStringExtra("version") : null;
        String channel = test ? intent.getStringExtra("channel") : null;
        if (version == null || channel == null) return;
        pretend(version.getBytes(StandardCharsets.UTF_8), channel.getBytes(StandardCharsets.UTF_8));
    }

    // Час зова по правилам наступит только завтра. Проверка на эмуляторе просит тестовую сборку позвать через столько
    // секунд после того, как игру свернут.
    private long hurry() {
        boolean test = (getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0;
        return test ? getIntent().getIntExtra("ring", 0) * 1000L : 0;
    }

    private void showTransfer(byte[] dir, boolean failed) {
        int[] pixels = new int[640 * 360];
        notice(pixels, dir, failed);
        ImageView page = new ImageView(this);
        page.setBackgroundColor(pixels[0]);
        page.setScaleType(ImageView.ScaleType.FIT_CENTER);
        page.setImageBitmap(Bitmap.createBitmap(pixels, 640, 360, Bitmap.Config.ARGB_8888));
        setContentView(page);
    }

    private void startGame(byte[] dir, boolean upgrade) {
        Renewal.tidy(this);
        String error = open(dir, upgrade);
        if (error != null) {
            fail(error);
            return;
        }
        Log.i(TAG, "OPEN " + summary());
        if (Build.VERSION.SDK_INT >= 28) {
            // Картинка занимает и край с вырезом, а кнопки его обходят.
            WindowManager.LayoutParams window = getWindow().getAttributes();
            window.layoutInDisplayCutoutMode =
                    WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES;
            getWindow().setAttributes(window);
        }
        WifiManager wifi =
                (WifiManager) getApplicationContext().getSystemService(Context.WIFI_SERVICE);
        if (wifi != null) {
            hearing = wifi.createMulticastLock(TAG);
            hearing.setReferenceCounted(false);
        }
        game = new GameView();
        setContentView(game);
        // Система вернула закрытую игру — файл из прежнего запуска уже принят.
        accept(pending);
        pending = null;
        if (active) resumeGame();
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (game == null) pending = intent;
        else accept(intent);
    }

    // «Назад» закрывает окно, в игре открывает паузу, в главном меню сворачивает игру.
    @Override public void onBackPressed() {
        if (game == null) super.onBackPressed();
        else if (back()) Log.i(TAG, "BACK " + summary());
        else moveTaskToBack(true);
    }

    @Override public boolean dispatchKeyEvent(KeyEvent event) {
        for (int i = 0; game != null && i < BUTTONS.length; i++) {
            if (event.getKeyCode() != BUTTONS[i]) continue;
            boolean down = event.getAction() == KeyEvent.ACTION_DOWN;
            pressed = down ? pressed | 1 << i : pressed & ~(1 << i);
            tellGamepad();
            return true;
        }
        return super.dispatchKeyEvent(event);
    }

    @Override public boolean dispatchGenericMotionEvent(MotionEvent event) {
        boolean stick = event.isFromSource(InputDevice.SOURCE_JOYSTICK)
                && event.getActionMasked() == MotionEvent.ACTION_MOVE;
        if (game == null || !stick) return super.dispatchGenericMotionEvent(event);
        sticks[0] = event.getAxisValue(MotionEvent.AXIS_X);
        sticks[1] = event.getAxisValue(MotionEvent.AXIS_Y);
        sticks[2] = event.getAxisValue(MotionEvent.AXIS_Z);
        sticks[3] = event.getAxisValue(MotionEvent.AXIS_RZ);
        sticks[4] = Math.max(event.getAxisValue(MotionEvent.AXIS_LTRIGGER),
                event.getAxisValue(MotionEvent.AXIS_BRAKE));
        sticks[5] = Math.max(event.getAxisValue(MotionEvent.AXIS_RTRIGGER),
                event.getAxisValue(MotionEvent.AXIS_GAS));
        float x = event.getAxisValue(MotionEvent.AXIS_HAT_X);
        float y = event.getAxisValue(MotionEvent.AXIS_HAT_Y);
        hat = (y < -0.5f ? 1 : 0) | (y > 0.5f ? 2 : 0) | (x < -0.5f ? 4 : 0) | (x > 0.5f ? 8 : 0);
        tellGamepad();
        return true;
    }

    private void tellGamepad() {
        gamepad(sticks[0], sticks[1], sticks[2], sticks[3], sticks[4], sticks[5],
                pressed | hat << CROSS);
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

    // Зов хозяйства: поставить уведомление, снять его или спросить, можно ли.
    private void bell(String errand) {
        if (errand == null) return;
        String[] part = errand.split("\n", 5);
        Log.i(TAG, "BELL " + part[0]);
        if (part[0].equals("ask")) {
            askForBell();
        } else if (part[0].equals("hush")) {
            Bell.hush(this);
        } else {
            long at = Long.parseLong(part[1]) * 1000, soon = hurry();
            Bell.ring(this, soon == 0 ? at : System.currentTimeMillis() + soon, part[2], part[3], part[4]);
        }
    }

    // Стук снизу чувствуется в ладонях. Выключают его в игре, а общий выключатель вибрации телефон слушает сам.
    private void buzz(String pulses) {
        if (pulses == null) return;
        Log.i(TAG, "BUZZ " + pulses.length());
        Vibrator motor = (Vibrator) getSystemService(Context.VIBRATOR_SERVICE);
        if (motor == null || !motor.hasVibrator()) return;
        String[] numbers = pulses.split(" ");
        int count = numbers.length / 2;
        long[] times = new long[count];
        int[] powers = new int[count];
        for (int i = 0; i < count; i++) {
            times[i] = Long.parseLong(numbers[2 * i]);
            powers[i] = Integer.parseInt(numbers[2 * i + 1]);
        }
        AudioAttributes play = new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .build();
        if (Build.VERSION.SDK_INT >= 26) {
            motor.vibrate(VibrationEffect.createWaveform(times, powers, -1), play);
            return;
        }
        // Старый мотор силы не знает: паузы и толчки идут по очереди, и первой ждут паузу.
        long[] steps = new long[count + 1];
        System.arraycopy(times, 0, steps, 1, count);
        motor.vibrate(steps, -1, play);
    }

    // Чтение вслух: передать голосу всё, о чём просит игра, и рассказать ей, говорит ли он.
    private void narrate() {
        for (String order; (order = asksVoice()) != null; ) {
            if (narrator == null) narrator = new Narrator(getApplicationContext());
            narrator.obey(order);
        }
        if (narrator != null) hearVoice(narrator.busy(), narrator.missing());
    }

    // С Android 13 уведомления показывает только та игра, которой их разрешили. Спрашиваем, когда игрок сам включил зов.
    private void askForBell() {
        String right = "android.permission.POST_NOTIFICATIONS";
        if (Build.VERSION.SDK_INT >= 33
                && checkSelfPermission(right) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[] {right}, ASK_BELL);
            return;
        }
        NotificationManager shade = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        bellAllowed(shade.areNotificationsEnabled());
    }

    @Override public void onRequestPermissionsResult(int request, String[] rights, int[] answers) {
        super.onRequestPermissionsResult(request, rights, answers);
        if (request != ASK_BELL || game == null) return;
        bellAllowed(answers.length > 0 && answers[0] == PackageManager.PERMISSION_GRANTED);
    }

    // Код для друга уходит в мессенджер, который игрок выберет сам.
    private void share(String letter) {
        Intent send = new Intent(Intent.ACTION_SEND);
        send.setType("text/plain");
        send.putExtra(Intent.EXTRA_TEXT, letter);
        startActivity(Intent.createChooser(send, null));
    }

    // Файл мира или песня уходят туда же, куда и код. Читать файл сможет только та программа, которую игрок выбрал. Себя в
    // списке не показываем: мир и песня и так здесь.
    private boolean send(String name) {
        Log.i(TAG, "SEND " + name);
        Uri file = Courier.address(this, Courier.WORLDS, name);
        Intent send = new Intent(Intent.ACTION_SEND);
        send.setType(Courier.kind(name));
        send.putExtra(Intent.EXTRA_STREAM, file);
        send.setClipData(ClipData.newRawUri(name, file));
        send.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        Intent choose = Intent.createChooser(send, null);
        choose.putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, new ComponentName[] {getComponentName()});
        try {
            startActivity(choose);
            return true;
        } catch (ActivityNotFoundException e) {
            return false;
        }
    }

    // Отчёт остаётся у игрока: он сам решит, вставлять ли его в форму.
    private boolean copyReport(String report) {
        ClipboardManager board = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        if (board == null) return false;
        ClipData clip = ClipData.newPlainText("Мур-Глитч", report);
        // Не показывать текст отчёта в системной подсказке о копировании.
        PersistableBundle extras = new PersistableBundle();
        extras.putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true);
        clip.getDescription().setExtras(extras);
        try {
            board.setPrimaryClip(clip);
            return true;
        } catch (SecurityException e) {
            return false;
        }
    }

    // Не вышла ли новая версия. Игра ответа не ждёт, а без сети просто промолчит.
    private void ask(final String address) {
        new Thread(new Runnable() {
            @Override public void run() {
                final byte[] body = page(address);
                runOnUiThread(new Runnable() {
                    @Override public void run() {
                        if (game == null) return;
                        webAnswered(body);
                        Log.i(TAG, "NEWS " + summary());
                    }
                });
            }
        }, "MurNews").start();
    }

    // Страница целиком. Пусто — сети нет или ответ не тот. Кроме имени проверки, игра о себе ничего не говорит.
    private static byte[] page(String address) {
        HttpURLConnection link = null;
        try {
            link = (HttpURLConnection) new URL(address).openConnection();
            link.setConnectTimeout(NEWS_WAIT);
            link.setReadTimeout(NEWS_WAIT);
            link.setUseCaches(false);
            link.setRequestProperty("User-Agent", "glitch-core-update-check");
            if (link.getResponseCode() != HttpURLConnection.HTTP_OK) return new byte[0];
            ByteArrayOutputStream body = new ByteArrayOutputStream();
            byte[] part = new byte[4096];
            try (InputStream input = link.getInputStream()) {
                for (int n; (n = input.read(part)) > 0; ) {
                    body.write(part, 0, n);
                    if (body.size() > NEWS_MAX) return new byte[0];
                }
            }
            return body.toByteArray();
        } catch (IOException | RuntimeException e) {
            Log.w(TAG, "О новой версии не узнать: " + e);
            return new byte[0];
        } finally {
            if (link != null) link.disconnect();
        }
    }

    // Скачать новую версию: адрес, размер и сумма — по строке.
    private void renew(String wanted) {
        String[] part = wanted.split("\n");
        Log.i(TAG, "FETCH " + part[0]);
        Renewal.fetch(this, part[0], Integer.parseInt(part[1]), part[2], new Renewal.News() {
            @Override public void arrived(final int bytes) {
                runOnUiThread(new Runnable() {
                    @Override public void run() {
                        if (game != null) packageArrived(bytes);
                    }
                });
            }

            @Override public void ready(final boolean done) {
                runOnUiThread(new Runnable() {
                    @Override public void run() {
                        Log.i(TAG, "FETCHED " + done);
                        if (game != null) packageReady(done);
                    }
                });
            }
        });
    }

    // Новую игру качает браузер, а ставит её сама система.
    private boolean browse(String address) {
        Log.i(TAG, "LINK " + address);
        try {
            startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(address)));
            return true;
        } catch (ActivityNotFoundException | SecurityException e) {
            Log.w(TAG, "Браузера нет", e);
            return false;
        }
    }

    // Письмо с кодом, которое игрок скопировал.
    private String copied() {
        ClipboardManager board = (ClipboardManager) getSystemService(Context.CLIPBOARD_SERVICE);
        ClipData copied = board == null ? null : board.getPrimaryClip();
        if (copied == null || copied.getItemCount() == 0) return "";
        CharSequence words = copied.getItemAt(0).getText();
        return words == null ? "" : words.toString();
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
        active = true;
        resumeGame();
    }

    private void resumeGame() {
        if (hearing != null) hearing.acquire();
        if (game != null) {
            // Мир дня меняется в полночь игрока, а пояс мог смениться, пока игра ждала в фоне.
            zone(TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 1000);
            shown();
            game.last = 0;
            game.running = true;
            game.invalidate();
            speaker = new Speaker();
            speaker.start();
        }
    }

    @Override protected void onPause() {
        active = false;
        if (hearing != null) hearing.release();
        if (speaker != null) {
            speaker.on = false;
            speaker = null;
        }
        if (narrator != null) narrator.obey("hush");
        if (game != null) {
            game.running = false;
            String error = pause();
            bell(asksBell());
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

    @Override protected void onDestroy() {
        if (narrator != null) narrator.close();
        super.onDestroy();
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
        private final RectF area = new RectF();
        private final Paint paint = new Paint();
        // Кадр под этот экран: в его точках игра считает касания. Сколько их, решает она сама.
        private int wide, tall;
        // Рисунок этого кадра. Издалека он вдвое подробнее.
        private Bitmap image;
        // Сколько закрыл вырез слева, сверху, справа и снизу.
        private int[] cutout = new int[4];
        private long last;
        // Для какой плотности экрана посчитан кадр и когда он нарисован.
        private int dpi;
        private long drawn;
        private boolean running;

        GameView() {
            super(Episode.this);
            paint.setFilterBitmap(false);
            setKeepScreenOn(true);
            setBackgroundColor(0xff0d101c);
            // Системные полоски появляются поверх игры и не сдвигают её.
            setSystemUiVisibility(SYSTEM_UI_FLAG_FULLSCREEN | SYSTEM_UI_FLAG_HIDE_NAVIGATION
                    | SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN | SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                    | SYSTEM_UI_FLAG_LAYOUT_STABLE | SYSTEM_UI_FLAG_IMMERSIVE_STICKY);
        }

        @Override protected void onSizeChanged(int w, int h, int oldW, int oldH) {
            fit(w, h);
        }

        // Телефон перевернули другой стороной: размер тот же, а вырез теперь справа.
        @Override public WindowInsets onApplyWindowInsets(WindowInsets insets) {
            if (Build.VERSION.SDK_INT >= 28) {
                DisplayCutout hole = insets.getDisplayCutout();
                int[] now = hole == null ? new int[4] : new int[] {
                        hole.getSafeInsetLeft(), hole.getSafeInsetTop(),
                        hole.getSafeInsetRight(), hole.getSafeInsetBottom()};
                if (!Arrays.equals(now, cutout)) {
                    cutout = now;
                    fit(getWidth(), getHeight());
                }
            }
            return super.onApplyWindowInsets(insets);
        }

        // В настройках телефона сменили размер значков: кнопкам под палец нужен новый размер, хотя экран тот же.
        @Override protected void onConfigurationChanged(Configuration now) {
            super.onConfigurationChanged(now);
            if (now.densityDpi != dpi) fit(getWidth(), getHeight());
        }

        private void fit(int w, int h) {
            if (w == 0 || h == 0) return;
            dpi = getResources().getDisplayMetrics().densityDpi;
            int size = resize(w, h, dpi, cutout[0], cutout[1], cutout[2], cutout[3]);
            wide = size >> 16;
            tall = size & 0xffff;
            float scale = Math.min((float) w / wide, (float) h / tall);
            float x = (w - wide * scale) / 2, y = (h - tall * scale) / 2;
            area.set(x, y, w - x, h - y);
            if (Build.VERSION.SDK_INT >= 29) {
                // Джойстик и прыжок стоят у самых краёв: палец на них — не жест «Назад».
                setSystemGestureExclusionRects(
                        Collections.singletonList(new Rect(0, h / 3, w, h)));
            }
            int[] offset = new int[2];
            getLocationOnScreen(offset);
            Log.i(TAG, "AREA " + (x + offset[0]) + " " + (y + offset[1]) + " "
                    + area.width() + " " + area.height() + " " + wide + " " + tall);
            Log.i(TAG, "PAD " + pad());
        }

        /** Место под рисунок такого размера. */
        private void hold(int size) {
            int w = size >> 16, h = size & 0xffff;
            if (image != null && image.getWidth() == w && image.getHeight() == h) return;
            image = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
            // Сквозь кадр ничего не видно, и смешивать его с фоном незачем.
            image.setHasAlpha(false);
        }

        @Override protected void onDraw(Canvas canvas) {
            if (!running || wide == 0) return;
            long now = System.nanoTime(), shown = getDrawingTime();
            // При возврате не проигрываем время из фона. Остаток миллисекунды
            // переносим на следующий кадр, чтобы не замедлять симуляцию.
            boolean first = last == 0;
            // Мир живёт 60 шагов в секунду. Экран в 120 Гц просит кадр вдвое чаще, но нового в нём нет, а телефон греется:
            // показываем прежний.
            if (!first && shown - drawn < 10 && now - last < 15_000_000) {
                canvas.drawBitmap(image, null, area, paint);
                postInvalidateOnAnimation();
                return;
            }
            drawn = shown;
            if (first) last = now;
            long elapsed = (now - last) / 1_000_000;
            last += elapsed * 1_000_000;
            hold(advance((int) Math.min(elapsed, 250)));
            Episode.draw(image);
            if (asksQuit()) {
                finish();
                return;
            }
            if (asksPaste()) paste(copied().getBytes(StandardCharsets.UTF_8));
            String letter = asksShare();
            if (letter != null) share(letter);
            String parcel = asksParcel();
            if (parcel != null) parcelSent(send(parcel));
            String report = asksReport();
            if (report != null) reported(copyReport(report));
            String news = asksWeb();
            if (news != null) ask(news);
            String link = asksLink();
            if (link != null) linkOpened(browse(link));
            String wanted = asksPackage();
            if (wanted != null) renew(wanted);
            if (asksRestart() && !Renewal.install(Episode.this)) packageReady(false);
            bell(asksBell());
            buzz(asksBuzz());
            narrate();
            canvas.drawBitmap(image, null, area, paint);
            if (first) Log.i(TAG, "FRAME " + summary());
            postInvalidateOnAnimation();
        }

        @Override public boolean onTouchEvent(MotionEvent event) {
            if (!running || wide == 0) return false;
            int action = event.getActionMasked();
            boolean down = action != MotionEvent.ACTION_UP
                    && action != MotionEvent.ACTION_POINTER_UP
                    && action != MotionEvent.ACTION_CANCEL;
            // У пальца постоянный ID. Индекс может измениться при отпускании соседа.
            boolean all = action == MotionEvent.ACTION_MOVE || action == MotionEvent.ACTION_CANCEL;
            int start = all ? 0 : event.getActionIndex();
            int end = all ? event.getPointerCount() : start + 1;
            boolean onButton = false;
            for (int i = start; i < end; i++) {
                float u = (event.getX(i) - area.left) / area.width();
                float v = (event.getY(i) - area.top) / area.height();
                int x = (int) Math.floor(u * wide);
                int y = (int) Math.floor(v * tall);
                onButton |= pointer(event.getPointerId(i), x, y, down, action == MotionEvent.ACTION_CANCEL);
            }
            if (onButton) {
                // Палец закрывает кнопку, зато чувствует её. Кто выключил отклик в настройках телефона, тому он молчит.
                performHapticFeedback(HapticFeedbackConstants.VIRTUAL_KEY);
                Log.i(TAG, "TICK " + event.getPointerId(start));
            }
            if (asksFile()) pickFile();
            if (action == MotionEvent.ACTION_UP) Log.i(TAG, "RELEASE " + summary());
            return true;
        }
    }
}
