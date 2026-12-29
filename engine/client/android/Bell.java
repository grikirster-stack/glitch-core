package com.glitchcore.episode;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.util.Log;

// Зов хозяйства (docs/adr/0018-farmilka-calls.md, § 2): уведомление в час, который выбрала игра. Ставит его сама игра на
// этом телефоне, сервера уведомлений нет. Уведомление одно: новое заменяет прежнее.
public final class Bell extends BroadcastReceiver {
    private static final String TAG = "MurEpisode", CHANNEL = "farm_calls";
    private static final int ID = 7100;
    // Телефон был выключен или крепко спал. На столько опоздавший зов ещё к месту, а позже наступит вечер.
    private static final long LATE = 60 * 60 * 1000;

    // Позвать в этот миг. Название и описание канала игрок увидит в настройках телефона.
    static void ring(Context context, long at, String name, String about, String words) {
        plan(context).edit().putLong("at", at).putString("name", name).putString("about", about)
                .putString("words", words).apply();
        wind(context, at);
    }

    // Снять и то, что поставлено, и то, что уже висит.
    static void hush(Context context) {
        plan(context).edit().clear().apply();
        alarms(context).cancel(alarm(context));
        shade(context).cancel(ID);
    }

    // Час настал, телефон перезагрузили или игру обновили: будильники перезагрузку не переживают.
    @Override public void onReceive(Context context, Intent intent) {
        SharedPreferences plan = plan(context);
        long at = plan.getLong("at", 0), now = System.currentTimeMillis();
        if (at == 0) return;
        if (now < at) {
            wind(context, at);
            return;
        }
        if (now - at < LATE) show(context, plan);
        plan.edit().clear().apply();
    }

    private static void show(Context context, SharedPreferences plan) {
        Notification.Builder note;
        if (Build.VERSION.SDK_INT >= 26) {
            // Со звуком, но без окна поверх экрана.
            NotificationChannel channel = new NotificationChannel(CHANNEL, plan.getString("name", ""),
                    NotificationManager.IMPORTANCE_DEFAULT);
            channel.setDescription(plan.getString("about", ""));
            channel.setShowBadge(false);
            shade(context).createNotificationChannel(channel);
            note = new Notification.Builder(context, CHANNEL);
        } else {
            note = new Notification.Builder(context);
        }
        String words = plan.getString("words", "");
        Intent open = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
        int icon = context.getResources().getIdentifier("call", "drawable", context.getPackageName());
        shade(context).notify(ID, note.setSmallIcon(icon).setContentTitle("Мур-Глитч")
                .setContentText(words).setStyle(new Notification.BigTextStyle().bigText(words))
                .setContentIntent(PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE))
                .setAutoCancel(true).build());
        Log.i(TAG, "RANG " + words);
    }

    // Минута в минуту не нужно: на точный будильник Android просит особое разрешение.
    private static void wind(Context context, long at) {
        alarms(context).setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(context));
    }

    private static PendingIntent alarm(Context context) {
        return PendingIntent.getBroadcast(context, 0, new Intent(context, Bell.class),
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    private static AlarmManager alarms(Context context) {
        return (AlarmManager) context.getSystemService(Context.ALARM_SERVICE);
    }

    private static NotificationManager shade(Context context) {
        return (NotificationManager) context.getSystemService(Context.NOTIFICATION_SERVICE);
    }

    private static SharedPreferences plan(Context context) {
        return context.getSharedPreferences("bell", Context.MODE_PRIVATE);
    }
}
