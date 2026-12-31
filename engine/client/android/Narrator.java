package com.glitchcore.episode;

import android.content.Context;
import android.media.AudioAttributes;
import android.os.Bundle;
import android.os.SystemClock;
import android.speech.tts.TextToSpeech;
import android.speech.tts.UtteranceProgressListener;
import android.util.Log;
import java.util.Locale;

/** Читает историю вслух голосом телефона. Что и когда читать, решает игра, narrator.rs. */
final class Narrator extends UtteranceProgressListener implements TextToSpeech.OnInitListener {
    private static final String TAG = "MurEpisode";
    // Столько ждём, пока голос начнёт. Дальше спрашиваем его самого: не каждый рассказывает, что договорил.
    private static final long STARTS = 3000;

    private final TextToSpeech voice;
    // Голос грузится долю секунды: просьба подождёт.
    private boolean loading = true, broken;
    private String waits, language = "";
    private boolean known;
    // Номер последней просьбы и той, что уже позади. О второй голос рассказывает из своего потока.
    private int asked;
    private volatile int done;
    private long since;

    Narrator(Context context) {
        voice = new TextToSpeech(context, this);
    }

    @Override public void onInit(int status) {
        loading = false;
        broken = status != TextToSpeech.SUCCESS;
        Log.i(TAG, "VOICE " + (broken ? "none" : voice.getDefaultEngine()));
        if (broken) return;
        voice.setOnUtteranceProgressListener(this);
        voice.setAudioAttributes(new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build());
        if (waits != null) obey(waits);
        waits = null;
    }

    /** «hush» или «say», а за ним по строке язык, тон, громкость и сами слова. */
    void obey(String order) {
        boolean hush = order.equals("hush");
        if (loading) {
            waits = hush ? null : order;
        } else if (hush) {
            finish(asked);
            voice.stop();
        } else if (!broken) {
            say(order.split("\n", 5));
        }
    }

    private void say(String[] part) {
        if (!part[1].equals(language) || !known) {
            language = part[1];
            // Перевод на португальский — бразильский.
            Locale locale = Locale.forLanguageTag(language.equals("pt") ? "pt-BR" : language);
            known = voice.setLanguage(locale) >= TextToSpeech.LANG_AVAILABLE;
            Log.i(TAG, "VOICE " + language + " " + known);
        }
        if (!known) return;
        // Десять ступеней тона — чуть меньше трети октавы.
        voice.setPitch((float) Math.pow(2, Integer.parseInt(part[2]) / 24.0));
        Bundle loud = new Bundle();
        loud.putFloat(TextToSpeech.Engine.KEY_PARAM_VOLUME, Integer.parseInt(part[3]) / 100f);
        since = SystemClock.elapsedRealtime();
        asked++;
        int told = voice.speak(part[4], TextToSpeech.QUEUE_FLUSH, loud, "" + asked);
        if (told != TextToSpeech.SUCCESS) finish(asked);
    }

    boolean busy() {
        if (loading) return waits != null;
        return done != asked
                && (SystemClock.elapsedRealtime() - since < STARTS || voice.isSpeaking());
    }

    /** Языка игрока голос не знает, или голоса нет вовсе. */
    boolean missing() {
        return broken || !loading && !language.isEmpty() && !known;
    }

    void close() {
        voice.shutdown();
    }

    @Override public void onStart(String id) {}

    @Override public void onDone(String id) {
        Log.i(TAG, "VOICE done " + id);
        finish(Integer.parseInt(id));
    }

    @Override public void onError(String id) {
        finish(Integer.parseInt(id));
    }

    @Override public void onStop(String id, boolean interrupted) {
        finish(Integer.parseInt(id));
    }

    // О прерванной просьбе голос рассказывает, когда уже говорит следующую.
    private synchronized void finish(int id) {
        done = Math.max(done, id);
    }
}
